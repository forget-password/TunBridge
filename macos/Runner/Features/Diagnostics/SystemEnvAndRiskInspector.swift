import Darwin
import Foundation

private final class DhcpLivenessState {
  static let shared = DhcpLivenessState()

  let lock = NSLock()
  var cachedL2At: TimeInterval = 0
  var cachedL2Bridge: String = ""
  var resolvedArpMacByIp: [String: String] = [:]
  var incompleteArpIps: Set<String> = []
  var activeFdbMacs: Set<String> = []

  // Maps IP -> leaseHex observed when active probe confirmed the device offline.
  // Automatically cleared if bootpd issues a newer leaseHex or active probe succeeds.
  var confirmedOfflineLeaseByIp: [String: String] = [:]
  var confirmedOnlineUntilByIp: [String: TimeInterval] = [:]
}

enum SystemEnvAndRiskInspector {
  private struct RawDhcpCandidate {
    let hostname: String
    let ip: String
    let mac: String
    let leaseToken: String

    func toChannelMap() -> [String: Any] {
      return [
        "hostname": hostname,
        "ipAddress": ip,
        "macAddress": mac,
        "activeSessions": 0,
        "rateLabel": "在线",
      ]
    }
  }

  static func readDhcpLeases(activeBridgeIf: String?) -> [[String: Any]] {
    guard let bridgeIf = activeBridgeIf, !bridgeIf.isEmpty else {
      return []
    }
    let candidates = parseRawDhcpCandidates()
    guard !candidates.isEmpty else { return [] }

    let l2 = inspectBridgeL2State(bridgeIf: bridgeIf, forceRefresh: false)
    let now = Date().timeIntervalSince1970
    let state = DhcpLivenessState.shared

    state.lock.lock()
    var offlineMap = state.confirmedOfflineLeaseByIp
    let onlineUntilMap = state.confirmedOnlineUntilByIp
    var offlineMutated = false

    var onlineLeases: [[String: Any]] = []
    for c in candidates {
      // Clear stale offline mark if bootpd recorded a fresh DHCP lease token
      if let oldToken = offlineMap[c.ip], oldToken != c.leaseToken {
        offlineMap.removeValue(forKey: c.ip)
        offlineMutated = true
      }

      if let onlineUntil = onlineUntilMap[c.ip], now < onlineUntil {
        onlineLeases.append(c.toChannelMap())
        continue
      }

      if offlineMap[c.ip] != nil {
        continue
      }

      if l2.incompleteIps.contains(c.ip) {
        continue
      }

      let hasArpMatch: Bool = {
        guard let arpMac = l2.arpMacByIp[c.ip] else { return false }
        return c.mac.isEmpty || arpMac == c.mac
      }()
      let hasFdbActive = !c.mac.isEmpty && l2.fdbActiveMacs.contains(c.mac)

      if hasArpMatch || hasFdbActive {
        onlineLeases.append(c.toChannelMap())
      }
    }

    if offlineMutated {
      state.confirmedOfflineLeaseByIp = offlineMap
    }
    state.lock.unlock()

    return onlineLeases
  }

