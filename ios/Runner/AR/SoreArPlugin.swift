import CoreMotion
import Flutter
import UIKit

/// Plugin natif iOS enregistrant la vue AR, les canaux de mesure,
/// les préférences, les capteurs d'inclinaison, le stockage et le partage.
final class SoreArPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
    private var eventSink: FlutterEventSink?
    private weak var activeArView: SoreArPlatformView?
    private let sensorStreamHandler = LevelSensorStreamHandler()

    static func register(with registrar: FlutterPluginRegistrar) {
        let instance = SoreArPlugin()

        let factory = SoreArViewFactory(plugin: instance)
        registrar.register(factory, withId: "sore_ar/ar_view")

        let methodChannel = FlutterMethodChannel(
            name: "sore_ar/ar_method",
            binaryMessenger: registrar.messenger()
        )
        registrar.addMethodCallDelegate(instance, channel: methodChannel)

        let eventChannel = FlutterEventChannel(
            name: "sore_ar/ar_events",
            binaryMessenger: registrar.messenger()
        )
        eventChannel.setStreamHandler(instance)

        let prefsChannel = FlutterMethodChannel(
            name: "sore_ar/prefs",
            binaryMessenger: registrar.messenger()
        )
        prefsChannel.setMethodCallHandler { call, result in
            let args = call.arguments as? [String: Any]
            let key = args?["key"] as? String ?? ""
            switch call.method {
            case "getString":
                result(UserDefaults.standard.string(forKey: key))
            case "setString":
                let value = args?["value"] as? String
                UserDefaults.standard.set(value, forKey: key)
                result(nil)
            default:
                result(FlutterMethodNotImplemented)
            }
        }

        let sensorChannel = FlutterEventChannel(
            name: "sore_ar/sensors",
            binaryMessenger: registrar.messenger()
        )
        sensorChannel.setStreamHandler(instance.sensorStreamHandler)

        let storageChannel = FlutterMethodChannel(
            name: "sore_ar/storage",
            binaryMessenger: registrar.messenger()
        )
        storageChannel.setMethodCallHandler { call, result in
            if call.method == "getDocumentsPath" {
                let path = FileManager.default.urls(
                    for: .documentDirectory,
                    in: .userDomainMask
                ).first?.path
                result(path)
            } else {
                result(FlutterMethodNotImplemented)
            }
        }

        let shareChannel = FlutterMethodChannel(
            name: "sore_ar/share",
            binaryMessenger: registrar.messenger()
        )
        shareChannel.setMethodCallHandler { call, result in
            guard call.method == "shareCapture" else {
                result(FlutterMethodNotImplemented)
                return
            }
            let args = call.arguments as? [String: Any]
            let filePath = args?["filePath"] as? String
            let text = args?["text"] as? String ?? ""
            Self.presentShareSheet(filePath: filePath, text: text)
            result(true)
        }
    }

    func attachArView(_ view: SoreArPlatformView) {
        activeArView = view
        view.onFrameState = { [weak self] payload in
            self?.eventSink?(payload)
        }
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "addPointAtCenter":
            result(activeArView?.addPointAtCenter() ?? ["placed": false, "pointCount": 0, "segmentCount": 0])
        case "undoLastPoint":
            result(activeArView?.undoLastPoint() ?? ["placed": false, "pointCount": 0, "segmentCount": 0])
        case "startNewLine":
            result(activeArView?.startNewLine() ?? ["placed": false, "pointCount": 0, "segmentCount": 0])
        case "setArActive":
            let args = call.arguments as? [String: Any]
            let active = args?["active"] as? Bool ?? true
            activeArView?.setArActive(active)
            result(nil)
        case "measureObjectInFrame":
            guard let activeArView else {
                result(["detected": false])
                return
            }
            activeArView.measureObjectInFrame { payload in
                result(payload)
            }
        case "clearAll":
            activeArView?.clearAll()
            result(nil)
        case "retrySession":
            activeArView?.startOrRestartSession()
            result(nil)
        case "openAppSettings":
            if let url = URL(string: UIApplication.openSettingsURLString) {
                DispatchQueue.main.async {
                    UIApplication.shared.open(url)
                }
            }
            result(nil)
        case "captureSnapshot":
            guard let activeArView else {
                result(nil)
                return
            }
            activeArView.captureSnapshot { data in
                if let data {
                    result(FlutterStandardTypedData(bytes: data))
                } else {
                    result(nil)
                }
            }
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        eventSink = events
        activeArView?.emitCurrentStatus()
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        eventSink = nil
        return nil
    }

    private static func presentShareSheet(filePath: String?, text: String) {
        DispatchQueue.main.async {
            var items: [Any] = []
            if !text.isEmpty {
                items.append(text)
            }
            if let filePath, let image = UIImage(contentsOfFile: filePath) {
                items.append(image)
            } else if let filePath {
                items.append(URL(fileURLWithPath: filePath))
            }

            let controller = UIActivityViewController(
                activityItems: items,
                applicationActivities: nil
            )
            let rootVC = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: \.isKeyWindow)?
                .rootViewController

            if let popover = controller.popoverPresentationController, let rootVC {
                popover.sourceView = rootVC.view
                popover.sourceRect = CGRect(
                    x: rootVC.view.bounds.midX,
                    y: rootVC.view.bounds.midY,
                    width: 1,
                    height: 1
                )
            }
            rootVC?.present(controller, animated: true)
        }
    }
}

final class SoreArViewFactory: NSObject, FlutterPlatformViewFactory {
    private unowned let plugin: SoreArPlugin

    init(plugin: SoreArPlugin) {
        self.plugin = plugin
        super.init()
    }

    func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
        FlutterStandardMessageCodec.sharedInstance()
    }

    func create(
        withFrame frame: CGRect,
        viewIdentifier viewId: Int64,
        arguments args: Any?
    ) -> FlutterPlatformView {
        let arView = SoreArPlatformView(frame: frame)
        plugin.attachArView(arView)
        return arView
    }
}

final class LevelSensorStreamHandler: NSObject, FlutterStreamHandler {
    private let motionManager = CMMotionManager()
    private var sink: FlutterEventSink?

    func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
        sink = events
        guard motionManager.isDeviceMotionAvailable else {
            events(FlutterError(code: "NO_SENSOR", message: "Capteur indisponible", details: nil))
            return nil
        }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let g = motion?.gravity else { return }
            self?.sink?([
                "gx": -g.x,
                "gy": -g.y,
                "gz": -g.z
            ])
        }
        return nil
    }

    func onCancel(withArguments arguments: Any?) -> FlutterError? {
        motionManager.stopDeviceMotionUpdates()
        sink = nil
        return nil
    }
}
