import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let diagnosticsService = NetworkDiagnosticsService()
  private let snapshotManager = SystemSnapshotManager()
  private let hotspotService = HotspotManagementService()
  private let helperClient = HelperClientService()
  private let adbService = AdbWirelessService()
  private let trafficControlService = TrafficControlAndPcapService()
  private let workerQueue = DispatchQueue(
    label: "com.tunbridge.native.worker",
    qos: .userInitiated
  )
  private var channelRouter: FlutterChannelRouter?
  private var terminationObserver: NSObjectProtocol?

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

    terminationObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      _ = self?.helperClient.stopVpnBridge()
    }

    channelRouter = FlutterChannelRouter(
      messenger: flutterViewController.engine.binaryMessenger,
      queue: workerQueue,
      handlers: [
        DiagnosticsFeatureHandler(service: diagnosticsService),
        HotspotAndAuditFeatureHandler(
          hotspotService: hotspotService,
          snapshotManager: snapshotManager
        ),
        HelperFeatureHandler(client: helperClient),
        AdbFeatureHandler(service: adbService),
        TrafficControlFeatureHandler(service: trafficControlService),
      ]
    )

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }

  deinit {
    if let observer = terminationObserver {
      NotificationCenter.default.removeObserver(observer)
    }
    _ = helperClient.stopVpnBridge()
  }
}
