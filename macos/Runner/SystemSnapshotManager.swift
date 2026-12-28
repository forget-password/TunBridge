import CryptoKit
import Darwin
import Foundation

struct SystemNetworkSnapshot: Codable {
  let snapshotId: String
  let capturedAtIso: String
  let displayTime: String
  let reason: String
  let etcPfConfSha256: String
  let ipForwardingV4: Int
  let ipForwardingV6: Int
  let defaultRouteInterface: String
  let defaultRouteGateway: String
  let mihomoSplitUtuns: [String]
  let dedicatedUtunPresent: Bool
  let scopedDnsSummary: String
  let natPlistSha256: String
  let natEnabled: Bool
  let natPrimaryDevice: String
  let natPlistBackupFile: String
  var restoredCleanly: Bool

  func toChannelMap() -> [String: Any] {
    let pfShort = etcPfConfSha256.isEmpty ? "不可读" : String(etcPfConfSha256.prefix(10))
    let pfSummary = "pf.conf#\(pfShort) • ip.fwd=\(ipForwardingV4) • nat=\(natEnabled ? 1 : 0)"
    let utunNote = mihomoSplitUtuns.isEmpty ? "无拆分TUN" : mihomoSplitUtuns.joined(separator: ",")
    let routeSummary = "default -> \(defaultRouteGateway) (\(defaultRouteInterface)) • TUN: \(utunNote)"
    return [
      "snapshotId": snapshotId,
      "timestamp": displayTime,
      "reason": reason,
      "pfSummary": pfSummary,
      "routeSummary": routeSummary,
      "restoredCleanly": restoredCleanly,
    ]
  }
}

final class SystemSnapshotManager {
  private let fileManager = FileManager.default

  var snapshotsDirectory: URL {
    let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    let dir = appSupport.appendingPathComponent("TunBridge/snapshots", isDirectory: true)
    if !fileManager.fileExists(atPath: dir.path) {
      try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    return dir
  }

  func captureAndPersistSnapshot(reason: String) throws -> SystemNetworkSnapshot {
    let now = Date()
    let idFormatter = DateFormatter()
    idFormatter.dateFormat = "yyyyMMdd-HHmmss"
    let snapshotId = "SNAP-\(idFormatter.string(from: now))"

    let timeFormatter = DateFormatter()
    timeFormatter.dateFormat = "HH:mm:ss"
    let displayTime = timeFormatter.string(from: now)

    let isoFormatter = ISO8601DateFormatter()
    let capturedAtIso = isoFormatter.string(from: now)

    let pfConfPath = "/etc/pf.conf"
    let pfSha = sha256OfFile(atPath: pfConfPath)

    let ipFwd4 = readSysctlInt("net.inet.ip.forwarding")
    let ipFwd6 = readSysctlInt("net.inet6.ip6.forwarding")
    let (defIf, defGw, splitUtuns) = inspectRoutes()
    let hasDedicatedUtun = checkDedicatedUtunExists()
    let scopedDns = inspectScopedDns()

    let natPath = "/Library/Preferences/SystemConfiguration/com.apple.nat.plist"
    let natSha = sha256OfFile(atPath: natPath)
    let (natEnabled, natPrimary) = inspectNatPlist(atPath: natPath)

    var backupFileName = ""
    if fileManager.isReadableFile(atPath: natPath) {
      backupFileName = "\(snapshotId)_com.apple.nat.plist"
      let backupUrl = snapshotsDirectory.appendingPathComponent(backupFileName)
      try? fileManager.copyItem(at: URL(fileURLWithPath: natPath), to: backupUrl)
    }

    let snapshot = SystemNetworkSnapshot(
      snapshotId: snapshotId,
      capturedAtIso: capturedAtIso,
      displayTime: displayTime,
      reason: reason,
      etcPfConfSha256: pfSha,
      ipForwardingV4: ipFwd4,
      ipForwardingV6: ipFwd6,
      defaultRouteInterface: defIf,
      defaultRouteGateway: defGw,
      mihomoSplitUtuns: splitUtuns.sorted(),
      dedicatedUtunPresent: hasDedicatedUtun,
      scopedDnsSummary: scopedDns,
      natPlistSha256: natSha,
      natEnabled: natEnabled,
      natPrimaryDevice: natPrimary,
      natPlistBackupFile: backupFileName,
      restoredCleanly: true
    )

    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let jsonData = try encoder.encode(snapshot)

    let targetFile = snapshotsDirectory.appendingPathComponent("\(snapshotId).json")
    try jsonData.write(to: targetFile, options: .atomic)

    let latestFile = snapshotsDirectory.appendingPathComponent("latest_baseline.json")
    try jsonData.write(to: latestFile, options: .atomic)

    return snapshot
  }

  func listSnapshots() -> [SystemNetworkSnapshot] {
    guard let urls = try? fileManager.contentsOfDirectory(
      at: snapshotsDirectory,
      includingPropertiesForKeys: nil
    ) else {
      return []
    }

    let decoder = JSONDecoder()
    var records: [SystemNetworkSnapshot] = []
    for url in urls where url.pathExtension == "json" && url.lastPathComponent != "latest_baseline.json" {
      if let data = try? Data(contentsOf: url),
         let snap = try? decoder.decode(SystemNetworkSnapshot.self, from: data) {
        records.append(snap)
      }
    }
    records.sort { $0.capturedAtIso > $1.capturedAtIso }
    return Array(records.prefix(15))
  }

  func verifyCurrentStateAgainstLatest() -> [String: Any] {
    let latestUrl = snapshotsDirectory.appendingPathComponent("latest_baseline.json")
    let baseline: SystemNetworkSnapshot
    if let data = try? Data(contentsOf: latestUrl),
       let decoded = try? JSONDecoder().decode(SystemNetworkSnapshot.self, from: data) {
      baseline = decoded
    } else if let captured = try? captureAndPersistSnapshot(reason: "首次自动建立恢复比对基线") {
      baseline = captured
    } else {
      return [
        "passed": false,
        "snapshotId": "NONE",
        "summary": "无法读取或创建基线快照文件",
        "checks": [[String: Any]](),
      ]
    }

    let currentPfSha = sha256OfFile(atPath: "/etc/pf.conf")
    let (curDefIf, curDefGw, _) = inspectRoutes()
    let curDedicatedUtun = checkDedicatedUtunExists()
    let curScopedDns = inspectScopedDns()

    let pfIntact = !currentPfSha.isEmpty && currentPfSha == baseline.etcPfConfSha256
    let noResidueUtun = !curDedicatedUtun
    let routeHealthy = !curDefIf.isEmpty && !curDefGw.isEmpty
    let dnsNoVirtualLeak = !curScopedDns.contains("198.18.") && !curScopedDns.contains("198.19.")

    let checks: [[String: Any]] = [
      [
        "name": "/etc/pf.conf 主规则完整性",
        "passed": pfIntact,
        "detail": pfIntact
          ? "SHA-256 一致 (\(String(currentPfSha.prefix(12)))...)，零覆盖修改"
          : "SHA-256 与基线不一致",
      ],
      [
        "name": "专属虚拟隧道无残留",
        "passed": noResidueUtun,
        "detail": noResidueUtun
          ? "系统中无残留 10.255.255.x 专属 utunH 接口"
          : "检测到 10.255.255.x 接口仍在运行",
      ],
      [
        "name": "宿主机默认路由可达性",
        "passed": routeHealthy,
        "detail": routeHealthy
          ? "default -> \(curDefGw) (\(curDefIf))"
          : "未检测到活跃默认物理网关",
      ],
      [
        "name": "系统 Scoped DNS 无虚拟地址残留",
        "passed": dnsNoVirtualLeak,
        "detail": curScopedDns,
      ],
    ]

    let allPassed = pfIntact && noResidueUtun && routeHealthy && dnsNoVirtualLeak
    updateSnapshotVerificationFlag(snapshotId: baseline.snapshotId, passed: allPassed)

    return [
      "passed": allPassed,
      "snapshotId": baseline.snapshotId,
      "summary": allPassed
        ? "与基线 \(baseline.snapshotId) 核对通过：主 PF 规则未改动、无隧道残留、宿主机路由与 DNS 正常"
        : "基线核对发现差异项，请检查校验明细",
      "checks": checks,
    ]
  }

  private func updateSnapshotVerificationFlag(snapshotId: String, passed: Bool) {
    let url = snapshotsDirectory.appendingPathComponent("\(snapshotId).json")
    guard let data = try? Data(contentsOf: url),
          var snap = try? JSONDecoder().decode(SystemNetworkSnapshot.self, from: data) else {
      return
    }
    snap.restoredCleanly = passed
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    if let updated = try? encoder.encode(snap) {
      try? updated.write(to: url, options: .atomic)
    }
  }

  // MARK: - Inspection Primitives

  private func sha256OfFile(atPath path: String) -> String {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
      return ""
    }
    let digest = SHA256.hash(data: data)
    return digest.map { String(format: "%02x", $0) }.joined()
  }

