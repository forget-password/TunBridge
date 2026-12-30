import Darwin
import Foundation

struct RawInterfaceRecord {
  let name: String
  var flags: UInt32 = 0
  var mtu: Int = 0
  var rxBytes: UInt64 = 0
  var txBytes: UInt64 = 0
  var ipv4List: [String] = []
  var peerIpv4: String = ""
  var ipv6List: [String] = []
}

final class InterfaceTrafficCollector {
  private struct ByteCounterSample {
    let timestamp: TimeInterval
    let rxBytes: UInt64
    let txBytes: UInt64
  }

  private let lock = NSLock()
  private var lastCounters: [String: ByteCounterSample] = [:]

  func collectRawInterfaces() -> [String: RawInterfaceRecord] {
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
          let ip = PosixSystemProbe.formatSockaddrIn(addr)
          let prefix = PosixSystemProbe.ipv4PrefixLength(ifa.ifa_netmask)
          if !ip.isEmpty {
            let formatted = prefix > 0 ? "\(ip)/\(prefix)" : ip
            if !record.ipv4List.contains(formatted) {
              record.ipv4List.append(formatted)
            }
          }
          if (Int32(ifa.ifa_flags) & IFF_POINTOPOINT) != 0, let dst = ifa.ifa_dstaddr {
            let peer = PosixSystemProbe.formatSockaddrIn(dst)
            if !peer.isEmpty {
              record.peerIpv4 = peer
            }
          }
        } else if family == AF_INET6 {
          let ip6 = PosixSystemProbe.formatSockaddrIn6(addr)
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

  func computeThroughputKbps(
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

  func classifyInterfaces(
    raw: [String: RawInterfaceRecord],
    routes: RouteTableSnapshot,
    mihomoUtuns: Set<String>,
    natPlist: NatPlistSnapshot
  ) -> [[String: Any]] {
    var items: [[String: Any]] = []
    var systemUtunNames: [String] = []
    var systemUtunActiveCount = 0
    var systemUtunMinMtu = 1500

    for name in raw.keys.sorted() {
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
      items.append([
        "name": "bridge100",
        "displayRole": "热点局域网桥",
        "role": "hotspotBridge",
        "ipv4": natPlist.enabled ? "等待地址分配" : "未激活",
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
}
