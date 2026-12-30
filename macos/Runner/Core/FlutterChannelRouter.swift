import Cocoa
import FlutterMacOS

enum TunBridgeChannelName {
  static let diagnostics = "com.tunbridge/diagnostics"
  static let management = "com.tunbridge/management"
}

protocol FlutterFeatureHandler: AnyObject {
  var channelName: String { get }
  var supportedMethods: Set<String> { get }
  func handle(
    method: String,
    args: [String: Any],
    queue: DispatchQueue,
    result: @escaping FlutterResult
  )
}

final class FlutterChannelRouter {
  private let queue: DispatchQueue
  private var channels: [String: FlutterMethodChannel] = [:]
  private var dispatchTable: [String: [String: FlutterFeatureHandler]] = [:]

  init(
    messenger: FlutterBinaryMessenger,
    queue: DispatchQueue,
    handlers: [FlutterFeatureHandler]
  ) {
    self.queue = queue
    var groupedNames: Set<String> = []

    for handler in handlers {
      groupedNames.insert(handler.channelName)
      var table = dispatchTable[handler.channelName] ?? [:]
      for method in handler.supportedMethods {
        precondition(
          table[method] == nil,
          "Duplicate Flutter method registration: \(handler.channelName)#\(method)"
        )
        table[method] = handler
      }
      dispatchTable[handler.channelName] = table
    }

    for name in groupedNames {
      let channel = FlutterMethodChannel(name: name, binaryMessenger: messenger)
      channel.setMethodCallHandler { [weak self] call, result in
        guard let self = self else {
          result(
            FlutterError(
              code: "UNAVAILABLE",
              message: "Channel router deallocated",
              details: nil
            )
          )
          return
        }
        guard let handler = self.dispatchTable[name]?[call.method] else {
          result(FlutterMethodNotImplemented)
          return
        }
        let args = call.arguments as? [String: Any] ?? [:]
        handler.handle(
          method: call.method,
          args: args,
          queue: self.queue,
          result: result
        )
      }
      channels[name] = channel
    }
  }
}
