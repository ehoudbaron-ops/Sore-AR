import ARKit
import AVFoundation
import Flutter
import RealityKit
import UIKit
import Vision
import simd

private struct PlacedPoint3D {
    let id: String
    let position: SIMD3<Float>
    let anchor: AnchorEntity
    let chainId: Int
}

private struct PlacedSegment3D {
    let id: String
    let start: SIMD3<Float>
    let end: SIMD3<Float>
    let distanceMeters: Float
    let anchor: AnchorEntity
}

/// Vue ARKit + RealityKit exposée à Flutter via `UiKitView`.
/// Inclut LiDAR / détection de plans, projection continue hors-écran et
/// détection automatique de rectangle par Vision lors de la capture photo.
final class SoreArPlatformView: NSObject, FlutterPlatformView, ARSessionDelegate {
    private let containerView: UIView
    private let arView: ARView

    private var points: [PlacedPoint3D] = []
    private var segments: [PlacedSegment3D] = []
    private var currentChainId = 0
    private var activeChainHasPoints = false

    private var currentHitPosition: SIMD3<Float>?
    private var lastSurfaceNormal: SIMD3<Float>?
    private var lastSurfaceOrigin: SIMD3<Float>?
    private var lastHitDistance: Float = 1.2
    private var isUsingLidar = false
    private var currentStatus = "initializing"
    private var lastEmitTimestamp: TimeInterval = 0

    var onFrameState: (([String: Any]) -> Void)?

    init(frame: CGRect) {
        self.containerView = UIView(frame: frame)
        self.arView = ARView(
            frame: frame,
            cameraMode: .ar,
            automaticallyConfigureSession: false
        )
        super.init()

        arView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        arView.session.delegate = self
        containerView.addSubview(arView)

        startOrRestartSession()
    }

    func view() -> UIView {
        containerView
    }

    func setArActive(_ active: Bool) {
        if active {
            startOrRestartSession()
        } else {
            arView.session.pause()
        }
    }

