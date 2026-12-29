import Flutter
import UIKit

public class ProctorLensPlugin: NSObject, FlutterPlugin, FlutterStreamHandler {
  private let watcher = DeviceWatcher()
  private let worker = DispatchQueue(label: "proctor_lens.snapshot", qos: .utility)

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = ProctorLensPlugin()
    let methods = FlutterMethodChannel(
      name: "proctor_lens", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(instance, channel: methods)
    let events = FlutterEventChannel(
      name: "proctor_lens/device_events", binaryMessenger: registrar.messenger())
    events.setStreamHandler(instance)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "getEnvironment":
      result(watcher.environment())
    case "setOverlaysHidden":
      // No app can float over another one here
      result(false)
    case "hasBundle":
      let name = call.arguments as? String
      result(name != nil && Bundle.main.path(forResource: name, ofType: "bundle") != nil)
    case "encodeJpeg":
      encodeJpeg(call.arguments, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func encodeJpeg(_ arguments: Any?, result: @escaping FlutterResult) {
    guard let snapshot = Snapshot(arguments) else {
      result(FlutterError(code: "encode_failed", message: "The picture is not complete", details: nil))
      return
    }
    worker.async {
      let jpeg = snapshot.jpeg()
      DispatchQueue.main.async {
        if let jpeg = jpeg {
          result(FlutterStandardTypedData(bytes: jpeg))
        } else {
          result(
            FlutterError(code: "encode_failed", message: "The picture cannot be read", details: nil))
        }
      }
    }
  }

  public func onListen(
    withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink
  ) -> FlutterError? {
    watcher.start { signal, isActive in
      events(["signal": signal, "active": isActive])
    }
    return nil
  }

  public func onCancel(withArguments arguments: Any?) -> FlutterError? {
    watcher.stop()
    return nil
  }
}
