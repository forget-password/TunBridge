import Foundation

final class MihomoInstanceScannerCache {
  static let lock = NSLock()
  static var cachedAt: TimeInterval = 0
  static var cachedList: [[String: Any]] = []
}

enum MihomoInstanceScanner {
  private struct ParsedMihomoYaml {
    var mixedPort: Int = 0
    var socksPort: Int = 0
    var tunEnabled: Bool = false
    var tunDevice: String = ""
    var tunStack: String = ""
    var strictRoute: Bool = false
    var ipv6Enabled: Bool = false
  }

  static func discoverInstances(splitRouteUtuns: Set<String>) -> [[String: Any]] {
    let now = Date().timeIntervalSince1970
    MihomoInstanceScannerCache.lock.lock()
    if !MihomoInstanceScannerCache.cachedList.isEmpty && (now - MihomoInstanceScannerCache.cachedAt) < 4.5 {
      let list = MihomoInstanceScannerCache.cachedList
      MihomoInstanceScannerCache.lock.unlock()
      return list
    }
    MihomoInstanceScannerCache.lock.unlock()

    var discovered: [[String: Any]] = []
    var seenIds: Set<String> = []

    let psOutput = PosixSystemProbe.runReadOnlyCommand("/bin/ps", arguments: ["-axo", "pid=,args="])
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
      let portReachable = effectivePort > 0 ? PosixSystemProbe.probeLocalTcpPort(effectivePort) : false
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
      let portReachable = PosixSystemProbe.probeLocalTcpPort(effectivePort)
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
    MihomoInstanceScannerCache.lock.lock()
    MihomoInstanceScannerCache.cachedList = discovered
    MihomoInstanceScannerCache.cachedAt = Date().timeIntervalSince1970
    MihomoInstanceScannerCache.lock.unlock()
    return discovered
  }

  private static func extractArgPath(tokens: [String], startIndex: Int) -> String {
    var parts: [String] = []
    for idx in startIndex..<tokens.count {
      let tok = tokens[idx]
      if tok.hasPrefix("-") { break }
      parts.append(tok)
    }
    return parts.joined(separator: " ")
  }

  private static func parseMihomoConfig(at path: String) -> ParsedMihomoYaml {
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

  private static func extractYamlValue(_ line: String, key: String) -> String? {
    let prefix = "\(key):"
    guard line.hasPrefix(prefix) else { return nil }
    let rawVal = line.dropFirst(prefix.count)
      .split(separator: "#").first?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return rawVal.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
  }
}