    func startOrRestartSession() {
        guard ARWorldTrackingConfiguration.isSupported else {
            currentStatus = "unsupported"
            emitCurrentStatus()
            return
        }

        let authStatus = AVCaptureDevice.authorizationStatus(for: .video)
        switch authStatus {
        case .authorized:
            configureAndRunSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.configureAndRunSession()
                    } else {
                        self.currentStatus = "permission_denied"
                        self.emitCurrentStatus()
                    }
                }
            }
        case .denied, .restricted:
            currentStatus = "permission_denied"
            emitCurrentStatus()
        @unknown default:
            currentStatus = "permission_denied"
            emitCurrentStatus()
        }
    }

    private func configureAndRunSession() {
        let config = ARWorldTrackingConfiguration()
        config.planeDetection = [.horizontal, .vertical]
        config.environmentTexturing = .automatic

        let supportsMesh = ARWorldTrackingConfiguration.supportsSceneReconstruction(.mesh)
        let supportsDepth = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
        if supportsMesh && supportsDepth {
            config.sceneReconstruction = .mesh
            config.frameSemantics.insert(.sceneDepth)
            isUsingLidar = true
        } else {
            isUsingLidar = false
        }

        currentStatus = "initializing"
        arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
        emitCurrentStatus()
    }

    func emitCurrentStatus() {
        onFrameState?([
            "hasSurfaceHit": currentHitPosition != nil,
            "isUsingLidar": isUsingLidar,
            "trackingStatus": currentStatus,
            "activeChainActive": activeChainHasPoints,
            "segmentLabels": [],
            "pointPositions": []
        ])
    }

    // MARK: - Actions de mesure

    func addPointAtCenter() -> [String: Any] {
        guard let hitPos = performCenterRaycast(frame: arView.session.currentFrame) ?? currentHitPosition else {
            return [
                "placed": false,
                "pointCount": points.count,
                "segmentCount": segments.count,
                "activeChainActive": activeChainHasPoints
            ]
        }

        let prevInChain = activeChainHasPoints ? points.last(where: { $0.chainId == currentChainId }) : nil
        let point = createPointEntity(at: hitPos, chainId: currentChainId)
        points.append(point)
        activeChainHasPoints = true

        var lastSegmentMeters: Float?
        if let prev = prevInChain {
            let distance = createSegmentEntity(from: prev.position, to: point.position)
            lastSegmentMeters = distance
        }

        var response: [String: Any] = [
            "placed": true,
            "pointCount": points.count,
            "segmentCount": segments.count,
            "activeChainActive": true
        ]
        if let lastSegmentMeters {
            response["lastSegmentMeters"] = Double(lastSegmentMeters)
        }
        return response
    }

    func measureObjectInFrame(completion: @escaping ([String: Any]) -> Void) {
        guard let frame = arView.session.currentFrame else {
            completion(["detected": false])
            return
        }

        let bounds = arView.bounds
        let proj = frame.camera.projectionMatrix(
            for: .portrait,
            viewportSize: bounds.size,
            zNear: 0.05,
            zFar: 100.0
        )
        let p00 = abs(proj.columns.0.x) > 0.1 ? Double(abs(proj.columns.0.x)) : 1.85
        let p11 = abs(proj.columns.1.y) > 0.1 ? Double(abs(proj.columns.1.y)) : 3.2
        let distance = Double(max(0.25, min(6.0, lastHitDistance)))
        let visibleW = max(0.08, min(12.0, 2.0 * distance / p00))
        let visibleH = max(0.08, min(16.0, 2.0 * distance / p11))

        let request = VNDetectRectanglesRequest { [weak self] req, _ in
            guard let self else {
                completion(["detected": false])
                return
            }

            let rect = (req.results as? [VNRectangleObservation])?.first
            let box = rect?.boundingBox ?? CGRect(x: 0.25, y: 0.30, width: 0.50, height: 0.40)
            let left = Double(max(0.08, min(0.45, box.minX)))
            let right = Double(max(0.55, min(0.92, box.maxX)))
            let top = Double(max(0.10, min(0.45, 1.0 - box.maxY)))
            let bottom = Double(max(0.55, min(0.88, 1.0 - box.minY)))

            let widthMeters = (right - left) * visibleW
            let heightMeters = (bottom - top) * visibleH

            DispatchQueue.main.async {
                self.arView.snapshot(saveToHDR: false) { image in
                    var imagePath: String?
                    if let data = image?.jpegData(compressionQuality: 0.9) {
                        let url = FileManager.default.temporaryDirectory
                            .appendingPathComponent("obj_\(Int(Date().timeIntervalSince1970 * 1000)).jpg")
                        try? data.write(to: url)
                        imagePath = url.path
                    }
                    var payload: [String: Any] = [
                        "detected": true,
                        "left": left,
                        "top": top,
                        "right": right,
                        "bottom": bottom,
                        "visibleWidthMeters": visibleW,
                        "visibleHeightMeters": visibleH,
                        "widthMeters": widthMeters,
                        "heightMeters": heightMeters,
                        "distanceMeters": distance,
                        "aspectRatio": Double(bounds.width / max(1.0, bounds.height))
                    ]
                    if let imagePath {
                        payload["imagePath"] = imagePath
                    }
                    completion(payload)
                }
            }
        }
        request.maximumObservations = 1
        request.minimumConfidence = 0.45

        let handler = VNImageRequestHandler(cvPixelBuffer: frame.capturedImage, orientation: .right, options: [:])
        DispatchQueue.global(qos: .userInitiated).async {
            try? handler.perform([request])
        }
    }

    private func raycastCorner(normPoint: CGPoint, bounds: CGRect, frame: ARFrame) -> SIMD3<Float>? {
        let pt = CGPoint(x: normPoint.x * bounds.width, y: normPoint.y * bounds.height)
        if let result = arView.raycast(from: pt, allowing: .estimatedPlane, alignment: .any).first {
            let col = result.worldTransform.columns.3
            return SIMD3<Float>(col.x, col.y, col.z)
        }
        if let ray = arView.ray(through: pt),
           let normal = lastSurfaceNormal,
           let origin = lastSurfaceOrigin {
            let denom = simd_dot(ray.direction, normal)
            if abs(denom) > 0.12 {
                let t = simd_dot(origin - ray.origin, normal) / denom
                if t > 0.15 && t < 10.0 {
                    return ray.origin + ray.direction * t
                }
            }
        }
        if let ray = arView.ray(through: pt) {
            return ray.origin + ray.direction * max(0.3, min(5.0, lastHitDistance))
        }
        return nil
    }

    private func createPointEntity(at position: SIMD3<Float>, chainId: Int) -> PlacedPoint3D {
        let pointAnchor = AnchorEntity(world: position)
        let sphereMesh = MeshResource.generateSphere(radius: 0.007)
        let sphereMaterial = SimpleMaterial(
            color: UIColor(red: 1.0, green: 0.70, blue: 0.0, alpha: 1.0),
            isMetallic: false
        )
        pointAnchor.addChild(ModelEntity(mesh: sphereMesh, materials: [sphereMaterial]))
        arView.scene.addAnchor(pointAnchor)
        return PlacedPoint3D(
            id: UUID().uuidString,
            position: position,
            anchor: pointAnchor,
            chainId: chainId
        )
    }

    @discardableResult
    private func createSegmentEntity(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Float? {
        let distance = simd_distance(start, end)
        guard distance > 0.0005 else { return nil }
        let midpoint = (start + end) * 0.5
        let segmentAnchor = AnchorEntity(world: midpoint)
        let lineMesh = MeshResource.generateBox(width: 0.0035, height: 0.0035, depth: distance)
        let lineMaterial = SimpleMaterial(color: .white, isMetallic: false)
        let lineEntity = ModelEntity(mesh: lineMesh, materials: [lineMaterial])

        let direction = simd_normalize(end - start)
        lineEntity.orientation = simd_quatf(from: SIMD3<Float>(0, 0, 1), to: direction)
        segmentAnchor.addChild(lineEntity)
        arView.scene.addAnchor(segmentAnchor)

        segments.append(
            PlacedSegment3D(
                id: UUID().uuidString,
                start: start,
                end: end,
                distanceMeters: distance,
                anchor: segmentAnchor
            )
        )
        return distance
    }

    func startNewLine() -> [String: Any] {
        currentChainId += 1
        activeChainHasPoints = false
        return [
            "placed": false,
            "pointCount": points.count,
            "segmentCount": segments.count,
            "activeChainActive": false
        ]
    }

    func undoLastPoint() -> [String: Any] {
        if let lastPoint = points.popLast() {
            arView.scene.removeAnchor(lastPoint.anchor)
        }
        if segments.count >= points.count, let lastSegment = segments.popLast() {
            arView.scene.removeAnchor(lastSegment.anchor)
        }
        if let last = points.last {
            currentChainId = last.chainId
            activeChainHasPoints = true
        } else {
            activeChainHasPoints = false
        }
        return [
            "placed": false,
            "pointCount": points.count,
            "segmentCount": segments.count,
            "activeChainActive": activeChainHasPoints
        ]
    }

    func clearAll() {
        for point in points {
            arView.scene.removeAnchor(point.anchor)
        }
        for segment in segments {
            arView.scene.removeAnchor(segment.anchor)
        }
        points.removeAll()
        segments.removeAll()
        currentChainId = 0
        activeChainHasPoints = false
        lastSurfaceNormal = nil
        lastSurfaceOrigin = nil
    }

    func captureSnapshot(completion: @escaping (Data?) -> Void) {
        arView.snapshot(saveToHDR: false) { image in
            completion(image?.pngData())
        }
    }

    // MARK: - ARSessionDelegate

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard frame.timestamp - lastEmitTimestamp >= 0.033 else { return }
        lastEmitTimestamp = frame.timestamp

        DispatchQueue.main.async { [weak self] in
            self?.processFrameOnMain(frame)
        }
    }

    private func processFrameOnMain(_ frame: ARFrame) {
        currentStatus = mapTrackingStatus(frame)
        currentHitPosition = performCenterRaycast(frame: frame)

        let bounds = arView.bounds
        var payload: [String: Any] = [
            "hasSurfaceHit": currentHitPosition != nil,
            "isUsingLidar": isUsingLidar,
            "trackingStatus": currentStatus,
            "activeChainActive": activeChainHasPoints
        ]

        if activeChainHasPoints, let lastPoint = points.last {
            payload["lastPointScreenPos"] = projectNormalized(
                lastPoint.position,
                frame: frame,
                bounds: bounds,
                keepOffscreenDirection: true
            )
            if let currentHit = currentHitPosition {
                payload["previewDistanceMeters"] = Double(simd_distance(lastPoint.position, currentHit))
            }
        }

        payload["pointPositions"] = points.map { pt in
            projectNormalized(
                pt.position,
                frame: frame,
                bounds: bounds,
                keepOffscreenDirection: false
            )
        }

        payload["segmentLabels"] = segments.map { segment in
            let midpoint = (segment.start + segment.end) * 0.5
            return [
                "segmentId": segment.id,
                "distanceMeters": Double(segment.distanceMeters),
                "midpoint": projectNormalized(
                    midpoint,
                    frame: frame,
                    bounds: bounds,
                    keepOffscreenDirection: false
                )
            ]
        }

        onFrameState?(payload)
    }

    private func performCenterRaycast(frame: ARFrame?) -> SIMD3<Float>? {
        let bounds = arView.bounds
        guard bounds.width > 0, bounds.height > 0 else { return nil }
        let center = CGPoint(x: bounds.midX, y: bounds.midY)

        if let result = arView.raycast(from: center, allowing: .estimatedPlane, alignment: .any).first {
            let col = result.worldTransform.columns.3
            let hit = SIMD3<Float>(col.x, col.y, col.z)
            let yCol = result.worldTransform.columns.1
            lastSurfaceNormal = simd_normalize(SIMD3<Float>(yCol.x, yCol.y, yCol.z))
            lastSurfaceOrigin = hit
            if let frame {
                let camCol = frame.camera.transform.columns.3
                let camPos = SIMD3<Float>(camCol.x, camCol.y, camCol.z)
                lastHitDistance = max(0.25, min(8.0, simd_distance(camPos, hit)))
            }
            return hit
        }

        if let frame {
            let camCol = frame.camera.transform.columns.3
            let camPos = SIMD3<Float>(camCol.x, camCol.y, camCol.z)
            let fwdCol = frame.camera.transform.columns.2
            let camForward = simd_normalize(-SIMD3<Float>(fwdCol.x, fwdCol.y, fwdCol.z))

            if let normal = lastSurfaceNormal,
               let origin = lastSurfaceOrigin ?? points.last?.position {
                let denom = simd_dot(camForward, normal)
                if abs(denom) > 0.12 {
                    let t = simd_dot(origin - camPos, normal) / denom
                    if t >= 0.25 && t <= 8.0 {
                        lastHitDistance = t
                        return camPos + camForward * t
                    }
                }
            }
            return camPos + camForward * max(0.4, min(4.0, lastHitDistance))
        }

        return nil
    }

    private func mapTrackingStatus(_ frame: ARFrame) -> String {
        if let ambient = frame.lightEstimate?.ambientIntensity, ambient < 150 {
            return "limited_light"
        }

        switch frame.camera.trackingState {
        case .normal:
            return "tracking"
        case .notAvailable:
            return "initializing"
        case .limited(let reason):
            switch reason {
            case .excessiveMotion:
                return "limited_motion"
            case .insufficientFeatures:
                return "limited_features"
            case .initializing, .relocalizing:
                return "initializing"
            @unknown default:
                return "initializing"
            }
        }
    }

    private func projectNormalized(
        _ worldPos: SIMD3<Float>,
        frame: ARFrame,
        bounds: CGRect,
        keepOffscreenDirection: Bool
    ) -> [String: Any] {
        guard bounds.width > 0, bounds.height > 0 else {
            return ["x": 0.5, "y": 0.5, "isVisible": false]
        }
        let camCol = frame.camera.transform.columns.3
        let camPos = SIMD3<Float>(camCol.x, camCol.y, camCol.z)
        let fwdCol = frame.camera.transform.columns.2
        let camForward = -SIMD3<Float>(fwdCol.x, fwdCol.y, fwdCol.z)
        let inFront = simd_dot(worldPos - camPos, camForward) > 0.05

        if !inFront {
            if !keepOffscreenDirection {
                return ["x": 0.5, "y": 0.5, "isVisible": false]
            }
            let rightCol = frame.camera.transform.columns.0
            let upCol = frame.camera.transform.columns.1
            let camRight = SIMD3<Float>(rightCol.x, rightCol.y, rightCol.z)
            let camUp = SIMD3<Float>(upCol.x, upCol.y, upCol.z)
            let delta = worldPos - camPos
            let rx = simd_dot(delta, camRight)
            let ry = simd_dot(delta, camUp)
            let norm = max(0.001, hypot(rx, ry))
            let nx = 0.5 + Double(rx / norm) * 1.4
            let ny = 0.5 - Double(ry / norm) * 1.4
            return ["x": nx, "y": ny, "isVisible": true]
        }

        guard let projected = arView.project(worldPos) else {
            return ["x": 0.5, "y": 0.5, "isVisible": false]
        }

        let nx = Double(projected.x / bounds.width)
        let ny = Double(projected.y / bounds.height)
        let isVisible = keepOffscreenDirection || (nx >= -0.05 && nx <= 1.05 && ny >= -0.05 && ny <= 1.05)
        return ["x": nx, "y": ny, "isVisible": isVisible]
    }
}
