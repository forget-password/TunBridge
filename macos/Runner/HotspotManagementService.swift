import AppKit
import ApplicationServices
import Darwin
import Foundation

final class HotspotManagementService {
  private let snapshotManager: SystemSnapshotManager
  private let defaults = UserDefaults.standard

  private enum PrefKey {
    static let autoResumeEnabled = "tunbridge.autoResumeEnabled"
    static let autoStartMode = "tunbridge.autoStartMode"
    static let lastHotspotWanted = "tunbridge.lastHotspotWanted"
    static let lastVpnBridgeWanted = "tunbridge.lastVpnBridgeWanted"
    static let language = "tunbridge.language"
  }

  init(snapshotManager: SystemSnapshotManager) {
    self.snapshotManager = snapshotManager
  }

  // MARK: - Auto-Resume Preferences (Mode 1 default / Mode 2 opt-in)

  func loadPreferences() -> [String: Any] {
    let autoResume = defaults.object(forKey: PrefKey.autoResumeEnabled) as? Bool ?? true
    let mode = defaults.string(forKey: PrefKey.autoStartMode) ?? "guided"
    let lastHotspot = defaults.bool(forKey: PrefKey.lastHotspotWanted)
    let lastVpn = defaults.bool(forKey: PrefKey.lastVpnBridgeWanted)
    let language = defaults.string(forKey: PrefKey.language) ?? "zh"
    return [
      "autoResumeEnabled": autoResume,
      "autoStartMode": mode,
      "lastHotspotWanted": lastHotspot,
      "lastVpnBridgeWanted": lastVpn,
      "language": language,
    ]
  }

  func savePreferences(_ args: [String: Any]) -> [String: Any] {
    if let v = args["autoResumeEnabled"] as? Bool {
      defaults.set(v, forKey: PrefKey.autoResumeEnabled)
    }
    if let v = args["autoStartMode"] as? String {
      defaults.set(v, forKey: PrefKey.autoStartMode)
    }
    if let v = args["lastHotspotWanted"] as? Bool {
      defaults.set(v, forKey: PrefKey.lastHotspotWanted)
    }
    if let v = args["lastVpnBridgeWanted"] as? Bool {
      defaults.set(v, forKey: PrefKey.lastVpnBridgeWanted)
    }
    if let v = args["language"] as? String {
      defaults.set(v, forKey: PrefKey.language)
    }
    return loadPreferences()
  }

  // MARK: - Live Hotspot & Daemon Status (100% Read-Only, 0 plist edits)

  func inspectHotspotRuntime() -> [String: Any] {
    let psOutput = runReadOnly("/bin/ps", args: ["-axo", "comm="])
    let lines = psOutput.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    let internetSharingRunning = lines.contains { $0.hasSuffix("/InternetSharing") || $0 == "InternetSharing" }
    let bootpdRunning = lines.contains { $0.hasSuffix("/bootpd") || $0 == "bootpd" }

    let (bridgeName, bridgeIp, bridgeSubnet, bridgeUp, apUp) = inspectHotspotInterfaces()
    let (upstreamIf, upstreamGw, splitUtuns) = inspectRoutes()
    let (_, natPrimary) = readNatPlistState()
    let axTrusted = AXIsProcessTrusted()

    var blocker = ""
    var advisory = ""
    if upstreamIf.isEmpty {
      blocker = "未检测到有效物理上游路由，请先检查网络连接"
    } else if upstreamIf == "en0" {
      blocker = "当前上游为 Wi-Fi (en0)，macOS 不支持 Wi-Fi 转 Wi-Fi 热点，请先接入有线网卡 (如 en7)"
    } else if !natPrimary.isEmpty && natPrimary != upstreamIf {
      advisory = "系统共享上次来源网卡为 \(natPrimary)，当前活跃有线出口为 \(upstreamIf)。进入系统设置后请将「共享以下来源的连接」切为 \(upstreamIf) 再打开开关（本工具不修改系统 plist）。"
    }

    return [
      "internetSharingRunning": internetSharingRunning,
      "bootpdRunning": bootpdRunning,
      "bridgeName": bridgeName,
      "bridgeIp": bridgeIp,
      "bridgeSubnet": bridgeSubnet,
      "bridgeUp": bridgeUp,
      "apActive": apUp,
      "upstreamInterface": upstreamIf,
      "upstreamGateway": upstreamGw,
      "natPrimaryDevice": natPrimary,
      "hostTunActive": !splitUtuns.isEmpty,
      "accessibilityTrusted": axTrusted,
      "canStartWifiHotspot": blocker.isEmpty,
      "blockerReason": blocker,
      "advisoryNote": advisory,
    ]
  }

