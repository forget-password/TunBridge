import FlutterMacOS
import Foundation

final class HelperClientService {
  static let helperLabel = "com.tunbridge.helper"
  static let plistPath = "/Library/LaunchDaemons/com.tunbridge.helper.plist"
  static let installedBinaryPath = "/Library/PrivilegedHelperTools/com.tunbridge.helper"
  static let socketPath = "/var/run/tunbridge-helper.sock"

  private let transport = HelperSocketTransport(socketPath: HelperClientService.socketPath)

  var isInstalled: Bool {
    let fm = FileManager.default
    return fm.fileExists(atPath: Self.plistPath) && fm.fileExists(atPath: Self.installedBinaryPath)
  }

  var needsUpdate: Bool {
    guard isInstalled, let bundled = findBundledHelperBinary() else {
      return false
    }
    return !FileManager.default.contentsEqual(atPath: Self.installedBinaryPath, andPath: bundled)
  }

  // Strictly read-only when idle: NEVER connects to the Unix socket when not running,
  // so launchd Socket Activation keeps 0 helper processes running (0 CPU / 0 RAM).
  func inspectStatus() -> [String: Any] {
    let installed = isInstalled
    let outdated = needsUpdate

    if !transport.isConnected {
      return [
        "installed": installed,
        "needsUpdate": outdated,
        "running": false,
        "mode": "idle",
        "killSwitchLocked": false,
        "utunName": "",
        "pfAnchor": "com.apple/050.tunbridge",
        "activeRules": "",
        "socksPort": 0,
        "clientMetrics": [String: Any](),
        "portForwardMetrics": [[String: Any]](),
        "message": installed
          ? (outdated ? "检测到新版底层引擎，建议点击「更新授权服务」" : "授权服务已就绪 (空闲 0 进程)")
          : "尚未安装按需授权服务",
      ]
    }

    if let resp = transport.sendPersistent(["action": "status"]) {
      let running = resp["running"] as? Bool ?? false
      let mode = resp["mode"] as? String ?? (running ? "vpn" : "idle")
      let locked = resp["killSwitchLocked"] as? Bool ?? false
      let utun = resp["utunName"] as? String ?? ""
      let rules = resp["activeRules"] as? String ?? ""
      let port = resp["socksPort"] as? Int ?? 0
      let clientMetrics = resp["clientMetrics"] as? [String: Any] ?? [:]
      let portForwardMetrics = resp["portForwardMetrics"] as? [[String: Any]] ?? []

      if !running {
        if let pcapResp = transport.sendPersistent(["action": "pcap_status"]),
           let pcapSt = pcapResp["pcapStatus"] as? [String: Any],
           (pcapSt["capturing"] as? Bool) == true {
          // Keep persistent socket open while packet capture is running
        } else {
          transport.closePersistent()
        }
      }
      return [
        "installed": installed,
        "needsUpdate": outdated,
        "running": running,
        "mode": mode,
        "killSwitchLocked": locked,
        "utunName": utun,
        "pfAnchor": resp["pfAnchor"] as? String ?? "com.apple/050.tunbridge",
        "activeRules": rules,
        "socksPort": port,
        "clientMetrics": clientMetrics,
        "portForwardMetrics": portForwardMetrics,
        "message": resp["message"] as? String ?? "ok",
      ]
    }

    transport.closePersistent()
    return [
      "installed": installed,
      "needsUpdate": outdated,
      "running": false,
      "mode": "idle",
      "killSwitchLocked": false,
      "utunName": "",
      "pfAnchor": "com.apple/050.tunbridge",
      "activeRules": "",
      "socksPort": 0,
      "clientMetrics": [String: Any](),
      "portForwardMetrics": [[String: Any]](),
      "message": "底层引擎连接已断开并自动清理",
    ]
  }

