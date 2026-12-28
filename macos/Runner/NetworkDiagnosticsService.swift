import Darwin
import Foundation

final class NetworkDiagnosticsService {
  private struct ByteCounterSample {
    let timestamp: TimeInterval
    let rxBytes: UInt64
    let txBytes: UInt64
  }

  private struct RouteTableSnapshot {
    let defaultInterface: String
    let defaultGateway: String
    let splitRouteUtuns: Set<String>
  }

  private struct ParsedMihomoYaml {
    var mixedPort: Int = 0
    var socksPort: Int = 0
    var tunEnabled: Bool = false
    var tunDevice: String = ""
    var tunStack: String = ""
    var strictRoute: Bool = false
    var ipv6Enabled: Bool = false
  }

  private let lock = NSLock()
  private var lastCounters: [String: ByteCounterSample] = [:]

  func collectSnapshot() -> [String: Any] {
    let now = Date().timeIntervalSince1970
    let hostHardware = readHardwareSummary()
    let hostOs = ProcessInfo.processInfo.operatingSystemVersionString
    let ipForwardingV4 = readSysctlInt("net.inet.ip.forwarding")
    let ipForwardingV6 = readSysctlInt("net.inet6.ip6.forwarding")

    let routes = parseIpv4Routes()
    let natPlist = readNatPlist()
    let mihomoList = discoverMihomoInstances(splitRouteUtuns: routes.splitRouteUtuns)
    let knownMihomoUtuns = Set(
      mihomoList.compactMap { item -> String? in
        guard let dev = item["tunDevice"] as? String, !dev.isEmpty, dev != "未配置" else {
          return nil
        }
        return dev
      }
    ).union(routes.splitRouteUtuns)

    let rawIfaces = collectRawInterfaces()
    let classifiedInterfaces = classifyInterfaces(
      raw: rawIfaces,
      routes: routes,
      mihomoUtuns: knownMihomoUtuns,
      natPlist: natPlist
    )

    let activeHotspotBridge = classifiedInterfaces.first {
      ($0["role"] as? String) == "hotspotBridge" && (($0["isActive"] as? Bool) == true)
    }?["name"] as? String

    let rateTargetIf = activeHotspotBridge ?? routes.defaultInterface
    let (rxKbps, txKbps) = computeThroughputKbps(
      interfaceName: rateTargetIf,
      raw: rawIfaces,
      timestamp: now
    )

    let upstreamRaw = rawIfaces[routes.defaultInterface]
    let upstreamIp = upstreamRaw?.ipv4List.first ?? "未连接"
    let upstreamGlobalIpv6 = upstreamRaw?.ipv6List.first {
      !$0.lowercased().hasPrefix("fe80:") && !$0.hasPrefix("::1")
    } ?? ""

    let scopedDns = readScopedDnsSummary()
    let dhcpLeases = readDhcpLeases()
    let risks = buildRiskFindings(
      routes: routes,
      upstreamGlobalIpv6: upstreamGlobalIpv6,
      natPlist: natPlist,
      mihomoInstances: mihomoList,
      scopedDns: scopedDns
    )

    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss"
    let timeStr = formatter.string(from: Date())

    return [
      "capturedAt": timeStr,
      "hostHardware": hostHardware,
      "hostOsVersion": hostOs,
      "ipForwardingV4": ipForwardingV4,
      "ipForwardingV6": ipForwardingV6,
      "upstreamInterface": routes.defaultInterface,
      "upstreamIp": upstreamIp,
      "upstreamGateway": routes.defaultGateway,
      "rateSourceInterface": rateTargetIf,
      "rxKbps": rxKbps,
      "txKbps": txKbps,
      "hotspotSsid": natPlist["ssid"] as? String ?? "Mac Wi-Fi Hotspot",
      "natPrimaryDevice": natPlist["primaryDevice"] as? String ?? "",
      "natType": natPlist["natType"] as? String ?? "Default",
      "natEnabled": natPlist["enabled"] as? Bool ?? false,
      "scopedDnsSummary": scopedDns,
      "interfaces": classifiedInterfaces,
      "mihomoInstances": mihomoList,
      "dhcpLeases": dhcpLeases,
      "riskFindings": risks,
    ]
  }