  /// Actively probes all DHCP lease candidates on `bridgeIf` in parallel (<= ~380ms total)
  /// using ICMP Echo + fast TCP SYN/RST reachability so disconnected devices with stale
  /// 20-minute ARP cache or 24-hour `/var/db/dhcpd_leases` entries are pruned immediately.
  static func probeAndRefreshDhcpLeases(activeBridgeIf: String?) -> [[String: Any]] {
    guard let bridgeIf = activeBridgeIf, !bridgeIf.isEmpty else {
      let state = DhcpLivenessState.shared
      state.lock.lock()
      state.confirmedOfflineLeaseByIp.removeAll()
      state.confirmedOnlineUntilByIp.removeAll()
      state.cachedL2At = 0
      state.lock.unlock()
      return []
    }

    let candidates = parseRawDhcpCandidates()
    guard !candidates.isEmpty else { return [] }

    let group = DispatchGroup()
    let resultLock = NSLock()
    var reachableIps: Set<String> = []

    for c in candidates {
      group.enter()
      DispatchQueue.global(qos: .userInitiated).async {
        defer { group.leave() }
        if probeClientReachable(ip: c.ip) {
          resultLock.lock()
          reachableIps.insert(c.ip)
          resultLock.unlock()
        }
      }
    }
    _ = group.wait(timeout: .now() + 1.2)

    // Re-read kernel ARP/FDB right after our parallel packets forced L2 ARP resolution!
    // Even a firewalled device that drops ICMP and silently drops TCP ports MUST answer L2 ARP
    // if its IP had no prior ARP entry; if it already had a stale ARP entry and answered neither
    // ICMP nor TCP RST/SYN-ACK, `reachableIps` accurately marks it offline.
    let state = DhcpLivenessState.shared
    state.lock.lock()
    let priorArp = state.resolvedArpMacByIp
    state.lock.unlock()

    let freshL2 = inspectBridgeL2State(bridgeIf: bridgeIf, forceRefresh: true)
    let now = Date().timeIntervalSince1970

    var onlineLeases: [[String: Any]] = []
    state.lock.lock()
    for c in candidates {
      let freshlyResolvedArp = priorArp[c.ip] == nil &&
        freshL2.arpMacByIp[c.ip] != nil &&
        !freshL2.incompleteIps.contains(c.ip)

      if reachableIps.contains(c.ip) || freshlyResolvedArp {
        state.confirmedOfflineLeaseByIp.removeValue(forKey: c.ip)
        state.confirmedOnlineUntilByIp[c.ip] = now + 15.0
        onlineLeases.append(c.toChannelMap())
      } else {
        state.confirmedOnlineUntilByIp.removeValue(forKey: c.ip)
        state.confirmedOfflineLeaseByIp[c.ip] = c.leaseToken
      }
    }
    state.lock.unlock()

    return onlineLeases
  }

  private static func parseRawDhcpCandidates() -> [RawDhcpCandidate] {
    let path = "/var/db/dhcpd_leases"
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
      return []
    }

    var byIp: [String: RawDhcpCandidate] = [:]
    var orderedIps: [String] = []

    for block in text.components(separatedBy: "{") {
      guard block.contains("ip_address=") else { continue }
      var name = "Client"
      var ip = ""
      var mac = ""
      var lease = ""

      for line in block.components(separatedBy: .newlines) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("name=") {
          let v = String(trimmed.dropFirst("name=".count)).trimmingCharacters(in: .whitespaces)
          if !v.isEmpty { name = v }
        } else if trimmed.hasPrefix("ip_address=") {
          ip = String(trimmed.dropFirst("ip_address=".count)).trimmingCharacters(in: .whitespaces)
        } else if trimmed.hasPrefix("hw_address=") {
          let rawMac = String(trimmed.dropFirst("hw_address=".count))
          mac = normalizeMacAddress(rawMac)
        } else if trimmed.hasPrefix("lease=") {
          lease = String(trimmed.dropFirst("lease=".count)).trimmingCharacters(in: .whitespaces)
        }
      }