  func installHelper() -> [String: Any] {
    _ = stopVpnBridge()
    guard let bundledBin = findBundledHelperBinary() else {
      return [
        "succeeded": false,
        "installed": isInstalled,
        "message": "未找到内置 tunbridge-helper 二进制，请先编译 Go 引擎",
      ]
    }

    let plistContent = """
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>\(Self.helperLabel)</string>
  <key>ProgramArguments</key>
  <array>
    <string>\(Self.installedBinaryPath)</string>
  </array>
  <key>Sockets</key>
  <dict>
    <key>Listeners</key>
    <dict>
      <key>SockPathName</key>
      <string>\(Self.socketPath)</string>
      <key>SockPathMode</key>
      <integer>438</integer>
    </dict>
  </dict>
  <key>Umask</key>
  <integer>0</integer>
  <key>ThrottleInterval</key>
  <integer>0</integer>
  <key>ProcessType</key>
  <string>Interactive</string>
  <key>LowPriorityIO</key>
  <false/>
</dict>
</plist>
"""

    let tmpPlist = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("com.tunbridge.helper.plist")
    do {
      try plistContent.write(to: tmpPlist, atomically: true, encoding: .utf8)
    } catch {
      return [
        "succeeded": false,
        "installed": isInstalled,
        "message": "生成 LaunchDaemon 配置失败: \(error.localizedDescription)",
      ]
    }

    let cmd = [
      "mkdir -p /Library/PrivilegedHelperTools",
      "launchctl bootout system/\(Self.helperLabel) 2>/dev/null || true",
      "cp -f \"\(bundledBin)\" \"\(Self.installedBinaryPath)\"",
      "chown root:wheel \"\(Self.installedBinaryPath)\"",
      "chmod 755 \"\(Self.installedBinaryPath)\"",
      "cp -f \"\(tmpPlist.path)\" \"\(Self.plistPath)\"",
      "chown root:wheel \"\(Self.plistPath)\"",
      "chmod 644 \"\(Self.plistPath)\"",
      "launchctl bootstrap system \"\(Self.plistPath)\"",
    ].joined(separator: " && ")

    let (ok, errMsg) = HelperSocketTransport.runWithAdminPrivileges(cmd)
    try? FileManager.default.removeItem(at: tmpPlist)

    if !ok {
      return [
        "succeeded": false,
        "installed": isInstalled,
        "message": "安装按需授权服务失败: \(errMsg)",
      ]
    }
    return [
      "succeeded": true,
      "installed": isInstalled,
      "needsUpdate": needsUpdate,
      "message": "按需授权服务已安装/更新为最新版本（空闲 0 进程常驻，后续开关免密）",
    ]
  }

  func uninstallHelper() -> [String: Any] {
    _ = stopVpnBridge()

    let cmd = [
      "/sbin/pfctl -a com.apple/050.tunbridge -F all 2>/dev/null || true",
      "launchctl bootout system/\(Self.helperLabel) 2>/dev/null || true",
      "rm -f \"\(Self.plistPath)\" \"\(Self.installedBinaryPath)\" \"\(Self.socketPath)\" /tmp/tunbridge-capture.pcap",
    ].joined(separator: " && ")

    let (ok, errMsg) = HelperSocketTransport.runWithAdminPrivileges(cmd)
    if !ok {
      return [
        "succeeded": false,
        "installed": isInstalled,
        "message": "卸载授权服务失败: \(errMsg)",
      ]
    }
    return [
      "succeeded": true,
      "installed": isInstalled,
      "message": "已彻底卸载授权服务并清理所有残留文件",
    ]
  }