  // MARK: - POSIX getifaddrs & Throughput

  private struct RawInterfaceRecord {
    let name: String
    var flags: UInt32 = 0
    var mtu: Int = 0
    var rxBytes: UInt64 = 0
    var txBytes: UInt64 = 0
    var ipv4List: [String] = []
    var peerIpv4: String = ""
    var ipv6List: [String] = []
  }

  private func collectRawInterfaces() -> [String: RawInterfaceRecord] {
    var result: [String: RawInterfaceRecord] = [:]
    var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
      return result
    }
    defer { freeifaddrs(firstAddr) }

    var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
    while let ifa = cursor?.pointee {
      let name = String(cString: ifa.ifa_name)
      var record = result[name] ?? RawInterfaceRecord(name: name)
      record.flags = ifa.ifa_flags

      if let addr = ifa.ifa_addr {
        let family = Int32(addr.pointee.sa_family)
        if family == AF_LINK, let dataPtr = ifa.ifa_data {
          let ifData = dataPtr.assumingMemoryBound(to: if_data.self).pointee
          record.mtu = Int(ifData.ifi_mtu)
          record.rxBytes = UInt64(ifData.ifi_ibytes)
          record.txBytes = UInt64(ifData.ifi_obytes)
        } else if family == AF_INET {
          let ip = formatSockaddrIn(addr)
          let prefix = ipv4PrefixLength(ifa.ifa_netmask)
          if !ip.isEmpty {
            let formatted = prefix > 0 ? "\(ip)/\(prefix)" : ip
            if !record.ipv4List.contains(formatted) {
              record.ipv4List.append(formatted)
            }
          }
          if (Int32(ifa.ifa_flags) & IFF_POINTOPOINT) != 0, let dst = ifa.ifa_dstaddr {
            let peer = formatSockaddrIn(dst)
            if !peer.isEmpty {
              record.peerIpv4 = peer
            }
          }
        } else if family == AF_INET6 {
          let ip6 = formatSockaddrIn6(addr)
          if !ip6.isEmpty && !record.ipv6List.contains(ip6) {
            record.ipv6List.append(ip6)
          }
        }
      }

      result[name] = record
      cursor = ifa.ifa_next
    }
    return result
  }

  private func computeThroughputKbps(
    interfaceName: String,
    raw: [String: RawInterfaceRecord],
    timestamp: TimeInterval
  ) -> (Double, Double) {
    guard !interfaceName.isEmpty, let rec = raw[interfaceName] else {
      return (0.0, 0.0)
    }
    lock.lock()
    defer { lock.unlock() }

    let current = ByteCounterSample(
      timestamp: timestamp,
      rxBytes: rec.rxBytes,
      txBytes: rec.txBytes
    )
    defer { lastCounters[interfaceName] = current }

    guard let prev = lastCounters[interfaceName] else {
      return (0.0, 0.0)
    }
    let dt = timestamp - prev.timestamp
    guard dt >= 0.15, current.rxBytes >= prev.rxBytes, current.txBytes >= prev.txBytes else {
      return (0.0, 0.0)
    }

    let rxKbps = Double(current.rxBytes - prev.rxBytes) / 1024.0 / dt
    let txKbps = Double(current.txBytes - prev.txBytes) / 1024.0 / dt
    return (rxKbps, txKbps)
  }

  private func classifyInterfaces(
    raw: [String: RawInterfaceRecord],
    routes: RouteTableSnapshot,
    mihomoUtuns: Set<String>,
    natPlist: [String: Any]
  ) -> [[String: Any]] {
    var items: [[String: Any]] = []
    var systemUtunNames: [String] = []
    var systemUtunActiveCount = 0
    var systemUtunMinMtu = 1500

    let sortedNames = raw.keys.sorted()

    for name in sortedNames {
      guard let rec = raw[name] else { continue }
      let isUp = (Int32(rec.flags) & IFF_UP) != 0 && (Int32(rec.flags) & IFF_RUNNING) != 0
      let ipv4Text = rec.ipv4List.isEmpty
        ? "—"
        : (rec.peerIpv4.isEmpty ? rec.ipv4List.joined(separator: ", ") : "\(rec.ipv4List[0]) -> \(rec.peerIpv4)")
      let ipv6Text = rec.ipv6List.first ?? "—"

      if name == routes.defaultInterface {
        items.append([
          "name": name,
          "displayRole": "物理上游网卡",
          "role": "upstreamPhysical",
          "ipv4": ipv4Text,
          "ipv6": ipv6Text,
          "mtu": rec.mtu,
          "isActive": isUp && !rec.ipv4List.isEmpty,
          "summary": "默认网关 \(routes.defaultGateway) • 物理互联网出口",
          "sortPriority": 1,
        ])
      } else if name == "en0" || name.hasPrefix("ap") {
        let roleLabel = name.hasPrefix("ap") ? "Apple Silicon SoftAP" : "Wi-Fi 无线网卡"
        items.append([
          "name": name,
          "displayRole": roleLabel,
          "role": "wifiRadio",
          "ipv4": ipv4Text,
          "ipv6": ipv6Text,
          "mtu": rec.mtu,
          "isActive": isUp,
          "summary": name.hasPrefix("ap")
            ? "DriverKit 独立虚拟接入点接口"
            : "无线主接口 (开启共享后桥接至热点网桥)",
          "sortPriority": 2,
        ])
      } else if name.hasPrefix("bridge") {
        let hasHotspotIp = rec.ipv4List.contains {
          $0.hasPrefix("192.168.2.") || $0.hasPrefix("192.168.64.") || $0.hasPrefix("192.168.128.")
        }
        if hasHotspotIp || name != "bridge0" {
          items.append([
            "name": name,
            "displayRole": "热点局域网桥",
            "role": "hotspotBridge",
            "ipv4": ipv4Text,
            "ipv6": ipv6Text,
            "mtu": rec.mtu,
            "isActive": isUp && !rec.ipv4List.isEmpty,
            "summary": "Internet Sharing 下行网桥 (DHCP 网关)",
            "sortPriority": 3,
          ])
        }
      } else if name.hasPrefix("utun") {
        let isDedicatedH = rec.ipv4List.contains { $0.hasPrefix("10.255.255.") }
        let isMihomo = mihomoUtuns.contains(name) || rec.ipv4List.contains { $0.hasPrefix("198.18.") }

        if isDedicatedH {
          items.append([
            "name": name,
            "displayRole": "热点专属代理隧道",
            "role": "dedicatedUtunH",
            "ipv4": ipv4Text,
            "ipv6": ipv6Text,
            "mtu": rec.mtu,
            "isActive": isUp,
            "summary": "TunBridge 独享用户态 SOCKS5 隧道",
            "sortPriority": 4,
          ])
        } else if isMihomo {
          let carriesRoutes = routes.splitRouteUtuns.contains(name)
          items.append([
            "name": name,
            "displayRole": "宿主机 VPN 隧道",
            "role": "mihomoUtun",
            "ipv4": ipv4Text,
            "ipv6": ipv6Text,
            "mtu": rec.mtu,
            "isActive": isUp,
            "summary": carriesRoutes
              ? "承载宿主机 1/8..128.0/1 拆分路由 • 仅服务 Mac 本机"
              : "代理客户端虚拟网卡",
            "sortPriority": 5,
          ])
        } else {
          systemUtunNames.append(name)
          if isUp { systemUtunActiveCount += 1 }
          if rec.mtu > 0 && rec.mtu < systemUtunMinMtu {
            systemUtunMinMtu = rec.mtu
          }
        }
      }
    }

    let hasActiveHotspotBridge = items.contains { ($0["role"] as? String) == "hotspotBridge" }
    if !hasActiveHotspotBridge {
      let sharingEnabled = natPlist["enabled"] as? Bool ?? false
      items.append([
        "name": "bridge100",
        "displayRole": "热点局域网桥",
        "role": "hotspotBridge",
        "ipv4": sharingEnabled ? "等待地址分配" : "未激活",
        "ipv6": "—",
        "mtu": 1500,
        "isActive": false,
        "summary": "开启 macOS 互联网共享后由系统动态创建",
        "sortPriority": 3,
      ])
    }

    if !systemUtunNames.isEmpty {
      let rangeLabel = systemUtunNames.count > 2
        ? "\(systemUtunNames.first!) – \(systemUtunNames.last!) (\(systemUtunNames.count) 个)"
        : systemUtunNames.joined(separator: ", ")
      items.append([
        "name": rangeLabel,
        "displayRole": "系统内置服务隧道",
        "role": "systemUtun",
        "ipv4": "—",
        "ipv6": "fe80:: (Link-Local)",
        "mtu": systemUtunMinMtu,
        "isActive": systemUtunActiveCount > 0,
        "summary": "macOS Continuity / IDS 占用，已通过路由指纹自动排除",
        "sortPriority": 6,
      ])
    }

    items.sort {
      let p1 = $0["sortPriority"] as? Int ?? 99
      let p2 = $1["sortPriority"] as? Int ?? 99
      if p1 != p2 { return p1 < p2 }
      return ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "")
    }
    return items
  }

  // MARK: - Routing Table Fingerprinting (Read-Only)

  private func parseIpv4Routes() -> RouteTableSnapshot {
    let output = runReadOnlyCommand("/usr/sbin/netstat", arguments: ["-rn", "-f", "inet"])
    var defaultIf = ""
    var defaultGw = ""
    var hasLowSplit: Set<String> = []
    var hasHighSplit: Set<String> = []

    for rawLine in output.split(separator: "\n") {
      let cols = rawLine.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
      guard cols.count >= 4 else { continue }
      let dst = cols[0]
      let gw = cols[1]
      let netif = cols[3]

      if dst == "default" && !netif.hasPrefix("utun") && !netif.hasPrefix("bridge") && !netif.hasPrefix("lo") {
        if defaultIf.isEmpty {
          defaultIf = netif
          defaultGw = gw
        }
      }
      if netif.hasPrefix("utun") {
        if dst == "1" || dst == "1/8" || dst == "0/1" || dst == "0.0.0.0/1" {
          hasLowSplit.insert(netif)
        }
        if dst == "128.0/1" || dst == "128/1" || dst == "128.0.0.0/1" {
          hasHighSplit.insert(netif)
        }
      }
    }

    let splitUtuns = hasLowSplit.intersection(hasHighSplit)
    return RouteTableSnapshot(
      defaultInterface: defaultIf,
      defaultGateway: defaultGw,
      splitRouteUtuns: splitUtuns.isEmpty ? hasHighSplit : splitUtuns
    )
  }

  // MARK: - Mihomo Process & Config Discovery (Read-Only)

  private func discoverMihomoInstances(splitRouteUtuns: Set<String>) -> [[String: Any]] {
    var discovered: [[String: Any]] = []
    var seenIds: Set<String> = []

    let psOutput = runReadOnlyCommand("/bin/ps", arguments: ["-axo", "pid=,args="])
    for line in psOutput.split(separator: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      let lower = trimmed.lowercased()
      guard lower.contains("mihomo") || lower.contains("neo-proxy") || lower.contains("clash-verge") else {
        continue
      }
      if lower.contains("clash-neo-service") || lower.contains("helper") {
        continue
      }

      let tokens = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
      guard tokens.count >= 2 else { continue }
      let binaryPath = tokens[1]

      var configPath = ""
      var controlSocket = ""
      for i in 1..<tokens.count {
        if tokens[i] == "-f", i + 1 < tokens.count {
          configPath = extractArgPath(tokens: tokens, startIndex: i + 1)
        } else if tokens[i] == "-ext-ctl-unix", i + 1 < tokens.count {
          controlSocket = tokens[i + 1]
        }
      }

      let clientName: String
      let instanceId: String
      if binaryPath.contains("Clash-Neo") {
        clientName = "Clash-Neo"
        instanceId = "clash-neo"
      } else if binaryPath.contains("Clash Party") || configPath.contains("mihomo-party") {
        clientName = "Clash Party"
        instanceId = "clash-party"
      } else {
        clientName = URL(fileURLWithPath: binaryPath).lastPathComponent
        instanceId = clientName.lowercased()
      }

      guard !seenIds.contains(instanceId) else { continue }
      seenIds.insert(instanceId)

      let yamlInfo = parseMihomoConfig(at: configPath)
      let effectivePort = yamlInfo.mixedPort > 0 ? yamlInfo.mixedPort : yamlInfo.socksPort
      let portReachable = effectivePort > 0 ? probeLocalTcpPort(effectivePort) : false
      let tunDev = !yamlInfo.tunDevice.isEmpty
        ? yamlInfo.tunDevice
        : (splitRouteUtuns.first ?? "未启用 TUN")

      discovered.append([
        "id": instanceId,
        "clientName": clientName,
        "controlEndpoint": !controlSocket.isEmpty ? controlSocket : configPath,
        "mixedPort": effectivePort,
        "tunDevice": tunDev,
        "tunStack": yamlInfo.tunStack.isEmpty ? "system" : yamlInfo.tunStack,
        "strictRoute": yamlInfo.strictRoute,
        "isProcessRunning": portReachable,
      ])
    }

    // Check installed Clash Party / Clash-Neo configs even when process is stopped
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let knownCandidates: [(id: String, name: String, configPath: String)] = [
      (
        "clash-party",
        "Clash Party",
        "\(home)/Library/Application Support/mihomo-party/mihomo.yaml"
      ),
      (
        "clash-neo",
        "Clash-Neo",
        "\(home)/Library/Application Support/io.github.clash-neo/clash-verge.yaml"
      ),
    ]

    for candidate in knownCandidates where !seenIds.contains(candidate.id) {
      guard FileManager.default.isReadableFile(atPath: candidate.configPath) else {
        continue
      }
      let yamlInfo = parseMihomoConfig(at: candidate.configPath)
      let effectivePort = yamlInfo.mixedPort > 0 ? yamlInfo.mixedPort : yamlInfo.socksPort
      guard effectivePort > 0 else { continue }
      let portReachable = probeLocalTcpPort(effectivePort)
      seenIds.insert(candidate.id)

      discovered.append([
        "id": candidate.id,
        "clientName": candidate.name,
        "controlEndpoint": candidate.configPath,
        "mixedPort": effectivePort,
        "tunDevice": yamlInfo.tunDevice.isEmpty ? "未配置" : yamlInfo.tunDevice,
        "tunStack": yamlInfo.tunStack.isEmpty ? "gvisor" : yamlInfo.tunStack,
        "strictRoute": yamlInfo.strictRoute,
        "isProcessRunning": portReachable,
      ])
    }

    discovered.sort {
      let r1 = ($0["isProcessRunning"] as? Bool) ?? false
      let r2 = ($1["isProcessRunning"] as? Bool) ?? false
      if r1 != r2 { return r1 && !r2 }
      return ($0["clientName"] as? String ?? "") < ($1["clientName"] as? String ?? "")
    }
    return discovered
  }

  private func extractArgPath(tokens: [String], startIndex: Int) -> String {
    var parts: [String] = []
    for idx in startIndex..<tokens.count {
      let tok = tokens[idx]
      if tok.hasPrefix("-") { break }
      parts.append(tok)
    }
    return parts.joined(separator: " ")
  }

  private func parseMihomoConfig(at path: String) -> ParsedMihomoYaml {
    var parsed = ParsedMihomoYaml()
    guard !path.isEmpty,
          let content = try? String(contentsOfFile: path, encoding: .utf8) else {
      return parsed
    }

    var inTunBlock = false
    for rawLine in content.components(separatedBy: .newlines) {
      let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
      if trimmed.isEmpty || trimmed.hasPrefix("#") { continue }

      let isIndented = rawLine.hasPrefix(" ") || rawLine.hasPrefix("\t")
      if !isIndented {
        inTunBlock = (trimmed == "tun:" || trimmed.hasPrefix("tun:"))
        if let val = extractYamlValue(trimmed, key: "mixed-port"), let port = Int(val) {
          parsed.mixedPort = port
        } else if let val = extractYamlValue(trimmed, key: "socks-port"), let port = Int(val) {
          parsed.socksPort = port
        } else if let val = extractYamlValue(trimmed, key: "ipv6") {
          parsed.ipv6Enabled = (val == "true")
        }
      } else if inTunBlock {
        if let val = extractYamlValue(trimmed, key: "enable") {
          parsed.tunEnabled = (val == "true")
        } else if let val = extractYamlValue(trimmed, key: "device") {
          parsed.tunDevice = val
        } else if let val = extractYamlValue(trimmed, key: "stack") {
          parsed.tunStack = val
        } else if let val = extractYamlValue(trimmed, key: "strict-route") {
          parsed.strictRoute = (val == "true")
        }
      }
    }
    return parsed
  }

  private func extractYamlValue(_ line: String, key: String) -> String? {
    let prefix = "\(key):"
    guard line.hasPrefix(prefix) else { return nil }
    let rawVal = line.dropFirst(prefix.count)
      .split(separator: "#").first?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return rawVal.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
  }

  private func probeLocalTcpPort(_ port: Int) -> Bool {
    guard port > 0 && port <= 65535 else { return false }
    let sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
    guard sock >= 0 else { return false }
    defer { close(sock) }

    let currentFlags = fcntl(sock, F_GETFL, 0)
    _ = fcntl(sock, F_SETFL, currentFlags | O_NONBLOCK)

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(UInt16(port).bigEndian)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let connectRes = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    if connectRes == 0 { return true }
    guard errno == EINPROGRESS else { return false }

    var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
    let pollRes = poll(&pfd, 1, 100)
    guard pollRes > 0, (pfd.revents & Int16(POLLOUT)) != 0 else { return false }

    var soError: Int32 = 0
    var len = socklen_t(MemoryLayout<Int32>.size)
    guard getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 else {
      return false
    }
    return soError == 0
  }

  // MARK: - Internet Sharing nat.plist, Scoped DNS & DHCP Leases (Read-Only)

  private func readNatPlist() -> [String: Any] {
    let path = "/Library/Preferences/SystemConfiguration/com.apple.nat.plist"
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
          let nat = root["NAT"] as? [String: Any] else {
      return [:]
    }

    let enabled = ((nat["Enabled"] as? NSNumber)?.intValue ?? 0) != 0
    let natType = nat["NatType"] as? String ?? "Default"
    let primaryIf = (nat["PrimaryInterface"] as? [String: Any])?["Device"] as? String ?? ""
    let ssid = (nat["AirPort"] as? [String: Any])?["NetworkName"] as? String ?? "Mac Wi-Fi Hotspot"

    return [
      "enabled": enabled,
      "natType": natType,
      "primaryDevice": primaryIf,
      "ssid": ssid,
    ]
  }

  private func readScopedDnsSummary() -> String {
    let output = runReadOnlyCommand("/usr/sbin/scutil", arguments: ["--dns"])
    var inScopedSection = false
    var server = ""
    var scopedIf = ""

    for rawLine in output.components(separatedBy: .newlines) {
      let line = rawLine.trimmingCharacters(in: .whitespaces)
      if line.contains("for scoped queries") {
        inScopedSection = true
        continue
      }
      guard inScopedSection else { continue }
      if server.isEmpty, line.hasPrefix("nameserver[0]") {
        server = line.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? ""
      } else if scopedIf.isEmpty, line.hasPrefix("if_index") {
        scopedIf = line.components(separatedBy: ":").last?.trimmingCharacters(in: .whitespaces) ?? ""
      }
      if !server.isEmpty && !scopedIf.isEmpty { break }
    }

    if !server.isEmpty {
      return "Scoped \(scopedIf) -> \(server)"
    }
    return "系统默认解析"
  }

  private func readDhcpLeases() -> [[String: Any]] {
    let path = "/var/db/dhcpd_leases"
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
      return []
    }
    var leases: [[String: Any]] = []
    for block in text.components(separatedBy: "{") {
      guard block.contains("ip_address=") else { continue }
      var name = "Client"
      var ip = ""
      var mac = ""
      for line in block.components(separatedBy: .newlines) {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("name=") {
          name = String(trimmed.dropFirst("name=".count))
        } else if trimmed.hasPrefix("ip_address=") {
          ip = String(trimmed.dropFirst("ip_address=".count))
        } else if trimmed.hasPrefix("hw_address=") {
          mac = String(trimmed.dropFirst("hw_address=".count))
        }
      }
      if !ip.isEmpty {
        leases.append([
          "hostname": name,
          "ipAddress": ip,
          "macAddress": mac,
          "activeSessions": 0,
          "rateLabel": "在线",
        ])
      }
    }
    return leases
  }

  private func buildRiskFindings(
    routes: RouteTableSnapshot,
    upstreamGlobalIpv6: String,
    natPlist: [String: Any],
    mihomoInstances: [[String: Any]],
    scopedDns: String
  ) -> [[String: Any]] {
    var findings: [[String: Any]] = []

    let natType = natPlist["natType"] as? String ?? ""
    let natPrimary = natPlist["primaryDevice"] as? String ?? ""

    if routes.defaultInterface == "en0" {
      findings.append([
        "code": "WIFI-UPSTREAM",
        "title": "当前物理上游为 Wi-Fi (en0)，macOS 不支持单无线网卡同时连接 Wi-Fi 与发射热点",
        "currentState": "default route -> \(routes.defaultGateway) (en0)",
        "protectionRule": "开启 Wi-Fi 热点共享前，请接入有线网卡 (如 en7) 作为上游互联网来源",
        "isWarning": true,
      ])
    } else if !natPrimary.isEmpty && !routes.defaultInterface.isEmpty && natPrimary != routes.defaultInterface {
      findings.append([
        "code": "IF-MISMATCH",
        "title": "系统共享主接口 (\(natPrimary)) 与当前活跃上游 (\(routes.defaultInterface)) 不一致",
        "currentState": "com.apple.nat.plist PrimaryInterface = \(natPrimary)",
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

    if natType.lowercased() == "nat64" {
      findings.append([
        "code": "NAT64",
        "title": "系统共享配置包含 NatType = Nat64",
        "currentState": "com.apple.nat.plist (PrimaryInterface: \(natPrimary.isEmpty ? routes.defaultInterface : natPrimary))",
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

  // MARK: - Low-Level Helpers

  private func readHardwareSummary() -> String {
    let brand = readSysctlString("machdep.cpu.brand_string")
    let model = readSysctlString("hw.model")
    if !brand.isEmpty && !model.isEmpty {
      return "\(brand) (\(model))"
    }
    return !brand.isEmpty ? brand : model
  }

  private func readSysctlString(_ name: String) -> String {
    var size: Int = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else {
      return ""
    }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else {
      return ""
    }
    return String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
  }

  private func readSysctlInt(_ name: String) -> Int {
    var val: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctlbyname(name, &val, &size, nil, 0) == 0 else {
      return 0
    }
    return Int(val)
  }

  private func formatSockaddrIn(_ ptr: UnsafePointer<sockaddr>) -> String {
    var addr = ptr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
    guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
      return ""
    }
    return String(cString: buffer)
  }

  private func ipv4PrefixLength(_ netmaskPtr: UnsafePointer<sockaddr>?) -> Int {
    guard let ptr = netmaskPtr, Int32(ptr.pointee.sa_family) == AF_INET else {
      return 0
    }
    let mask = ptr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
      $0.pointee.sin_addr.s_addr
    }
    return mask.nonzeroBitCount
  }

  private func formatSockaddrIn6(_ ptr: UnsafePointer<sockaddr>) -> String {
    var addr = ptr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
    var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
    guard inet_ntop(AF_INET6, &addr, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else {
      return ""
    }
    return String(cString: buffer)
  }

  private func runReadOnlyCommand(_ launchPath: String, arguments: [String]) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: launchPath)
    process.arguments = arguments
    let outPipe = Pipe()
    process.standardOutput = outPipe
    process.standardError = Pipe()

    do {
      try process.run()
      let data = outPipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      return String(data: data, encoding: .utf8) ?? ""
    } catch {
      return ""
    }
  }
}