      guard !ip.isEmpty, PosixSystemProbe.isIpv4Literal(ip) else { continue }
      if byIp[ip] == nil {
        orderedIps.append(ip)
      }
      byIp[ip] = RawDhcpCandidate(
        hostname: name,
        ip: ip,
        mac: mac,
        leaseToken: lease
      )
    }

    return orderedIps.compactMap { byIp[$0] }
  }

  private static func inspectBridgeL2State(
    bridgeIf: String,
    forceRefresh: Bool
  ) -> (arpMacByIp: [String: String], incompleteIps: Set<String>, fdbActiveMacs: Set<String>) {
    let now = Date().timeIntervalSince1970
    let state = DhcpLivenessState.shared

    state.lock.lock()
    if !forceRefresh && state.cachedL2Bridge == bridgeIf && (now - state.cachedL2At) < 2.2 {
      let arp = state.resolvedArpMacByIp
      let inc = state.incompleteArpIps
      let fdb = state.activeFdbMacs
      state.lock.unlock()
      return (arp, inc, fdb)
    }
    state.lock.unlock()

    var arpMap: [String: String] = [:]
    var incomplete: Set<String> = []
    let arpOut = PosixSystemProbe.runReadOnlyCommand("/usr/sbin/arp", arguments: ["-an", "-i", bridgeIf])
    for rawLine in arpOut.split(separator: "\n") {
      let line = String(rawLine)
      guard let openIdx = line.firstIndex(of: "("),
            let closeIdx = line.firstIndex(of: ")"),
            openIdx < closeIdx else {
        continue
      }
      let ip = String(line[line.index(after: openIdx)..<closeIdx])
      guard PosixSystemProbe.isIpv4Literal(ip) else { continue }
      if line.contains("(incomplete)") {
        incomplete.insert(ip)
        continue
      }
      if let atRange = line.range(of: " at ") {
        let afterAt = line[atRange.upperBound...]
        if let rawMac = afterAt.split(separator: " ").first {
          let norm = normalizeMacAddress(String(rawMac))
          if !norm.isEmpty {
            arpMap[ip] = norm
          }
        }
      }
    }

    var fdbMacs: Set<String> = []
    let ifcOut = PosixSystemProbe.runReadOnlyCommand("/sbin/ifconfig", arguments: [bridgeIf])
    var inAddrCache = false
    for rawLine in ifcOut.components(separatedBy: .newlines) {
      let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("Address cache:") {
        inAddrCache = true
        continue
      }
      if inAddrCache {
        if trimmed.hasPrefix("nd6 ") || trimmed.hasPrefix("media:") || trimmed.hasPrefix("status:") {
          break
        }
        let cols = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        // Format: "8c:aa:ce:94:6d:9e Vlan1 ap1 1175 flags=0<>"
        if cols.count >= 4, let remainingSec = Int(cols[3]), remainingSec > 0 {
          let norm = normalizeMacAddress(cols[0])
          if !norm.isEmpty {
            fdbMacs.insert(norm)
          }
        }
      }
    }

    state.lock.lock()
    state.cachedL2At = Date().timeIntervalSince1970
    state.cachedL2Bridge = bridgeIf
    state.resolvedArpMacByIp = arpMap
    state.incompleteArpIps = incomplete
    state.activeFdbMacs = fdbMacs
    state.lock.unlock()

    return (arpMap, incomplete, fdbMacs)
  }

  private static func probeClientReachable(ip: String) -> Bool {
    // 1. Fast non-blocking TCP SYN/RST probe (220ms): an online host replies SYN-ACK or RST
    //    within ~3-10ms even when ICMP Echo is blocked by a desktop firewall!
    if probeTcpAliveOrReset(ip: ip, port: 62078, timeoutMs: 220) ||
       probeTcpAliveOrReset(ip: ip, port: 445, timeoutMs: 120) {
      return true
    }

    // 2. Single ICMP Echo Request (300ms timeout)
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/sbin/ping")
    proc.arguments = ["-n", "-q", "-c", "1", "-W", "300", ip]
    proc.standardOutput = Pipe()
    proc.standardError = Pipe()
    do {
      try proc.run()
      proc.waitUntilExit()
      return proc.terminationStatus == 0
    } catch {
      return false
    }
  }

  /// Returns true if `connect()` either succeeds (SYN-ACK) OR receives an active TCP RST (`ECONNREFUSED`),
  /// proving the device is physically present on the Wi-Fi link!
  private static func probeTcpAliveOrReset(ip: String, port: UInt16, timeoutMs: Int32) -> Bool {
    let sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
    guard sock >= 0 else { return false }
    defer { close(sock) }

    let flags = fcntl(sock, F_GETFL, 0)
    _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(port.bigEndian)
    guard inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return false }

    let rc = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    if rc == 0 { return true }
    if errno == ECONNREFUSED { return true }
    guard errno == EINPROGRESS else { return false }

    var pfd = pollfd(fd: sock, events: Int16(POLLOUT | POLLERR), revents: 0)
    let pollRc = poll(&pfd, 1, timeoutMs)
    guard pollRc > 0 else { return false }

    var soError: Int32 = 0
    var len = socklen_t(MemoryLayout<Int32>.size)
    guard getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 else {
      return false
    }
    return soError == 0 || soError == ECONNREFUSED
  }

  static func normalizeMacAddress(_ raw: String) -> String {
    var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if let commaIdx = cleaned.lastIndex(of: ",") {
      cleaned = String(cleaned[cleaned.index(after: commaIdx)...])
    }
    let parts = cleaned.split(separator: ":")
    guard parts.count == 6 else { return cleaned }
    return parts.map { seg in
      seg.count == 1 ? "0\(seg)" : String(seg)
    }.joined(separator: ":")
  }

  static func buildRiskFindings(
    routes: RouteTableSnapshot,
    upstreamGlobalIpv6: String,
    natPlist: NatPlistSnapshot,
    mihomoInstances: [[String: Any]],
    scopedDns: String
  ) -> [[String: Any]] {
    var findings: [[String: Any]] = []

    if routes.defaultInterface == "en0" {
      findings.append([
        "code": "WIFI-UPSTREAM",
        "title": "当前物理上游为 Wi-Fi (en0)，macOS 不支持单无线网卡同时连接 Wi-Fi 与发射热点",
        "currentState": "default route -> \(routes.defaultGateway) (en0)",
        "protectionRule": "开启 Wi-Fi 热点共享前，请接入有线网卡 (如 en7) 作为上游互联网来源",
        "isWarning": true,
      ])
    } else if !natPlist.primaryDevice.isEmpty && !routes.defaultInterface.isEmpty && natPlist.primaryDevice != routes.defaultInterface {
      findings.append([
        "code": "IF-MISMATCH",
        "title": "系统共享主接口 (\(natPlist.primaryDevice)) 与当前活跃上游 (\(routes.defaultInterface)) 不一致",
        "currentState": "com.apple.nat.plist PrimaryInterface = \(natPlist.primaryDevice)",
        "protectionRule": "启动共享前需在系统设置中将来源切换为 \(routes.defaultInterface)，防止 SIOCSETROUTERMODE 误清本机地址",
        "isWarning": true,
      ])
    }

    if !upstreamGlobalIpv6.isEmpty {
      findings.append([
        "code": "IPV6-WAN",
        "title": "物理上游 (\(routes.defaultInterface)) 存在全局公网 IPv6 地址",
        "currentState": "\(routes.defaultInterface) inet6 \(upstreamGlobalIpv6)",
        "protectionRule": "代理核心未开启 IPv6 时，PF 独立锚点强制阻断热点非链路本地 IPv6，防止双栈客户端直连泄漏",
        "isWarning": true,
      ])
    }

    if natPlist.natType.lowercased() == "nat64" {
      let primaryLabel = natPlist.primaryDevice.isEmpty ? routes.defaultInterface : natPlist.primaryDevice
      findings.append([
        "code": "NAT64",
        "title": "系统共享配置包含 NatType = Nat64",
        "currentState": "com.apple.nat.plist (PrimaryInterface: \(primaryLabel))",
        "protectionRule": "独立 PF 锚点默认阻断非链路本地 IPv6 转发，消除 NAT64 绕过代理直出物理网卡隐患",
        "isWarning": true,
      ])
    }

    findings.append([
      "code": "DNS-SCOPE",
      "title": "系统共享 DNS 代理 (libmrc) 默认绑定物理上游直出",
      "currentState": scopedDns,
      "protectionRule": "在热点网桥入口将 53 端口重定向至专属隧道 mapdns，转为 SOCKS5 域名请求",
      "isWarning": true,
    ])

    let strictClients = mihomoInstances.compactMap { item -> String? in
      let strict = (item["strictRoute"] as? Bool) ?? false
      return strict ? (item["clientName"] as? String) : nil
    }
    if !strictClients.isEmpty {
      findings.append([
        "code": "STRICT-ROUTE",
        "title": "\(strictClients.joined(separator: " / ")) 启用了 strict-route 严格路由",
        "currentState": "tun.strict-route = true",
        "protectionRule": "专属用户态隧道直接对接 127.0.0.1:mixed-port，与宿主机 TUN 路由完全隔离",
        "isWarning": false,
      ])
    }

    return findings
  }
}