  func applyGatewaySpec(_ spec: [String: Any]) -> [String: Any] {
    let mode = spec["mode"] as? String ?? "idle"
    if mode == "idle" || mode.isEmpty {
      return stopVpnBridge()
    }
    guard isInstalled else {
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "请先安装按需授权服务（仅首次需要管理员密码）",
      ]
    }
    guard transport.connectPersistent(forceReconnect: false) else {
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "无法连接 \(Self.socketPath)，请尝试重新安装授权服务",
      ]
    }

    let req: [String: Any] = [
      "action": "apply_spec",
      "spec": spec,
    ]
    return parseGatewayActionResponse(
      transport.sendPersistent(req),
      expectedMode: mode,
      requestedSocksPort: spec["socksPort"] as? Int ?? 0
    )
  }

  func startVpnBridge(args: [String: Any]) -> [String: Any] {
    guard isInstalled else {
      return [
        "succeeded": false,
        "running": false,
        "message": "请先安装按需授权服务（仅首次需要管理员密码）",
      ]
    }
    guard transport.connectPersistent(forceReconnect: true) else {
      return [
        "succeeded": false,
        "running": false,
        "message": "无法连接 \(Self.socketPath)，请尝试重新安装授权服务",
      ]
    }

    let socksPort = args["socksPort"] as? Int ?? 7890
    var req: [String: Any] = [
      "action": "start",
      "bridgeIf": args["bridgeIf"] as? String ?? "bridge100",
      "bridgeSubnet": args["bridgeSubnet"] as? String ?? "192.168.2.0/24",
      "upstreamIf": args["upstreamIf"] as? String ?? "",
      "upstreamGw": args["upstreamGw"] as? String ?? "",
      "socksPort": socksPort,
      "blockIpv6": args["blockIpv6"] as? Bool ?? true,
    ]
    attachOptionalRules(from: args, into: &req)
    return parseGatewayActionResponse(
      transport.sendPersistent(req),
      expectedMode: "vpn",
      requestedSocksPort: socksPort
    )
  }

  func startDirectBypass(args: [String: Any]) -> [String: Any] {
    guard isInstalled else {
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "尚未安装按需授权服务",
      ]
    }
    guard transport.connectPersistent(forceReconnect: false) else {
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "无法连接 \(Self.socketPath)",
      ]
    }

    var req: [String: Any] = [
      "action": "start_direct",
      "bridgeIf": args["bridgeIf"] as? String ?? "bridge100",
      "bridgeSubnet": args["bridgeSubnet"] as? String ?? "192.168.2.0/24",
      "upstreamIf": args["upstreamIf"] as? String ?? "",
      "upstreamGw": args["upstreamGw"] as? String ?? "",
      "socksPort": args["socksPort"] as? Int ?? 0,
      "blockIpv6": args["blockIpv6"] as? Bool ?? true,
    ]
    attachOptionalRules(from: args, into: &req)
    return parseGatewayActionResponse(
      transport.sendPersistent(req),
      expectedMode: "direct_bypass",
      requestedSocksPort: 0
    )
  }

  func startLanBridge(args: [String: Any]) -> [String: Any] {
    guard isInstalled else {
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "尚未安装按需授权服务",
      ]
    }
    guard transport.connectPersistent(forceReconnect: false) else {
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "无法连接 \(Self.socketPath)",
      ]
    }

    var req: [String: Any] = [
      "action": "start_lan_bridge",
      "bridgeIf": args["bridgeIf"] as? String ?? "bridge100",
      "bridgeSubnet": args["bridgeSubnet"] as? String ?? "192.168.2.0/24",
      "upstreamIf": args["upstreamIf"] as? String ?? "",
      "upstreamGw": args["upstreamGw"] as? String ?? "",
      "socksPort": args["socksPort"] as? Int ?? 0,
      "blockIpv6": args["blockIpv6"] as? Bool ?? true,
    ]
    attachOptionalRules(from: args, into: &req)
    return parseGatewayActionResponse(
      transport.sendPersistent(req),
      expectedMode: "lan_bridge",
      requestedSocksPort: 0
    )
  }

  func stopVpnBridge() -> [String: Any] {
    var msg = "热点转发已停止"
    if transport.isConnected {
      if let resp = transport.sendPersistent(["action": "stop"]) {
        msg = resp["message"] as? String ?? msg
      }
      transport.closePersistent()
    }

    return [
      "succeeded": true,
      "running": false,
      "mode": "idle",
      "killSwitchLocked": false,
      "utunName": "",
      "pfAnchor": "com.apple/050.tunbridge",
      "activeRules": "",
      "socksPort": 0,
      "clientMetrics": [String: Any](),
      "portForwardMetrics": [[String: Any]](),
      "message": msg,
    ]
  }

  func tryEnableHotspotExperimental(upstreamIf: String) -> [String: Any] {
    guard isInstalled else {
      return [
        "succeeded": false,
        "message": "未安装按需授权服务，无法执行实验性自动拉起，将跳转系统设置",
      ]
    }
    guard let resp = transport.sendOneShot([
      "action": "try_enable_hotspot",
      "upstreamIf": upstreamIf,
    ]) else {
      return [
        "succeeded": false,
        "message": "实验性自动拉起无响应，将跳转系统设置",
      ]
    }
    return [
      "succeeded": resp["ok"] as? Bool ?? false,
      "message": resp["message"] as? String ?? "",
    ]
  }

  // MARK: - Packet Capture IPC

  func startPacketCapture(config: [String: Any]) -> [String: Any] {
    guard isInstalled else {
      return [
        "ok": false,
        "capturing": false,
        "interface": config["interface"] as? String ?? "bridge100",
        "filterSummary": "",
        "capturedPackets": 0,
        "capturedBytes": 0,
        "pcapFilePath": "",
        "elapsedSec": 0,
        "packets": [[String: Any]](),
        "message": "请先安装按需授权服务后再使用 BPF 抓包诊断",
      ]
    }
    guard transport.connectPersistent(forceReconnect: false) else {
      return [
        "ok": false,
        "capturing": false,
        "interface": config["interface"] as? String ?? "bridge100",
        "filterSummary": "",
        "capturedPackets": 0,
        "capturedBytes": 0,
        "pcapFilePath": "",
        "elapsedSec": 0,
        "packets": [[String: Any]](),
        "message": "无法连接 \(Self.socketPath)",
      ]
    }
    guard let resp = transport.sendPersistent([
      "action": "pcap_start",
      "pcapConfig": config,
    ]), let pcapSt = resp["pcapStatus"] as? [String: Any] else {
      return [
        "ok": false,
        "capturing": false,
        "interface": config["interface"] as? String ?? "bridge100",
        "filterSummary": "",
        "capturedPackets": 0,
        "capturedBytes": 0,
        "pcapFilePath": "",
        "elapsedSec": 0,
        "packets": [[String: Any]](),
        "message": "tunbridge-helper 启动抓包无响应",
      ]
    }
    if (resp["running"] as? Bool) != true && (pcapSt["capturing"] as? Bool) != true {
      transport.closePersistent()
    }
    return pcapSt
  }

  func stopPacketCapture() -> [String: Any] {
    guard transport.isConnected else {
      return emptyPcapStatus(message: "抓包已停止")
    }
    guard let resp = transport.sendPersistent(["action": "pcap_stop"]),
          let pcapSt = resp["pcapStatus"] as? [String: Any] else {
      return emptyPcapStatus(message: "抓包已停止")
    }
    if (resp["running"] as? Bool) != true {
      transport.closePersistent()
    }
    return pcapSt
  }

  func clearPacketCapture() -> [String: Any] {
    if !transport.isConnected {
      try? FileManager.default.removeItem(atPath: "/tmp/tunbridge-capture.pcap")
      return emptyPcapStatus(message: "已清空抓包记录")
    }
    let resp = transport.sendPersistent(["action": "pcap_clear"])
    if (resp?["running"] as? Bool) != true {
      transport.closePersistent()
    }
    if let pcapSt = resp?["pcapStatus"] as? [String: Any] {
      return pcapSt
    }
    return emptyPcapStatus(message: "已清空抓包记录")
  }

  func inspectPacketCaptureStatus() -> [String: Any] {
    // Strictly preserve 0-process idle state when disconnected!
    if !transport.isConnected {
      let hasFile = (try? FileManager.default.attributesOfItem(atPath: "/tmp/tunbridge-capture.pcap")[.size] as? UInt64 ?? 0) ?? 0 > 24
      return emptyPcapStatus(
        pcapFilePath: hasFile ? "/tmp/tunbridge-capture.pcap" : "",
        message: "空闲"
      )
    }
    guard let resp = transport.sendPersistent(["action": "pcap_status"]),
          let pcapSt = resp["pcapStatus"] as? [String: Any] else {
      return emptyPcapStatus(message: "空闲")
    }
    if (resp["running"] as? Bool) != true && (pcapSt["capturing"] as? Bool) != true {
      transport.closePersistent()
    }
    return pcapSt
  }

  // MARK: - Private Helpers

  private func emptyPcapStatus(pcapFilePath: String = "", message: String) -> [String: Any] {
    return [
      "ok": true,
      "capturing": false,
      "interface": "bridge100",
      "filterSummary": "",
      "capturedPackets": 0,
      "capturedBytes": 0,
      "pcapFilePath": pcapFilePath,
      "elapsedSec": 0,
      "packets": [[String: Any]](),
      "message": message,
    ]
  }

  private func attachOptionalRules(from args: [String: Any], into req: inout [String: Any]) {
    if let policies = args["clientPolicies"] as? [[String: Any]] {
      req["clientPolicies"] = policies
    }
    if let forwards = args["portForwards"] as? [[String: Any]] {
      req["portForwards"] = forwards
    }
    if let dnsRules = args["customDnsRules"] as? [[String: Any]] {
      req["customDnsRules"] = dnsRules
    }
  }

  private func parseGatewayActionResponse(
    _ resp: [String: Any]?,
    expectedMode: String,
    requestedSocksPort: Int
  ) -> [String: Any] {
    guard let resp = resp else {
      transport.closePersistent()
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "tunbridge-helper 无响应",
      ]
    }
    let ok = resp["ok"] as? Bool ?? false
    let running = resp["running"] as? Bool ?? false
    if !ok || !running {
      transport.closePersistent()
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": resp["message"] as? String ?? "操作失败",
      ]
    }
    return [
      "succeeded": true,
      "running": true,
      "mode": resp["mode"] as? String ?? expectedMode,
      "killSwitchLocked": resp["killSwitchLocked"] as? Bool ?? false,
      "utunName": resp["utunName"] as? String ?? "",
      "pfAnchor": resp["pfAnchor"] as? String ?? "com.apple/050.tunbridge",
      "activeRules": resp["activeRules"] as? String ?? "",
      "socksPort": resp["socksPort"] as? Int ?? requestedSocksPort,
      "clientMetrics": resp["clientMetrics"] as? [String: Any] ?? [:],
      "portForwardMetrics": resp["portForwardMetrics"] as? [[String: Any]] ?? [],
      "message": resp["message"] as? String ?? "ok",
    ]
  }

  private func findBundledHelperBinary() -> String? {
    guard let resPath = Bundle.main.path(forResource: "tunbridge-helper", ofType: nil),
          FileManager.default.isExecutableFile(atPath: resPath) else {
      return nil
    }
    return resPath
  }
}

