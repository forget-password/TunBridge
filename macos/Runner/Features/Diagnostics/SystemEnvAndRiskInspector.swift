import Foundation

enum SystemEnvAndRiskInspector {
  static func readDhcpLeases() -> [[String: Any]] {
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
