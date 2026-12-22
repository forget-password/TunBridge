import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let diagnosticsService = NetworkDiagnosticsService()
  private let diagnosticsQueue = DispatchQueue(
    label: "com.tunbridge.diagnostics.readonly",
    qos: .userInitiated
  )

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let defaultFrame = NSRect(x: 0, y: 0, width: 1120, height: 740)
    self.contentViewController = flutterViewController
    self.setFrame(defaultFrame, display: true)
    self.minSize = NSSize(width: 960, height: 640)
    self.appearance = NSAppearance(named: .darkAqua)
    self.backgroundColor = NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0)
    self.title = "TunBridge"
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    self.isMovableByWindowBackground = false
    self.center()

    let channel = FlutterMethodChannel(
      name: "com.tunbridge/diagnostics",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "UNAVAILABLE", message: "Window deallocated", details: nil))
        return
      }
      switch call.method {
      case "collectSnapshot":
        self.diagnosticsQueue.async {
          let payload = self.diagnosticsService.collectSnapshot()
          DispatchQueue.main.async {
            result(payload)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