final class HelperFeatureHandler: FlutterFeatureHandler {
  private let client: HelperClientService

  init(client: HelperClientService) {
    self.client = client
  }

  var channelName: String { TunBridgeChannelName.management }
  var supportedMethods: Set<String> {
    [
      "inspectHelperStatus",
      "installHelper",
      "uninstallHelper",
      "applyGatewaySpec",
      "startVpnBridge",
      "startDirectBypass",
      "startLanBridge",
      "stopVpnBridge",
      "tryEnableHotspotExperimental",
      "pcapStart",
      "pcapStop",
      "pcapClear",
      "pcapStatus",
    ]
  }

  func handle(
    method: String,
    args: [String: Any],
    queue: DispatchQueue,
    result: @escaping FlutterResult
  ) {
    switch method {
    case "inspectHelperStatus":
      queue.async { [client] in
        let st = client.inspectStatus()
        DispatchQueue.main.async { result(st) }
      }
    case "installHelper":
      queue.async { [client] in
        let res = client.installHelper()
        DispatchQueue.main.async { result(res) }
      }
    case "uninstallHelper":
      queue.async { [client] in
        let res = client.uninstallHelper()
        DispatchQueue.main.async { result(res) }
      }
    case "applyGatewaySpec":
      let spec = args["spec"] as? [String: Any] ?? args
      queue.async { [client] in
        let res = client.applyGatewaySpec(spec)
        DispatchQueue.main.async { result(res) }
      }
    case "startVpnBridge":
      queue.async { [client] in
        let res = client.startVpnBridge(args: args)
        DispatchQueue.main.async { result(res) }
      }
    case "startDirectBypass":
      queue.async { [client] in
        let res = client.startDirectBypass(args: args)
        DispatchQueue.main.async { result(res) }
      }
    case "startLanBridge":
      queue.async { [client] in
        let res = client.startLanBridge(args: args)
        DispatchQueue.main.async { result(res) }
      }
    case "stopVpnBridge":
      queue.async { [client] in
        let res = client.stopVpnBridge()
        DispatchQueue.main.async { result(res) }
      }
    case "tryEnableHotspotExperimental":
      let upstreamIf = args["upstreamIf"] as? String ?? ""
      queue.async { [client] in
        let res = client.tryEnableHotspotExperimental(upstreamIf: upstreamIf)
        DispatchQueue.main.async { result(res) }
      }
    case "pcapStart":
      queue.async { [client] in
        let res = client.startPacketCapture(config: args)
        DispatchQueue.main.async { result(res) }
      }
    case "pcapStop":
      queue.async { [client] in
        let res = client.stopPacketCapture()
        DispatchQueue.main.async { result(res) }
      }
    case "pcapClear":
      queue.async { [client] in
        let res = client.clearPacketCapture()
        DispatchQueue.main.async { result(res) }
      }
    case "pcapStatus":
      queue.async { [client] in
        let res = client.inspectPacketCaptureStatus()
        DispatchQueue.main.async { result(res) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