  // MARK: - Host VPN & SOCKS5 RFC 1928 Health Verification (100% Read-Only)

  func verifyHostVpnHealth(mixedPort: Int) -> [String: Any] {
    let (socksOk, rttMs, socksDetail) = probeSocks5Greeting(port: mixedPort)
    let (upstreamIf, upstreamGw, splitUtuns) = inspectRoutes()
    let scopedDns = inspectScopedDns()

    let tunRoutesIntact = !splitUtuns.isEmpty
    let dnsHealthy = !scopedDns.contains("198.18.") && !scopedDns.contains("198.19.")
    let upstreamHealthy = !upstreamIf.isEmpty && !upstreamGw.isEmpty

    let checks: [[String: Any]] = [
      [
        "name": "Mihomo SOCKS5 协议握手 (127.0.0.1:\(mixedPort))",
        "passed": socksOk,
        "detail": socksDetail,
      ],
      [
        "name": "宿主机 TUN 拆分路由 (1/8 & 128.0/1)",
        "passed": tunRoutesIntact,
        "detail": tunRoutesIntact
          ? "活跃承载接口: \(splitUtuns.joined(separator: ", "))"
          : "未检测到 TUN 全局拆分路由 (可能处于系统代理模式)",
      ],
      [
        "name": "物理默认网关出口",
        "passed": upstreamHealthy,
        "detail": upstreamHealthy
          ? "default -> \(upstreamGw) (\(upstreamIf))"
          : "默认物理网关缺失",
      ],
      [
        "name": "宿主机 Scoped DNS 防死锁校验",
        "passed": dnsHealthy,
        "detail": dnsHealthy
          ? "\(scopedDns) (无虚拟 IP 绑定死锁)"
          : "警告: 物理网卡绑定了虚拟 IP (\(scopedDns))",
      ],
    ]

    let overallHealthy = socksOk && upstreamHealthy && dnsHealthy
    let rttRounded = (rttMs * 100).rounded() / 100
    let summary = overallHealthy
      ? "宿主机 VPN 健康 (SOCKS5 握手 \(rttRounded) ms • 出口 \(upstreamIf))"
      : "宿主机代理自检发现异常项，请查看明细"

    return [
      "healthy": overallHealthy,
      "rttMs": rttRounded,
      "summary": summary,
      "checks": checks,
    ]
  }

  // MARK: - System Settings Deep Link

  func openInternetSharingSettings() -> Bool {
    guard let url = URL(string: "x-apple.systempreferences:com.apple.Sharing-Settings.extension?Internet") else {
      return false
    }
    return NSWorkspace.shared.open(url)
  }

  // MARK: - Low-Level Read-Only Helpers

  private func probeSocks5Greeting(port: Int) -> (Bool, Double, String) {
    guard port > 0 && port <= 65535 else {
      return (false, 0, "无效的本地代理端口: \(port)")
    }
    let startNs = DispatchTime.now().uptimeNanoseconds
    let sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
    guard sock >= 0 else {
      return (false, 0, "创建探测 Socket 失败")
    }
    defer { close(sock) }

    var tv = timeval(tv_sec: 1, tv_usec: 0)
    _ = setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    _ = setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(UInt16(port).bigEndian)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let conn = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard conn == 0 else {
      return (false, 0, "127.0.0.1:\(port) 连接被拒绝 (errno=\(errno))")
    }

    let greeting: [UInt8] = [0x05, 0x01, 0x00]
    let sent = greeting.withUnsafeBytes { send(sock, $0.baseAddress, $0.count, 0) }
    guard sent == 3 else {
      return (false, 0, "SOCKS5 握手发送失败")
    }

    var reply = [UInt8](repeating: 0, count: 2)
    let recvd = reply.withUnsafeMutableBytes { recv(sock, $0.baseAddress, 2, 0) }
    let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000.0

    guard recvd == 2, reply[0] == 0x05, reply[1] == 0x00 else {
      return (false, elapsedMs, "端口可连但非标准无认证 SOCKS5 响应")
    }
    let rounded = (elapsedMs * 100).rounded() / 100
    return (true, elapsedMs, "RFC 1928 SOCKS5 握手成功 (\(rounded) ms)")
  }

