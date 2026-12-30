import FlutterMacOS
import Foundation

final class HotspotAndAuditFeatureHandler: FlutterFeatureHandler {
  private let hotspotService: HotspotManagementService
  private let snapshotManager: SystemSnapshotManager

  init(
    hotspotService: HotspotManagementService,
    snapshotManager: SystemSnapshotManager
  ) {
    self.hotspotService = hotspotService
    self.snapshotManager = snapshotManager
  }

  var channelName: String { TunBridgeChannelName.management }
  var supportedMethods: Set<String> {
    [
      "captureSnapshot",
      "listSnapshots",
      "verifyBaseline",
      "inspectHotspotRuntime",
      "verifyHostVpnHealth",
      "openSharingSettings",
      "loadPreferences",
      "savePreferences",
    ]
  }

  func handle(
    method: String,
    args: [String: Any],
    queue: DispatchQueue,
    result: @escaping FlutterResult
  ) {
    switch method {
    case "captureSnapshot":
      let reason = args["reason"] as? String ?? "手动创建网络基线快照"
      queue.async { [snapshotManager] in
        do {
          let snap = try snapshotManager.captureAndPersistSnapshot(reason: reason)
          DispatchQueue.main.async { result(snap.toChannelMap()) }
        } catch {
          DispatchQueue.main.async {
            result(
              FlutterError(
                code: "SNAPSHOT_FAIL",
                message: error.localizedDescription,
                details: nil
              )
            )
          }
        }
      }
    case "listSnapshots":
      queue.async { [snapshotManager] in
        let list = snapshotManager.listSnapshots().map { $0.toChannelMap() }
        DispatchQueue.main.async { result(list) }
      }
    case "verifyBaseline":
      queue.async { [snapshotManager] in
        let report = snapshotManager.verifyCurrentStateAgainstLatest()
        DispatchQueue.main.async { result(report) }
      }
    case "inspectHotspotRuntime":
      queue.async { [hotspotService] in
        let status = hotspotService.inspectHotspotRuntime()
        DispatchQueue.main.async { result(status) }
      }
    case "verifyHostVpnHealth":
      let port = args["mixedPort"] as? Int ?? 7890
      queue.async { [hotspotService] in
        let health = hotspotService.verifyHostVpnHealth(mixedPort: port)
        DispatchQueue.main.async { result(health) }
      }
    case "openSharingSettings":
      result(hotspotService.openInternetSharingSettings())
    case "loadPreferences":
      result(hotspotService.loadPreferences())
    case "savePreferences":
      result(hotspotService.savePreferences(args))
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