  private func readSysctlInt(_ name: String) -> Int {
    var val: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctlbyname(name, &val, &size, nil, 0) == 0 else {
      return 0
    }
    return Int(val)
  }

  private func inspectRoutes() -> (String, String, [String]) {
    let output = runCommand("/usr/sbin/netstat", args: ["-rn", "-f", "inet"])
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
      if netif.hasPrefix("utun") && (dst == "128.0/1" || dst == "128/1" || dst == "1") {
        splitUtuns.insert(netif)
      }
    }
    return (defIf, defGw, Array(splitUtuns))
  }

  private func checkDedicatedUtunExists() -> Bool {
    var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
      return false
    }
    defer { freeifaddrs(first) }

    var cur: UnsafeMutablePointer<ifaddrs>? = first
    while let ifa = cur?.pointee {
      let name = String(cString: ifa.ifa_name)
      if name.hasPrefix("utun"), let addr = ifa.ifa_addr, Int32(addr.pointee.sa_family) == AF_INET {
        var sinAddr = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        if inet_ntop(AF_INET, &sinAddr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
          let ip = String(cString: buf)
          if ip.hasPrefix("10.255.255.") {
            return true
          }
        }
      }
      cur = ifa.ifa_next
    }
    return false
  }

  private func inspectScopedDns() -> String {
    let output = runCommand("/usr/sbin/scutil", args: ["--dns"])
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

  private func inspectNatPlist(atPath path: String) -> (Bool, String) {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
          let nat = root["NAT"] as? [String: Any] else {
      return (false, "")
    }
    let enabled = ((nat["Enabled"] as? NSNumber)?.intValue ?? 0) != 0
    let dev = (nat["PrimaryInterface"] as? [String: Any])?["Device"] as? String ?? ""
    return (enabled, dev)
  }

  private func runCommand(_ path: String, args: [String]) -> String {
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
