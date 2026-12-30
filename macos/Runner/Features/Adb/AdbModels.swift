import Foundation

enum AdbBonjourKind: String {
  case tlsConnect = "_adb-tls-connect._tcp."
  case tlsPairing = "_adb-tls-pairing._tcp."
  case legacyTcp = "_adb._tcp."

  static func fromServiceType(_ rawType: String) -> AdbBonjourKind? {
    let normalized = rawType.hasSuffix(".") ? rawType : "\(rawType)."
    switch normalized {
    case AdbBonjourKind.tlsConnect.rawValue:
      return .tlsConnect
    case AdbBonjourKind.tlsPairing.rawValue:
      return .tlsPairing
    case AdbBonjourKind.legacyTcp.rawValue:
      return .legacyTcp
    default:
      return nil
    }
  }
}

struct AdbBonjourEndpoint {
  let key: String
  let kind: AdbBonjourKind
  let serviceName: String
  let hostName: String
  let ipv4List: [String]
  let port: Int
  let modelName: String
  let apiLevel: String
}

struct ConnectedAdbRecord {
  let serial: String
  let state: String
  let modelName: String
}

enum AdbDeviceMerger {
  private struct MergedBuilder {
    var id: String
    var ipAddress: String
    var deviceName: String = ""
    var apiLevel: String = ""
    var connectPort: Int = 0
    var pairingPort: Int = 0
    var connectServiceName: String = ""
    var serial: String = ""
    var state: String = "discovered"
    var onHotspot: Bool = false
  }

  static func extractIpv4Prefix24(from subnet: String) -> String {
    let ipOnly = subnet.split(separator: "/").first.map(String.init) ?? subnet
    let parts = ipOnly.split(separator: ".")
    guard parts.count == 4 else { return "" }
    return "\(parts[0]).\(parts[1]).\(parts[2])."
  }

  static func mergeDevices(
    endpoints: [AdbBonjourEndpoint],
    adbRecords: [ConnectedAdbRecord],
    hotspotPrefix: String
  ) -> [[String: Any]] {
    var byIp: [String: MergedBuilder] = [:]

    for ep in endpoints where !ep.ipv4List.isEmpty {
      let chosenIp = ep.ipv4List.first { !hotspotPrefix.isEmpty && $0.hasPrefix(hotspotPrefix) }
        ?? ep.ipv4List[0]

      var builder = byIp[chosenIp] ?? MergedBuilder(
        id: chosenIp,
        ipAddress: chosenIp,
        onHotspot: !hotspotPrefix.isEmpty && chosenIp.hasPrefix(hotspotPrefix)
      )

      if !ep.modelName.isEmpty {
        builder.deviceName = ep.modelName
      } else if builder.deviceName.isEmpty && !ep.hostName.isEmpty {
        builder.deviceName = ep.hostName
      }
      if !ep.apiLevel.isEmpty {
        builder.apiLevel = ep.apiLevel
      }

      switch ep.kind {
      case .tlsConnect:
        builder.connectPort = ep.port
        builder.connectServiceName = ep.serviceName
      case .tlsPairing:
        builder.pairingPort = ep.port
      case .legacyTcp:
        if builder.connectPort == 0 {
          builder.connectPort = ep.port
        }
      }

      byIp[chosenIp] = builder
    }

    var standaloneRecords: [[String: Any]] = []

    for rec in adbRecords {
      let mappedState = mapAdbState(rec.state)

      if let colonIdx = rec.serial.lastIndex(of: ":") {
        let hostPart = String(rec.serial[..<colonIdx])
        let portPart = Int(rec.serial[rec.serial.index(after: colonIdx)...]) ?? 0
        if PosixSystemProbe.isIpv4Literal(hostPart) {
          var builder = byIp[hostPart] ?? MergedBuilder(
            id: hostPart,
            ipAddress: hostPart,
            onHotspot: !hotspotPrefix.isEmpty && hostPart.hasPrefix(hotspotPrefix)
          )
          if builder.deviceName.isEmpty && !rec.modelName.isEmpty {
            builder.deviceName = rec.modelName
          }
          if portPart > 0 && (rec.state == "device" || builder.connectPort == 0) {
            builder.connectPort = portPart
          }
          if statePriority(mappedState) >= statePriority(builder.state) {
            builder.serial = rec.serial
            builder.state = mappedState
          }
          byIp[hostPart] = builder
          continue
        }
      }

      var matchedByService = false
      for (ip, var builder) in byIp {
        if !builder.connectServiceName.isEmpty && rec.serial.hasPrefix(builder.connectServiceName) {
          if builder.deviceName.isEmpty && !rec.modelName.isEmpty {
            builder.deviceName = rec.modelName
          }
          if statePriority(mappedState) >= statePriority(builder.state) {
            builder.serial = rec.serial
            builder.state = mappedState
          }
          byIp[ip] = builder
          matchedByService = true
          break
        }
      }

      if !matchedByService && rec.serial.contains("_adb-tls-") {
        standaloneRecords.append([
          "id": rec.serial,
          "deviceName": rec.modelName.isEmpty ? rec.serial : rec.modelName,
          "ipAddress": rec.serial,
          "connectPort": 0,
          "pairingPort": 0,
          "state": mappedState,
          "serial": rec.serial,
          "apiLevel": "",
          "onHotspot": false,
        ])
      }
    }

    var results: [[String: Any]] = byIp.values.map { item in
      var finalState = item.state
      if finalState == "discovered" && item.pairingPort > 0 {
        finalState = "pairing_ready"
      }
      let displayName = item.deviceName.isEmpty ? "Android Device" : item.deviceName
      return [
        "id": item.id,
        "deviceName": displayName,
        "ipAddress": item.ipAddress,
        "connectPort": item.connectPort,
        "pairingPort": item.pairingPort,
        "state": finalState,
        "serial": item.serial,
        "apiLevel": item.apiLevel,
        "onHotspot": item.onHotspot,
      ]
    }
    results.append(contentsOf: standaloneRecords)

    results.sort { a, b in
      let h1 = (a["onHotspot"] as? Bool) ?? false
      let h2 = (b["onHotspot"] as? Bool) ?? false
      if h1 != h2 { return h1 && !h2 }
      let c1 = ((a["state"] as? String) == "connected")
      let c2 = ((b["state"] as? String) == "connected")
      if c1 != c2 { return c1 && !c2 }
      return ((a["ipAddress"] as? String) ?? "") < ((b["ipAddress"] as? String) ?? "")
    }
    return results
  }

  private static func mapAdbState(_ raw: String) -> String {
    switch raw {
    case "device":
      return "connected"
    case "unauthorized":
      return "unauthorized"
    case "offline":
      return "offline"
    default:
      return "discovered"
    }
  }

  private static func statePriority(_ state: String) -> Int {
    switch state {
    case "connected":
      return 4
    case "unauthorized":
      return 3
    case "pairing_ready":
      return 2
    case "offline":
      return 1
    default:
      return 0
    }
  }
}
