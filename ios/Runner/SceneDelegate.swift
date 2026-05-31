import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
    private let analyzer = DocAnalyzer()

    override func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        super.scene(scene, willConnectTo: session, options: connectionOptions)

        guard let controller = window?.rootViewController as? FlutterViewController else {
            return
        }

        let channel = FlutterMethodChannel(
            name: "docscanner/vision",
            binaryMessenger: controller.binaryMessenger
        )

        channel.setMethodCallHandler { [weak self] call, result in
            guard let self else { return }
            switch call.method {
            case "scan":
                guard let args = call.arguments as? [String: Any],
                      let path = args["path"] as? String
                else {
                    result(FlutterError(code: "bad_args",
                                        message: "Missing 'path' argument",
                                        details: nil))
                    return
                }
                let url = URL(fileURLWithPath: path)
                self.analyzer.scan(fileURL: url) { outcome in
                    DispatchQueue.main.async {
                        switch outcome {
                        case .success(let lines):
                            result(lines)
                        case .failure(let error):
                            result(FlutterError(code: "scan_failed",
                                                message: error.localizedDescription,
                                                details: nil))
                        }
                    }
                }
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }
}
