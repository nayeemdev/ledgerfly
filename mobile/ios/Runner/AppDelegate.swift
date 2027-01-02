import Flutter
import ImageIO
import UIKit
import Vision
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    WorkmanagerPlugin.registerPeriodicTask(withIdentifier: "com.nayeemdev.ledgerfly.alerts", earliestBeginInSeconds: 900)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    FlutterMethodChannel(name: "com.nayeemdev.ledgerfly/text", binaryMessenger: engineBridge.applicationRegistrar.messenger())
      .setMethodCallHandler { call, result in
        guard call.method == "recognize", let path = call.arguments as? String else {
          return result(FlutterMethodNotImplemented)
        }
        DispatchQueue.global(qos: .userInitiated).async {
          let outcome: Any
          do {
            outcome = try Self.recognizeText(at: path)
          } catch {
            outcome = FlutterError(code: "failed", message: error.localizedDescription, details: nil)
          }
          DispatchQueue.main.async { result(outcome) }
        }
      }
  }

  private static func recognizeText(at path: String) throws -> [[String: Any]] {
    let url = URL(fileURLWithPath: path)
    let properties = CGImageSourceCreateWithURL(url as CFURL, nil)
      .flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) } as? [CFString: Any]
    let orientation = (properties?[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) ?? .up

    let request = VNRecognizeTextRequest()
    try VNImageRequestHandler(url: url, orientation: orientation).perform([request])
    return (request.results ?? []).compactMap { line in
      guard let text = line.topCandidates(1).first?.string else { return nil }
      // Vision measures from the bottom of the image, the app from the top.
      let box = line.boundingBox
      return ["text": text, "left": Double(box.minX), "top": Double(1 - box.maxY), "height": Double(box.height)]
    }
  }
}
