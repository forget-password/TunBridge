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

      if !running {
        transport.closePersistent()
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
      "rm -f \"\(Self.plistPath)\" \"\(Self.installedBinaryPath)\" \"\(Self.socketPath)\"",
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

  func startVpnBridge(
    bridgeIf: String,
    bridgeSubnet: String,
    upstreamIf: String,
    socksPort: Int,
    blockIpv6: Bool
  ) -> [String: Any] {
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

    let req: [String: Any] = [
      "action": "start",
      "bridgeIf": bridgeIf,
      "bridgeSubnet": bridgeSubnet,
      "upstreamIf": upstreamIf,
      "socksPort": socksPort,
      "blockIpv6": blockIpv6,
    ]

    guard let resp = transport.sendPersistent(req) else {
      transport.closePersistent()
      return [
        "succeeded": false,
        "running": false,
        "message": "tunbridge-helper 启动转发无响应",
      ]
    }

    let ok = resp["ok"] as? Bool ?? false
    let running = resp["running"] as? Bool ?? false
    let utun = resp["utunName"] as? String ?? ""
    let rules = resp["activeRules"] as? String ?? ""
    let locked = resp["killSwitchLocked"] as? Bool ?? false

    if !ok || !running {
      transport.closePersistent()
      return [
        "succeeded": false,
        "running": false,
        "message": resp["message"] as? String ?? "启动热点 VPN 转发失败",
      ]
    }

    return [
      "succeeded": true,
      "running": true,
      "mode": "vpn",
      "killSwitchLocked": locked,
      "utunName": utun,
      "pfAnchor": resp["pfAnchor"] as? String ?? "com.apple/050.tunbridge",
      "activeRules": rules,
      "socksPort": socksPort,
      "message": resp["message"] as? String ?? "热点 VPN 转发已启动",
    ]
  }

  func startDirectBypass(
    bridgeIf: String,
    bridgeSubnet: String,
    upstreamIf: String,
    upstreamGw: String
  ) -> [String: Any] {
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

    let req: [String: Any] = [
      "action": "start_direct",
      "bridgeIf": bridgeIf,
      "bridgeSubnet": bridgeSubnet,
      "upstreamIf": upstreamIf,
      "upstreamGw": upstreamGw,
    ]

    guard let resp = transport.sendPersistent(req) else {
      transport.closePersistent()
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "tunbridge-helper 启动直连跳过 VPN 无响应",
      ]
    }

    let ok = resp["ok"] as? Bool ?? false
    let running = resp["running"] as? Bool ?? false
    let rules = resp["activeRules"] as? String ?? ""

    if !ok || !running {
      transport.closePersistent()
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": resp["message"] as? String ?? "启用热点直连跳过 VPN 失败",
      ]
    }

    return [
      "succeeded": true,
      "running": true,
      "mode": "direct_bypass",
      "killSwitchLocked": false,
      "utunName": "",
      "pfAnchor": resp["pfAnchor"] as? String ?? "com.apple/050.tunbridge",
      "activeRules": rules,
      "socksPort": 0,
      "message": resp["message"] as? String ?? "已启用热点直连跳过宿主机 VPN",
    ]
  }

  func startLanBridge(
    bridgeIf: String,
    bridgeSubnet: String,
    upstreamIf: String
  ) -> [String: Any] {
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

    let req: [String: Any] = [
      "action": "start_lan_bridge",
      "bridgeIf": bridgeIf,
      "bridgeSubnet": bridgeSubnet,
      "upstreamIf": upstreamIf,
    ]

    guard let resp = transport.sendPersistent(req) else {
      transport.closePersistent()
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": "tunbridge-helper 启动跨网卡互联桥接无响应",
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
        "message": resp["message"] as? String ?? "启用热点跨网卡互联桥接失败",
      ]
    }

    return [
      "succeeded": true,
      "running": true,
      "mode": "lan_bridge",
      "killSwitchLocked": false,
      "utunName": "",
      "pfAnchor": resp["pfAnchor"] as? String ?? "com.apple/050.tunbridge",
      "activeRules": resp["activeRules"] as? String ?? "",
      "socksPort": 0,
      "message": resp["message"] as? String ?? "已启用热点跨网卡局域网互联桥接",
    ]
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
      "startVpnBridge",
      "startDirectBypass",
      "startLanBridge",
      "stopVpnBridge",
      "tryEnableHotspotExperimental",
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
    case "startVpnBridge":
      let bridgeIf = args["bridgeIf"] as? String ?? "bridge100"
      let bridgeSubnet = args["bridgeSubnet"] as? String ?? "192.168.2.0/24"
      let upstreamIf = args["upstreamIf"] as? String ?? ""
      let socksPort = args["socksPort"] as? Int ?? 7890
      let blockIpv6 = args["blockIpv6"] as? Bool ?? true
      queue.async { [client] in
        let res = client.startVpnBridge(
          bridgeIf: bridgeIf,
          bridgeSubnet: bridgeSubnet,
          upstreamIf: upstreamIf,
          socksPort: socksPort,
          blockIpv6: blockIpv6
        )
        DispatchQueue.main.async { result(res) }
      }
    case "startDirectBypass":
      let bridgeIf = args["bridgeIf"] as? String ?? "bridge100"
      let bridgeSubnet = args["bridgeSubnet"] as? String ?? "192.168.2.0/24"
      let upstreamIf = args["upstreamIf"] as? String ?? ""
      let upstreamGw = args["upstreamGw"] as? String ?? ""
      queue.async { [client] in
        let res = client.startDirectBypass(
          bridgeIf: bridgeIf,
          bridgeSubnet: bridgeSubnet,
          upstreamIf: upstreamIf,
          upstreamGw: upstreamGw
        )
        DispatchQueue.main.async { result(res) }
      }
    case "startLanBridge":
      let bridgeIf = args["bridgeIf"] as? String ?? "bridge100"
      let bridgeSubnet = args["bridgeSubnet"] as? String ?? "192.168.2.0/24"
      let upstreamIf = args["upstreamIf"] as? String ?? ""
      queue.async { [client] in
        let res = client.startLanBridge(
          bridgeIf: bridgeIf,
          bridgeSubnet: bridgeSubnet,
          upstreamIf: upstreamIf
        )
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
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