  private func inspectHotspotInterfaces() -> (String, String, String, Bool, Bool) {
    var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
      return ("bridge100", "", "192.168.2.0/24", false, false)
    }
    defer { freeifaddrs(first) }

    var bridgeName = "bridge100"
    var bridgeIp = ""
    var bridgeSubnet = "192.168.2.0/24"
    var bridgeUp = false
    var apUp = false

    var cur: UnsafeMutablePointer<ifaddrs>? = first
    while let ifa = cur?.pointee {
      let name = String(cString: ifa.ifa_name)
      let isUp = (Int32(ifa.ifa_flags) & IFF_UP) != 0 && (Int32(ifa.ifa_flags) & IFF_RUNNING) != 0

      if name.hasPrefix("ap"), isUp {
        apUp = true
      }
      if name.hasPrefix("bridge"), name != "bridge0",
         let addr = ifa.ifa_addr, Int32(addr.pointee.sa_family) == AF_INET {
        var sinAddr = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        if inet_ntop(AF_INET, &sinAddr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
          bridgeName = name
          bridgeIp = String(cString: buf)
          let parts = bridgeIp.split(separator: ".")
          if parts.count == 4 {
            bridgeSubnet = "\(parts[0]).\(parts[1]).\(parts[2]).0/24"
          }
          bridgeUp = isUp && !bridgeIp.isEmpty
        }
      }
      cur = ifa.ifa_next
    }
    return (bridgeName, bridgeIp, bridgeSubnet, bridgeUp, apUp)
  }

  private func inspectRoutes() -> (String, String, [String]) {
    let output = runReadOnly("/usr/sbin/netstat", args: ["-rn", "-f", "inet"])
    var defIf = ""
    var defGw = ""
    var splitUtuns: Set<String> = []
    for line in output.split(separator: "\n") {
      let cols = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
      guard cols.count >= 4 else { continue }
      let dst = cols[0]
      let gw = cols[1]
      let netif = cols[3]
      if dst == "default" && !netif.hasPrefix("utun") && !netif.hasPrefix("bridge") && !netif.hasPrefix("lo") {
        if defIf.isEmpty {
          defIf = netif
          defGw = gw
        }
      }
      if netif.hasPrefix("utun") && (dst == "128.0/1" || dst == "1") {
        splitUtuns.insert(netif)
      }
    }
    return (defIf, defGw, Array(splitUtuns).sorted())
  }

  private func inspectScopedDns() -> String {
    let output = runReadOnly("/usr/sbin/scutil", args: ["--dns"])
    var inScoped = false
    var ns = ""
    var ifIdx = ""
    for raw in output.components(separatedBy: .newlines) {
      let line = raw.trimmingCharacters(in: .whitespaces)
      if line.contains("for scoped queries") {
        inScoped = true
        continue
      }
      guard inScoped else { continue }
      if ns.isEmpty, line.hasPrefix("nameserver[0]") {
        ns = line.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? ""
      } else if ifIdx.isEmpty, line.hasPrefix("if_index") {
        ifIdx = line.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? ""
      }
      if !ns.isEmpty && !ifIdx.isEmpty { break }
    }
    return ns.isEmpty ? "系统默认解析" : "Scoped \(ifIdx) -> \(ns)"
  }

  private func readNatPlistState() -> (Bool, String) {
    let path = "/Library/Preferences/SystemConfiguration/com.apple.nat.plist"
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
          let nat = root["NAT"] as? [String: Any] else {
      return (false, "")
    }
    let enabled = ((nat["Enabled"] as? NSNumber)?.intValue ?? 0) != 0
    let dev = (nat["PrimaryInterface"] as? [String: Any])?["Device"] as? String ?? ""
    return (enabled, dev)
  }

  private func runReadOnly(_ path: String, args: [String]) -> String {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: path)
    proc.arguments = args
    let pipe = Pipe()
    proc.standardOutput = pipe
    proc.standardError = Pipe()
    do {
      try proc.run()
      let data = pipe.fileHandleForReading.readDataToEndOfFile()
      proc.waitUntilExit()
      return String(data: data, encoding: .utf8) ?? ""
    } catch {
      return ""
    }
  }
}
