import AppKit
import Darwin
import Foundation

final class HelperClientService {
  static let helperLabel = "com.tunbridge.helper"
  static let plistPath = "/Library/LaunchDaemons/com.tunbridge.helper.plist"
  static let installedBinaryPath = "/Library/PrivilegedHelperTools/com.tunbridge.helper"
  static let socketPath = "/var/run/tunbridge-helper.sock"

  private let lock = NSLock()
  private var activeFd: Int32 = -1
  private var lastUtunName: String = ""
  private var lastActiveRules: String = ""
  private var lastKillSwitchLocked: Bool = false
  private var lastSocksPort: Int = 0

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

  var isConnected: Bool {
    lock.lock()
    defer { lock.unlock() }
    return activeFd >= 0
  }

  // Strictly read-only when idle: NEVER connects to the Unix socket when not running,
  // so launchd Socket Activation keeps 0 helper processes running (0 CPU / 0 RAM).
  func inspectStatus() -> [String: Any] {
    let installed = isInstalled
    let outdated = needsUpdate
    lock.lock()
    let fd = activeFd
    lock.unlock()

    if fd < 0 {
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

    let req: [String: Any] = ["action": "status"]
    if let resp = sendOnPersistentConnection(req) {
      let running = resp["running"] as? Bool ?? false
      let mode = resp["mode"] as? String ?? (running ? "vpn" : "idle")
      let locked = resp["killSwitchLocked"] as? Bool ?? false
      let utun = resp["utunName"] as? String ?? ""
      let rules = resp["activeRules"] as? String ?? ""
      let port = resp["socksPort"] as? Int ?? 0
      lock.lock()
      lastUtunName = utun
      lastActiveRules = rules
      lastKillSwitchLocked = locked
      lastSocksPort = port
      lock.unlock()

      if !running {
        closePersistentConnection()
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

    closePersistentConnection()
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

    let (ok, errMsg) = runWithAdminPrivileges(cmd)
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

    let (ok, errMsg) = runWithAdminPrivileges(cmd)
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

    closePersistentConnection()
    let fd = connectUnixSocket(path: Self.socketPath)
    guard fd >= 0 else {
      return [
        "succeeded": false,
        "running": false,
        "message": "无法连接 \(Self.socketPath)，请尝试重新安装授权服务",
      ]
    }

    lock.lock()
    activeFd = fd
    lock.unlock()

    let req: [String: Any] = [
      "action": "start",
      "bridgeIf": bridgeIf,
      "bridgeSubnet": bridgeSubnet,
      "upstreamIf": upstreamIf,
      "socksPort": socksPort,
      "blockIpv6": blockIpv6,
    ]

    guard let resp = sendOnPersistentConnection(req) else {
      closePersistentConnection()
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
      closePersistentConnection()
      return [
        "succeeded": false,
        "running": false,
        "message": resp["message"] as? String ?? "启动热点 VPN 转发失败",
      ]
    }

    lock.lock()
    lastUtunName = utun
    lastActiveRules = rules
    lastKillSwitchLocked = locked
    lastSocksPort = socksPort
    lock.unlock()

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

    // Reuse existing persistent connection if already connected (e.g. switching from VPN to Direct Bypass)
    if !isConnected {
      let fd = connectUnixSocket(path: Self.socketPath)
      guard fd >= 0 else {
        return [
          "succeeded": false,
          "running": false,
          "mode": "idle",
          "message": "无法连接 \(Self.socketPath)",
        ]
      }
      lock.lock()
      activeFd = fd
      lock.unlock()
    }

    let req: [String: Any] = [
      "action": "start_direct",
      "bridgeIf": bridgeIf,
      "bridgeSubnet": bridgeSubnet,
      "upstreamIf": upstreamIf,
      "upstreamGw": upstreamGw,
    ]

    guard let resp = sendOnPersistentConnection(req) else {
      closePersistentConnection()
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
      closePersistentConnection()
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": resp["message"] as? String ?? "启用热点直连跳过 VPN 失败",
      ]
    }

    lock.lock()
    lastUtunName = ""
    lastActiveRules = rules
    lastKillSwitchLocked = false
    lastSocksPort = 0
    lock.unlock()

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

    if !isConnected {
      let fd = connectUnixSocket(path: Self.socketPath)
      guard fd >= 0 else {
        return [
          "succeeded": false,
          "running": false,
          "mode": "idle",
          "message": "无法连接 \(Self.socketPath)",
        ]
      }
      lock.lock()
      activeFd = fd
      lock.unlock()
    }

    let req: [String: Any] = [
      "action": "start_lan_bridge",
      "bridgeIf": bridgeIf,
      "bridgeSubnet": bridgeSubnet,
      "upstreamIf": upstreamIf,
    ]

    guard let resp = sendOnPersistentConnection(req) else {
      closePersistentConnection()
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
      closePersistentConnection()
      return [
        "succeeded": false,
        "running": false,
        "mode": "idle",
        "message": resp["message"] as? String ?? "启用热点跨网卡互联桥接失败",
      ]
    }

    lock.lock()
    lastUtunName = ""
    lastActiveRules = ""
    lastKillSwitchLocked = false
    lastSocksPort = 0
    lock.unlock()

    return [
      "succeeded": true,
      "running": true,
      "mode": "lan_bridge",
      "killSwitchLocked": false,
      "utunName": "",
      "pfAnchor": resp["pfAnchor"] as? String ?? "com.apple/050.tunbridge",
      "activeRules": "",
      "socksPort": 0,
      "message": resp["message"] as? String ?? "已启用热点跨网卡局域网互联桥接",
    ]
  }

  func stopVpnBridge() -> [String: Any] {
    var msg = "热点转发已停止"
    if isConnected {
      if let resp = sendOnPersistentConnection(["action": "stop"]) {
        msg = resp["message"] as? String ?? msg
      }
      closePersistentConnection()
    }
    lock.lock()
    lastUtunName = ""
    lastActiveRules = ""
    lastKillSwitchLocked = false
    lastSocksPort = 0
    lock.unlock()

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

  // Optional Mode 2 (explicit user opt-in): ask helper to enable Internet Sharing via nat.plist.
  // Uses a short-lived connection so the helper exits immediately afterwards.
  func tryEnableHotspotExperimental(upstreamIf: String) -> [String: Any] {
    guard isInstalled else {
      return [
        "succeeded": false,
        "message": "未安装按需授权服务，无法执行实验性自动拉起，将跳转系统设置",
      ]
    }
    let fd = connectUnixSocket(path: Self.socketPath)
    guard fd >= 0 else {
      return [
        "succeeded": false,
        "message": "连接授权服务失败，将跳转系统设置",
      ]
    }
    defer { close(fd) }

    let req: [String: Any] = [
      "action": "try_enable_hotspot",
      "upstreamIf": upstreamIf,
    ]
    guard let resp = sendRaw(fd: fd, payload: req) else {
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

  // MARK: - Socket & Bundle Helpers

  private func findBundledHelperBinary() -> String? {
    guard let resPath = Bundle.main.path(forResource: "tunbridge-helper", ofType: nil),
          FileManager.default.isExecutableFile(atPath: resPath) else {
      return nil
    }
    return resPath
  }

  private func connectUnixSocket(path: String) -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return -1 }

    var tv = timeval(tv_sec: 5, tv_usec: 0)
    _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = path.utf8CString
    let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
    guard pathBytes.count <= maxLen else {
      close(fd)
      return -1
    }
    withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
      ptr.withMemoryRebound(to: CChar.self, capacity: maxLen) { dst in
        for i in 0..<pathBytes.count {
          dst[i] = pathBytes[i]
        }
      }
    }

    let rc = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    if rc != 0 {
      close(fd)
      return -1
    }
    return fd
  }

  private func sendOnPersistentConnection(_ payload: [String: Any]) -> [String: Any]? {
    lock.lock()
    let fd = activeFd
    lock.unlock()
    guard fd >= 0 else { return nil }
    return sendRaw(fd: fd, payload: payload)
  }

  private func sendRaw(fd: Int32, payload: [String: Any]) -> [String: Any]? {
    guard var data = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
      return nil
    }
    data.append(0x0A) // newline delimiter

    let written = data.withUnsafeBytes { rawBuf -> Int in
      guard let base = rawBuf.baseAddress else { return -1 }
      return send(fd, base, data.count, 0)
    }
    guard written == data.count else { return nil }

    var lineData = Data()
    var byteBuf = [UInt8](repeating: 0, count: 1024)
    while true {
      let n = recv(fd, &byteBuf, byteBuf.count, 0)
      if n <= 0 { break }
      lineData.append(byteBuf, count: n)
      if let nlIdx = lineData.firstIndex(of: 0x0A) {
        lineData = lineData.subdata(in: 0..<nlIdx)
        break
      }
    }
    guard !lineData.isEmpty,
          let obj = try? JSONSerialization.jsonObject(with: lineData, options: []) as? [String: Any] else {
      return nil
    }
    return obj
  }

  private func closePersistentConnection() {
    lock.lock()
    let fd = activeFd
    activeFd = -1
    lock.unlock()
    if fd >= 0 {
      close(fd)
    }
  }

  private func runWithAdminPrivileges(_ shellCommand: String) -> (Bool, String) {
    let escaped = shellCommand
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
    let source = "do shell script \"\(escaped)\" with administrator privileges"
    var errorDict: NSDictionary?
    let script = NSAppleScript(source: source)
    _ = script?.executeAndReturnError(&errorDict)
    if let err = errorDict {
      let msg = err[NSAppleScript.errorMessage] as? String ?? "管理员授权取消"
      return (false, msg)
    }
    return (true, "")
  }
}
