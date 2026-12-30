import FlutterMacOS
import Foundation

final class NetworkDiagnosticsService {
  private let trafficCollector = InterfaceTrafficCollector()

  func collectSnapshot() -> [String: Any] {
    let now = Date().timeIntervalSince1970
    let hostHardware = PosixSystemProbe.readHardwareSummary()
    let hostOs = ProcessInfo.processInfo.operatingSystemVersionString
    let ipForwardingV4 = PosixSystemProbe.readSysctlInt("net.inet.ip.forwarding")
    let ipForwardingV6 = PosixSystemProbe.readSysctlInt("net.inet6.ip6.forwarding")

    let routes = PosixSystemProbe.parseIpv4Routes()
    let natPlist = PosixSystemProbe.readNatPlist()
    let mihomoList = MihomoInstanceScanner.discoverInstances(splitRouteUtuns: routes.splitRouteUtuns)
    let knownMihomoUtuns = Set(
      mihomoList.compactMap { item -> String? in
        guard let dev = item["tunDevice"] as? String, !dev.isEmpty, dev != "未配置" else {
          return nil
        }
        return dev
      }
    ).union(routes.splitRouteUtuns)

    let rawIfaces = trafficCollector.collectRawInterfaces()
    let classifiedInterfaces = trafficCollector.classifyInterfaces(
      raw: rawIfaces,
      routes: routes,
      mihomoUtuns: knownMihomoUtuns,
      natPlist: natPlist
    )

    let activeHotspotBridge = classifiedInterfaces.first {
      ($0["role"] as? String) == "hotspotBridge" && (($0["isActive"] as? Bool) == true)
    }?["name"] as? String

    let rateTargetIf = activeHotspotBridge ?? routes.defaultInterface
    let (rxKbps, txKbps) = trafficCollector.computeThroughputKbps(
      interfaceName: rateTargetIf,
      raw: rawIfaces,
      timestamp: now
    )

    let upstreamRaw = rawIfaces[routes.defaultInterface]
    let upstreamIp = upstreamRaw?.ipv4List.first ?? "未连接"
    let upstreamGlobalIpv6 = upstreamRaw?.ipv6List.first {
      !$0.lowercased().hasPrefix("fe80:") && !$0.hasPrefix("::1")
    } ?? ""

    let scopedDns = PosixSystemProbe.readScopedDnsSummary()
    let dhcpLeases = SystemEnvAndRiskInspector.readDhcpLeases(activeBridgeIf: activeHotspotBridge)
    let risks = SystemEnvAndRiskInspector.buildRiskFindings(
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
      "hotspotSsid": natPlist.ssid,
      "natPrimaryDevice": natPlist.primaryDevice,
      "natType": natPlist.natType,
      "natEnabled": natPlist.enabled,
      "scopedDnsSummary": scopedDns,
      "interfaces": classifiedInterfaces,
      "mihomoInstances": mihomoList,
      "dhcpLeases": dhcpLeases,
      "riskFindings": risks,
    ]
  }

  func refreshConnectedClients() -> [[String: Any]] {
    let rawIfaces = trafficCollector.collectRawInterfaces()
    let routes = PosixSystemProbe.parseIpv4Routes()
    let natPlist = PosixSystemProbe.readNatPlist()
    let classifiedInterfaces = trafficCollector.classifyInterfaces(
      raw: rawIfaces,
      routes: routes,
      mihomoUtuns: routes.splitRouteUtuns,
      natPlist: natPlist
    )
    let activeHotspotBridge = classifiedInterfaces.first {
      ($0["role"] as? String) == "hotspotBridge" && (($0["isActive"] as? Bool) == true)
    }?["name"] as? String

    return SystemEnvAndRiskInspector.probeAndRefreshDhcpLeases(
      activeBridgeIf: activeHotspotBridge
    )
  }
}

final class DiagnosticsFeatureHandler: FlutterFeatureHandler {
  private let service: NetworkDiagnosticsService

  init(service: NetworkDiagnosticsService) {
    self.service = service
  }

  var channelName: String { TunBridgeChannelName.diagnostics }
  var supportedMethods: Set<String> {
    [
      "collectSnapshot",
      "refreshConnectedClients",
    ]
  }

  func handle(
    method: String,
    args: [String: Any],
    queue: DispatchQueue,
    result: @escaping FlutterResult
  ) {
    switch method {
    case "collectSnapshot":
      queue.async { [service] in
        let payload = service.collectSnapshot()
        DispatchQueue.main.async { result(payload) }
      }
    case "refreshConnectedClients":
      queue.async { [service] in
        let leases = service.refreshConnectedClients()
        DispatchQueue.main.async { result(leases) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
