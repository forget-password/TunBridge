import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private let diagnosticsService = NetworkDiagnosticsService()
  private let snapshotManager = SystemSnapshotManager()
  private lazy var hotspotService = HotspotManagementService(
    snapshotManager: snapshotManager
  )
  private let helperClient = HelperClientService()
  private let adbService = AdbWirelessService()
  private let diagnosticsQueue = DispatchQueue(
    label: "com.tunbridge.diagnostics.readonly",
    qos: .userInitiated
  )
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

    let mgmtChannel = FlutterMethodChannel(
      name: "com.tunbridge/management",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    mgmtChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "UNAVAILABLE", message: "Window deallocated", details: nil))
        return
      }
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "captureSnapshot":
        let reason = args["reason"] as? String ?? "手动创建网络基线快照"
        self.diagnosticsQueue.async {
          do {
            let snap = try self.snapshotManager.captureAndPersistSnapshot(reason: reason)
            DispatchQueue.main.async {
              result(snap.toChannelMap())
            }
          } catch {
            DispatchQueue.main.async {
              result(FlutterError(code: "SNAPSHOT_FAIL", message: error.localizedDescription, details: nil))
            }
          }
        }
      case "listSnapshots":
        self.diagnosticsQueue.async {
          let list = self.snapshotManager.listSnapshots().map { $0.toChannelMap() }
          DispatchQueue.main.async {
            result(list)
          }
        }
      case "verifyBaseline":
        self.diagnosticsQueue.async {
          let report = self.snapshotManager.verifyCurrentStateAgainstLatest()
          DispatchQueue.main.async {
            result(report)
          }
        }
      case "inspectHotspotRuntime":
        self.diagnosticsQueue.async {
          let status = self.hotspotService.inspectHotspotRuntime()
          DispatchQueue.main.async {
            result(status)
          }
        }
      case "verifyHostVpnHealth":
        let port = args["mixedPort"] as? Int ?? 7890
        self.diagnosticsQueue.async {
          let health = self.hotspotService.verifyHostVpnHealth(mixedPort: port)
          DispatchQueue.main.async {
            result(health)
          }
        }
      case "openSharingSettings":
        let ok = self.hotspotService.openInternetSharingSettings()
        result(ok)
      case "loadPreferences":
        result(self.hotspotService.loadPreferences())
      case "savePreferences":
        result(self.hotspotService.savePreferences(args))
      case "inspectHelperStatus":
        self.diagnosticsQueue.async {
          let st = self.helperClient.inspectStatus()
          DispatchQueue.main.async {
            result(st)
          }
        }
      case "installHelper":
        self.diagnosticsQueue.async {
          let res = self.helperClient.installHelper()
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "uninstallHelper":
        self.diagnosticsQueue.async {
          let res = self.helperClient.uninstallHelper()
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "startVpnBridge":
        let bridgeIf = args["bridgeIf"] as? String ?? "bridge100"
        let bridgeSubnet = args["bridgeSubnet"] as? String ?? "192.168.2.0/24"
        let upstreamIf = args["upstreamIf"] as? String ?? ""
        let socksPort = args["socksPort"] as? Int ?? 7890
        let blockIpv6 = args["blockIpv6"] as? Bool ?? true
        self.diagnosticsQueue.async {
          let res = self.helperClient.startVpnBridge(
            bridgeIf: bridgeIf,
            bridgeSubnet: bridgeSubnet,
            upstreamIf: upstreamIf,
            socksPort: socksPort,
            blockIpv6: blockIpv6
          )
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "startDirectBypass":
        let bridgeIf = args["bridgeIf"] as? String ?? "bridge100"
        let bridgeSubnet = args["bridgeSubnet"] as? String ?? "192.168.2.0/24"
        let upstreamIf = args["upstreamIf"] as? String ?? ""
        let upstreamGw = args["upstreamGw"] as? String ?? ""
        self.diagnosticsQueue.async {
          let res = self.helperClient.startDirectBypass(
            bridgeIf: bridgeIf,
            bridgeSubnet: bridgeSubnet,
            upstreamIf: upstreamIf,
            upstreamGw: upstreamGw
          )
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "startLanBridge":
        let bridgeIf = args["bridgeIf"] as? String ?? "bridge100"
        let bridgeSubnet = args["bridgeSubnet"] as? String ?? "192.168.2.0/24"
        let upstreamIf = args["upstreamIf"] as? String ?? ""
        self.diagnosticsQueue.async {
          let res = self.helperClient.startLanBridge(
            bridgeIf: bridgeIf,
            bridgeSubnet: bridgeSubnet,
            upstreamIf: upstreamIf
          )
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "stopVpnBridge":
        self.diagnosticsQueue.async {
          let res = self.helperClient.stopVpnBridge()
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "tryEnableHotspotExperimental":
        let upstreamIf = args["upstreamIf"] as? String ?? ""
        self.diagnosticsQueue.async {
          let res = self.helperClient.tryEnableHotspotExperimental(upstreamIf: upstreamIf)
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "inspectAdbStatus":
        let hotspotSubnet = args["hotspotSubnet"] as? String ?? "192.168.2.0/24"
        self.diagnosticsQueue.async {
          let st = self.adbService.inspectStatus(hotspotSubnet: hotspotSubnet)
          DispatchQueue.main.async {
            result(st)
          }
        }
      case "adbConnect":
        let host = args["host"] as? String ?? ""
        let port = args["port"] as? Int ?? 0
        self.diagnosticsQueue.async {
          let res = self.adbService.connectDevice(host: host, port: port)
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "adbPair":
        let host = args["host"] as? String ?? ""
        let pairingPort = args["pairingPort"] as? Int ?? 0
        let pairingCode = args["pairingCode"] as? String ?? ""
        let connectPort = args["connectPort"] as? Int ?? 0
        self.diagnosticsQueue.async {
          let res = self.adbService.pairDevice(
            host: host,
            pairingPort: pairingPort,
            pairingCode: pairingCode,
            connectPort: connectPort
          )
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "adbDisconnect":
        let endpoint = args["endpoint"] as? String ?? ""
        self.diagnosticsQueue.async {
          let res = self.adbService.disconnectDevice(endpoint: endpoint)
          DispatchQueue.main.async {
            result(res)
          }
        }
      case "adbRestartServer":
        self.diagnosticsQueue.async {
          let res = self.adbService.restartServerAndRefresh()
          DispatchQueue.main.async {
            result(res)
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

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
