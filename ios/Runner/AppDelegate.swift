import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
    private let analyzer = DocAnalyzer()

    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let controller = window?.rootViewController as! FlutterViewController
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

        GeneratedPluginRegistrant.register(with: self)
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
}
