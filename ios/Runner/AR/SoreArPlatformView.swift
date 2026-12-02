import ARKit
import AVFoundation
import Flutter
import RealityKit
import UIKit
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
/// Active le maillage LiDAR sur appareils compatibles, avec fallback plans
/// et prise en charge de lignes indépendantes.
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
            "segmentLabels": []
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

        let pointAnchor = AnchorEntity(world: hitPos)
        let sphereMesh = MeshResource.generateSphere(radius: 0.007)
        let sphereMaterial = SimpleMaterial(
            color: UIColor(red: 1.0, green: 0.70, blue: 0.0, alpha: 1.0),
            isMetallic: false
        )
        pointAnchor.addChild(ModelEntity(mesh: sphereMesh, materials: [sphereMaterial]))
        arView.scene.addAnchor(pointAnchor)

        let point = PlacedPoint3D(
            id: UUID().uuidString,
            position: hitPos,
            anchor: pointAnchor,
            chainId: currentChainId
        )
        points.append(point)
        activeChainHasPoints = true

        var lastSegmentMeters: Float?
        if let prev = prevInChain {
            let distance = simd_distance(prev.position, point.position)
            if distance > 0.0005 {
                let midpoint = (prev.position + point.position) * 0.5
                let segmentAnchor = AnchorEntity(world: midpoint)
                let lineMesh = MeshResource.generateBox(width: 0.0035, height: 0.0035, depth: distance)
                let lineMaterial = SimpleMaterial(color: .white, isMetallic: false)
                let lineEntity = ModelEntity(mesh: lineMesh, materials: [lineMaterial])

                let direction = simd_normalize(point.position - prev.position)
                lineEntity.orientation = simd_quatf(
                    from: SIMD3<Float>(0, 0, 1),
                    to: direction
                )
                segmentAnchor.addChild(lineEntity)
                arView.scene.addAnchor(segmentAnchor)

                let segment = PlacedSegment3D(
                    id: UUID().uuidString,
                    start: prev.position,
                    end: point.position,
                    distanceMeters: distance,
                    anchor: segmentAnchor
                )
                segments.append(segment)
                lastSegmentMeters = distance
            }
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

        let projectedSegments: [[String: Any]] = segments.map { segment in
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
        payload["segmentLabels"] = projectedSegments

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

            if let normal = lastSurfaceNormal {
                let origin = lastSurfaceOrigin ?? points.last?.position
                if let origin {
                    let denom = simd_dot(camForward, normal)
                    if abs(denom) > 0.12 {
                        let t = simd_dot(origin - camPos, normal) / denom
                        if t >= 0.25 && t <= 8.0 {
                            lastHitDistance = t
                            return camPos + camForward * t
                        }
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
        let inFront = simd_dot(worldPos - camPos, camForward) > 0.02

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
            let nx = 0.5 + Double(rx / norm) * 1.2
            let ny = 0.5 - Double(ry / norm) * 1.2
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
