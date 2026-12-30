import Darwin
import Foundation

final class AdbWirelessService: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
  private enum BonjourKind: String {
    case tlsConnect = "_adb-tls-connect._tcp."
    case tlsPairing = "_adb-tls-pairing._tcp."
    case legacyTcp = "_adb._tcp."
  }

  private struct BonjourEndpoint {
    let key: String
    let kind: BonjourKind
    let serviceName: String
    let hostName: String
    let ipv4List: [String]
    let port: Int
    let modelName: String
    let apiLevel: String
  }

  private struct ConnectedAdbRecord {
    let serial: String
    let state: String
    let modelName: String
  }

  private let lock = NSLock()
  private let adbExecLock = NSLock()
  private var connectBrowser: NetServiceBrowser?
  private var pairingBrowser: NetServiceBrowser?
  private var legacyBrowser: NetServiceBrowser?
  private var activeServices: [String: NetService] = [:]
  private var resolvedEndpoints: [String: BonjourEndpoint] = [:]

  private var cachedAdbDevices: [ConnectedAdbRecord] = []
  private var cachedAdbMdnsEndpoints: [BonjourEndpoint] = []
  private var lastAdbPollAt: TimeInterval = 0
  private let adbPollInterval: TimeInterval = 2.5

  override init() {
    super.init()
    startBrowsersOnMain()
  }

  // MARK: - Public API (Thread-Safe)

  func inspectStatus(hotspotSubnet: String) -> [String: Any] {
    let adbPath = locateAdbBinary()
    let hotspotPrefix = extractIpv4Prefix24(from: hotspotSubnet)

    var adbRecords: [ConnectedAdbRecord]
    let mdnsFromAdb: [BonjourEndpoint]
    if !adbPath.isEmpty {
      let polled = pollConnectedAdbState(adbPath: adbPath, force: false)
      adbRecords = polled.devices
      mdnsFromAdb = polled.mdnsEndpoints
    } else {
      adbRecords = []
      mdnsFromAdb = []
    }

    lock.lock()
    var endpointMap = resolvedEndpoints
    lock.unlock()
    for ep in mdnsFromAdb where endpointMap[ep.key] == nil {
      endpointMap[ep.key] = ep
    }
    let endpoints = Array(endpointMap.values)

    if !adbPath.isEmpty {
      // Auto-clean duplicate transports if both mDNS serial and IP:port serial are simultaneously connected
      var svcByHost: [String: Set<String>] = [:]
      for ep in endpoints where ep.kind == .tlsConnect && !ep.serviceName.isEmpty {
        for ip in ep.ipv4List {
          svcByHost[ip, default: []].insert(ep.serviceName)
        }
      }
      var didDeduplicate = false
      for (host, svcNames) in svcByHost {
        let hasIpDevice = adbRecords.contains { $0.state == "device" && $0.serial.hasPrefix("\(host):") }
        let hasMdnsDevice = adbRecords.contains { rec in
          rec.state == "device" && svcNames.contains(where: { rec.serial.hasPrefix($0) })
        }
        if hasIpDevice && hasMdnsDevice {
          for rec in adbRecords where rec.state == "device" && rec.serial.hasPrefix("\(host):") {
            _ = runAdb(binary: adbPath, args: ["disconnect", rec.serial], timeoutSec: 3.0)
          }
          didDeduplicate = true
        }
      }
      if didDeduplicate {
        invalidateAdbCache()
        adbRecords = pollConnectedAdbState(adbPath: adbPath, force: true).devices
      }
    }

    let mergedDevices = mergeDevices(
      endpoints: endpoints,
      adbRecords: adbRecords,
      hotspotPrefix: hotspotPrefix
    )

    return [
      "adbAvailable": !adbPath.isEmpty,
      "adbPath": adbPath,
      "devices": mergedDevices,
    ]
  }

  func connectDevice(host: String, port: Int) -> [String: Any] {
    let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedHost.isEmpty, port > 0, port <= 65535 else {
      return [
        "succeeded": false,
        "message": "无效的 ADB 目标地址或端口 (\(trimmedHost):\(port))",
      ]
    }
    let adbPath = locateAdbBinary()
    guard !adbPath.isEmpty else {
      return [
        "succeeded": false,
        "message": "未找到本机 adb 可执行文件，请先安装 Android SDK Platform-Tools",
      ]
    }

    let target = "\(trimmedHost):\(port)"
    adbExecLock.lock()
    defer { adbExecLock.unlock() }

    _ = ensureAdbServerRunningLocked(adbPath: adbPath)
    if let existingSerial = findConnectedSerial(adbPath: adbPath, host: trimmedHost) {
      return [
        "succeeded": true,
        "message": "设备已处于连接状态 (\(existingSerial))",
      ]
    }

    var res = runAdb(binary: adbPath, args: ["connect", target], timeoutSec: 10.0)

    // Auto-heal macOS 15 Local Network Privacy / stale or crashed daemon errors
    var healedDaemon = false
    if shouldAutoHealAdbOutput(res.output) {
      _ = runAdb(binary: adbPath, args: ["kill-server"], timeoutSec: 5.0)
      _ = runAdb(binary: adbPath, args: ["start-server"], timeoutSec: 12.0)
      healedDaemon = true

      // With ADB_MDNS_OPENSCREEN=0, already-paired TLS devices often auto-connect within ~1s;
      // check first to avoid racing TLS handshake or creating a duplicate transport.
      for _ in 0..<4 {
        Thread.sleep(forTimeInterval: 0.4)
        if let autoSerial = findConnectedSerial(adbPath: adbPath, host: trimmedHost) {
          return [
            "succeeded": true,
            "message": "[已自动重启旧 ADB 守护进程并刷新权限] 已自动连接 \(autoSerial)",
          ]
        }
      }

      res = runAdb(binary: adbPath, args: ["connect", target], timeoutSec: 10.0)
    }

    invalidateAdbCache()
    let connectedSerialAfter = findConnectedSerial(adbPath: adbPath, host: trimmedHost)
    let lower = res.output.lowercased()
    let ok = connectedSerialAfter != nil ||
      (!res.timedOut &&
        (lower.contains("connected to") || lower.contains("already connected to")) &&
        !lower.contains("cannot connect") &&
        !lower.contains("failed to connect"))

    // Deduplicate if both mDNS serial and IP:port serial were registered for the same phone
    deduplicateTransportsIfNeeded(adbPath: adbPath, host: trimmedHost)

    let cleanMsg = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
    let prefix = healedDaemon ? "[已自动重启旧 ADB 守护进程并刷新权限] " : ""
    let fallbackOkMsg = "已连接 \(connectedSerialAfter ?? target)"
    return [
      "succeeded": ok,
      "message": prefix + (cleanMsg.isEmpty ? (ok ? fallbackOkMsg : "连接 \(target) 超时或失败（若首次连接请先使用配对码配对）") : cleanMsg),
    ]
  }

  func pairDevice(
    host: String,
    pairingPort: Int,
    pairingCode: String,
    connectPort: Int
  ) -> [String: Any] {
    let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
    let trimmedCode = pairingCode.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedHost.isEmpty, pairingPort > 0, pairingPort <= 65535, !trimmedCode.isEmpty else {
      return [
        "succeeded": false,
        "message": "配对参数不完整（需要 IP、配对端口与 6 位配对码）",
      ]
    }
    let adbPath = locateAdbBinary()
    guard !adbPath.isEmpty else {
      return [
        "succeeded": false,
        "message": "未找到本机 adb 可执行文件，请先安装 Android SDK Platform-Tools",
      ]
    }

    let pairTarget = "\(trimmedHost):\(pairingPort)"
    adbExecLock.lock()
    defer { adbExecLock.unlock() }

    _ = ensureAdbServerRunningLocked(adbPath: adbPath)
    var pairRes = runAdb(
      binary: adbPath,
      args: ["pair", pairTarget, trimmedCode],
      timeoutSec: 15.0
    )

    var healedDaemon = false
    if shouldAutoHealAdbOutput(pairRes.output) {
      _ = runAdb(binary: adbPath, args: ["kill-server"], timeoutSec: 5.0)
      _ = runAdb(binary: adbPath, args: ["start-server"], timeoutSec: 12.0)
      pairRes = runAdb(
        binary: adbPath,
        args: ["pair", pairTarget, trimmedCode],
        timeoutSec: 15.0
      )
      healedDaemon = true
    }

    invalidateAdbCache()
    let pairedOk = !pairRes.timedOut &&
      pairRes.output.localizedCaseInsensitiveContains("Successfully paired")

    let pairText = pairRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
    let healNote = healedDaemon ? "[已自动刷新 ADB 本地网络权限] " : ""

    guard pairedOk else {
      return [
        "succeeded": false,
        "message": healNote + (pairText.isEmpty ? "配对 \(pairTarget) 失败或超时" : pairText),
      ]
    }

    // Resolve latest connectPort if Bonjour already discovered _adb-tls-connect._tcp for this host
    var effectiveConnectPort = connectPort
    if effectiveConnectPort <= 0 {
      lock.lock()
      for ep in resolvedEndpoints.values where ep.kind == .tlsConnect && ep.ipv4List.contains(trimmedHost) {
        if ep.port > 0 {
          effectiveConnectPort = ep.port
          break
        }
      }
      lock.unlock()
    }

    // Wait briefly to see if native Bonjour auto-connects the newly paired TLS device
    for _ in 0..<4 {
      Thread.sleep(forTimeInterval: 0.35)
      if let autoSerial = findConnectedSerial(adbPath: adbPath, host: trimmedHost) {
        return [
          "succeeded": true,
          "message": "\(healNote)配对成功，已自动连接 \(autoSerial)",
        ]
      }
    }

    if effectiveConnectPort > 0 {
      let connTarget = "\(trimmedHost):\(effectiveConnectPort)"
      let connRes = runAdb(binary: adbPath, args: ["connect", connTarget], timeoutSec: 8.0)
      invalidateAdbCache()
      deduplicateTransportsIfNeeded(adbPath: adbPath, host: trimmedHost)
      let connText = connRes.output.trimmingCharacters(in: .whitespacesAndNewlines)
      return [
        "succeeded": true,
        "message": "\(healNote)配对成功，\(connText.isEmpty ? "已自动连接 \(connTarget)" : connText)",
      ]
    }

    return [
      "succeeded": true,
      "message": healNote + (pairText.isEmpty ? "配对成功，请点击连接按钮连接调试端口" : pairText),
    ]
  }

  func disconnectDevice(endpoint: String) -> [String: Any] {
    let target = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
    let adbPath = locateAdbBinary()
    guard !adbPath.isEmpty else {
      return [
        "succeeded": false,
        "message": "未找到本机 adb 可执行文件",
      ]
    }

    adbExecLock.lock()
    defer { adbExecLock.unlock() }
    _ = ensureAdbServerRunningLocked(adbPath: adbPath)

    if target.isEmpty {
      let res = runAdb(binary: adbPath, args: ["disconnect"], timeoutSec: 5.0)
      invalidateAdbCache()
      let msg = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
      return [
        "succeeded": !res.timedOut && res.exitCode == 0,
        "message": msg.isEmpty ? "已断开所有无线 ADB 连接" : msg,
      ]
    }

    // Disconnect all matching transports (both IP:port and _adb-tls-connect._tcp mDNS serial)
    let serialsToDisconnect = findAllSerialsForTarget(adbPath: adbPath, target: target)
    var outputs: [String] = []
    var allOk = true
    for serial in serialsToDisconnect {
      let res = runAdb(binary: adbPath, args: ["disconnect", serial], timeoutSec: 5.0)
      if res.timedOut || res.exitCode != 0 {
        allOk = false
      }
      let out = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
      if !out.isEmpty {
        outputs.append(out)
      }
    }
    invalidateAdbCache()
    let combined = outputs.joined(separator: " / ")
    return [
      "succeeded": allOk,
      "message": combined.isEmpty ? "已断开 \(target)" : combined,
    ]
  }

  func restartServerAndRefresh() -> [String: Any] {
    startBrowsersOnMain()
    let adbPath = locateAdbBinary()
    guard !adbPath.isEmpty else {
      return [
        "succeeded": false,
        "message": "已刷新 Bonjour 扫描，但本机未找到 adb 可执行文件",
      ]
    }
    adbExecLock.lock()
    defer { adbExecLock.unlock() }

    _ = runAdb(binary: adbPath, args: ["kill-server"], timeoutSec: 5.0)
    let startRes = runAdb(binary: adbPath, args: ["start-server"], timeoutSec: 12.0)
    invalidateAdbCache()
    _ = pollConnectedAdbStateLocked(adbPath: adbPath, force: true)
    let ok = !startRes.timedOut && (startRes.exitCode == 0 || isAdbServerListening())
    return [
      "succeeded": ok,
      "message": ok
        ? "已使用原生 Bonjour 模式 (ADB_MDNS_OPENSCREEN=0) 重启 ADB 服务并重新扫描热点设备"
        : "重启 ADB 服务异常: \(startRes.output.trimmingCharacters(in: .whitespacesAndNewlines))",
    ]
  }

  // MARK: - Bonjour Discovery (Main RunLoop)

  private func startBrowsersOnMain() {
    let work = { [weak self] in
      guard let self = self else { return }
      self.connectBrowser?.stop()
      self.pairingBrowser?.stop()
      self.legacyBrowser?.stop()

      self.lock.lock()
      for svc in self.activeServices.values {
        svc.stop()
      }
      self.activeServices.removeAll()
      self.resolvedEndpoints.removeAll()
      self.lock.unlock()

      let cb = NetServiceBrowser()
      cb.delegate = self
      cb.includesPeerToPeer = true
      cb.searchForServices(ofType: BonjourKind.tlsConnect.rawValue, inDomain: "local.")
      self.connectBrowser = cb

      let pb = NetServiceBrowser()
      pb.delegate = self
      pb.includesPeerToPeer = true
      pb.searchForServices(ofType: BonjourKind.tlsPairing.rawValue, inDomain: "local.")
      self.pairingBrowser = pb

      let lb = NetServiceBrowser()
      lb.delegate = self
      lb.includesPeerToPeer = true
      lb.searchForServices(ofType: BonjourKind.legacyTcp.rawValue, inDomain: "local.")
      self.legacyBrowser = lb
    }

    if Thread.isMainThread {
      work()
    } else {
      DispatchQueue.main.async(execute: work)
    }
  }

  private func kindForServiceType(_ rawType: String) -> BonjourKind? {
    let normalized = rawType.hasSuffix(".") ? rawType : "\(rawType)."
    if normalized == BonjourKind.tlsConnect.rawValue {
      return .tlsConnect
    } else if normalized == BonjourKind.tlsPairing.rawValue {
      return .tlsPairing
    } else if normalized == BonjourKind.legacyTcp.rawValue {
      return .legacyTcp
    }
    return nil
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser,
    didFind service: NetService,
    moreComing: Bool
  ) {
    guard let kind = kindForServiceType(service.type) else { return }
    let key = "\(kind.rawValue)|\(service.name)"
    lock.lock()
    activeServices[key] = service
    lock.unlock()

    service.delegate = self
    service.resolve(withTimeout: 5.0)
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser,
    didRemove service: NetService,
    moreComing: Bool
  ) {
    guard let kind = kindForServiceType(service.type) else { return }
    let key = "\(kind.rawValue)|\(service.name)"
    lock.lock()
    activeServices.removeValue(forKey: key)
    resolvedEndpoints.removeValue(forKey: key)
    lock.unlock()
  }

  func netServiceDidResolveAddress(_ sender: NetService) {
    guard let kind = kindForServiceType(sender.type), sender.port > 0 else { return }
    let key = "\(kind.rawValue)|\(sender.name)"

    var ipv4s: [String] = []
    if let addrs = sender.addresses {
      for data in addrs where data.count >= MemoryLayout<sockaddr_in>.size {
        let ip: String = data.withUnsafeBytes { rawBuf in
          guard let base = rawBuf.baseAddress else { return "" }
          let sa = base.assumingMemoryBound(to: sockaddr.self)
          guard Int32(sa.pointee.sa_family) == AF_INET else { return "" }
          var sinAddr = base.assumingMemoryBound(to: sockaddr_in.self).pointee.sin_addr
          var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
          guard inet_ntop(AF_INET, &sinAddr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else {
            return ""
          }
          return String(cString: buf)
        }
        if !ip.isEmpty, ip != "0.0.0.0", !ip.hasPrefix("127."), !ipv4s.contains(ip) {
          ipv4s.append(ip)
        }
      }
    }

    guard !ipv4s.isEmpty else { return }

    var model = ""
    var api = ""
    if let txtData = sender.txtRecordData() {
      let dict = NetService.dictionary(fromTXTRecord: txtData)
      if let nameBytes = dict["name"], let str = String(data: nameBytes, encoding: .utf8) {
        model = str.trimmingCharacters(in: .whitespacesAndNewlines)
      }
      if let apiBytes = dict["api"], let str = String(data: apiBytes, encoding: .utf8) {
        api = str.trimmingCharacters(in: .whitespacesAndNewlines)
      }
    }

    let cleanHost = (sender.hostName ?? "")
      .trimmingCharacters(in: CharacterSet(charactersIn: "."))

    let endpoint = BonjourEndpoint(
      key: key,
      kind: kind,
      serviceName: sender.name,
      hostName: cleanHost,
      ipv4List: ipv4s,
      port: sender.port,
      modelName: model,
      apiLevel: api
    )

    lock.lock()
    resolvedEndpoints[key] = endpoint
    lock.unlock()
  }

  // MARK: - Device Merging & ADB Process Helpers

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

  private func mergeDevices(
    endpoints: [BonjourEndpoint],
    adbRecords: [ConnectedAdbRecord],
    hotspotPrefix: String
  ) -> [[String: Any]] {
    var byIp: [String: MergedBuilder] = [:]

    for ep in endpoints {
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

      // Case 1: IPv4:port serial (e.g. 192.168.2.2:42161)
      if let colonIdx = rec.serial.lastIndex(of: ":") {
        let hostPart = String(rec.serial[..<colonIdx])
        let portPart = Int(rec.serial[rec.serial.index(after: colonIdx)...]) ?? 0
        if isIpv4Literal(hostPart) {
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

      // Case 2: mDNS service serial (e.g. adb-f814ddd3-nd1rxn._adb-tls-connect._tcp.)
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

  private func statePriority(_ state: String) -> Int {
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

  private func serviceNamesForHost(_ host: String) -> Set<String> {
    var names: Set<String> = []
    lock.lock()
    for ep in resolvedEndpoints.values where ep.kind == .tlsConnect && ep.ipv4List.contains(host) {
      if !ep.serviceName.isEmpty {
        names.insert(ep.serviceName)
      }
    }
    for ep in cachedAdbMdnsEndpoints where ep.kind == .tlsConnect && ep.ipv4List.contains(host) {
      if !ep.serviceName.isEmpty {
        names.insert(ep.serviceName)
      }
    }
    lock.unlock()
    return names
  }

  private func findConnectedSerial(adbPath: String, host: String) -> String? {
    let polled = pollConnectedAdbStateLocked(adbPath: adbPath, force: true)
    let svcNames = serviceNamesForHost(host)
    for rec in polled.devices where rec.state == "device" {
      if rec.serial == host || rec.serial.hasPrefix("\(host):") {
        return rec.serial
      }
      if svcNames.contains(where: { rec.serial.hasPrefix($0) }) {
        return rec.serial
      }
    }
    return nil
  }

  private func findAllSerialsForTarget(adbPath: String, target: String) -> [String] {
    let polled = pollConnectedAdbStateLocked(adbPath: adbPath, force: true)
    var host = target
    if let colonIdx = target.lastIndex(of: ":") {
      let candidate = String(target[..<colonIdx])
      if isIpv4Literal(candidate) {
        host = candidate
      }
    }
    lock.lock()
    let allKnown = Array(resolvedEndpoints.values) + cachedAdbMdnsEndpoints
    lock.unlock()
    for ep in allKnown where ep.kind == .tlsConnect {
      if target.hasPrefix(ep.serviceName), let firstIp = ep.ipv4List.first {
        host = firstIp
        break
      }
    }

    let svcNames = serviceNamesForHost(host)
    var matched: [String] = []
    for rec in polled.devices {
      if rec.serial == target || rec.serial == host || rec.serial.hasPrefix("\(host):") {
        matched.append(rec.serial)
      } else if svcNames.contains(where: { rec.serial.hasPrefix($0) }) {
        matched.append(rec.serial)
      }
    }
    return matched.isEmpty ? [target] : matched
  }

  private func deduplicateTransportsIfNeeded(adbPath: String, host: String) {
    let polled = pollConnectedAdbStateLocked(adbPath: adbPath, force: true)
    let svcNames = serviceNamesForHost(host)
    guard !svcNames.isEmpty else { return }
    var ipSerials: [String] = []
    var mdnsConnected = false
    for rec in polled.devices where rec.state == "device" {
      if rec.serial.hasPrefix("\(host):") {
        ipSerials.append(rec.serial)
      } else if svcNames.contains(where: { rec.serial.hasPrefix($0) }) {
        mdnsConnected = true
      }
    }
    if mdnsConnected && !ipSerials.isEmpty {
      for s in ipSerials {
        _ = runAdb(binary: adbPath, args: ["disconnect", s], timeoutSec: 4.0)
      }
      invalidateAdbCache()
    }
  }

  private func mapAdbState(_ raw: String) -> String {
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

  private func isIpv4Literal(_ text: String) -> Bool {
    var addr = in_addr()
    return inet_pton(AF_INET, text, &addr) == 1
  }

  private func extractIpv4Prefix24(from subnet: String) -> String {
    let ipOnly = subnet.split(separator: "/").first.map(String.init) ?? subnet
    let parts = ipOnly.split(separator: ".")
    guard parts.count == 4 else { return "" }
    return "\(parts[0]).\(parts[1]).\(parts[2])."
  }

  private func locateAdbBinary() -> String {
    let fm = FileManager.default
    if let envPath = ProcessInfo.processInfo.environment["ADB_PATH"],
       !envPath.isEmpty,
       fm.isExecutableFile(atPath: envPath) {
      return envPath
    }

    let home = fm.homeDirectoryForCurrentUser.path
    let candidates = [
      "\(home)/Library/Android/sdk/platform-tools/adb",
      "/opt/homebrew/bin/adb",
      "/usr/local/bin/adb",
      "\(home)/Android/Sdk/platform-tools/adb",
    ]
    for path in candidates where fm.isExecutableFile(atPath: path) {
      return path
    }
    return ""
  }

  private func invalidateAdbCache() {
    lock.lock()
    lastAdbPollAt = 0
    lock.unlock()
  }

  private func shouldAutoHealAdbOutput(_ output: String) -> Bool {
    return output.localizedCaseInsensitiveContains("No route to host") ||
      output.localizedCaseInsensitiveContains("protocol fault") ||
      output.localizedCaseInsensitiveContains("Connection reset by peer") ||
      output.localizedCaseInsensitiveContains("cannot connect to daemon")
  }

  private func isAdbServerListening() -> Bool {
    let sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
    guard sock >= 0 else { return false }
    defer { close(sock) }

    let flags = fcntl(sock, F_GETFL, 0)
    _ = fcntl(sock, F_SETFL, flags | O_NONBLOCK)

    var addr = sockaddr_in()
    addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    addr.sin_family = sa_family_t(AF_INET)
    addr.sin_port = in_port_t(UInt16(5037).bigEndian)
    addr.sin_addr.s_addr = inet_addr("127.0.0.1")

    let rc = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    if rc == 0 { return true }
    guard errno == EINPROGRESS else { return false }

    var pfd = pollfd(fd: sock, events: Int16(POLLOUT), revents: 0)
    guard poll(&pfd, 1, 80) > 0, (pfd.revents & Int16(POLLOUT)) != 0 else {
      return false
    }
    var soError: Int32 = 0
    var len = socklen_t(MemoryLayout<Int32>.size)
    guard getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 else {
      return false
    }
    return soError == 0
  }

  private func ensureAdbServerRunningLocked(adbPath: String) -> Bool {
    if isAdbServerListening() {
      return true
    }
    // Cold-starting `adb fork-server` on macOS takes ~3.01s before writing ACK to fd 4;
    // a <=3.0s timeout kills the client early and aborts the daemon with SIGPIPE (Broken pipe)!
    _ = runAdb(binary: adbPath, args: ["start-server"], timeoutSec: 12.0)
    return isAdbServerListening()
  }

  private func pollConnectedAdbState(
    adbPath: String,
    force: Bool
  ) -> (devices: [ConnectedAdbRecord], mdnsEndpoints: [BonjourEndpoint]) {
    let now = Date().timeIntervalSince1970
    lock.lock()
    if !force && (now - lastAdbPollAt) < adbPollInterval {
      let cachedDevs = cachedAdbDevices
      let cachedMdns = cachedAdbMdnsEndpoints
      lock.unlock()
      return (cachedDevs, cachedMdns)
    }
    lock.unlock()

    // Non-blocking tryLock during passive polling so UI polling never blocks behind an active pair/connect,
    // and never races with an in-progress `adb start-server`.
    if !force {
      guard adbExecLock.try() else {
        lock.lock()
        let cachedDevs = cachedAdbDevices
        let cachedMdns = cachedAdbMdnsEndpoints
        lock.unlock()
        return (cachedDevs, cachedMdns)
      }
      defer { adbExecLock.unlock() }
      return pollConnectedAdbStateLocked(adbPath: adbPath, force: false)
    }

    adbExecLock.lock()
    defer { adbExecLock.unlock() }
    return pollConnectedAdbStateLocked(adbPath: adbPath, force: true)
  }

  private func pollConnectedAdbStateLocked(
    adbPath: String,
    force: Bool
  ) -> (devices: [ConnectedAdbRecord], mdnsEndpoints: [BonjourEndpoint]) {
    let now = Date().timeIntervalSince1970
    lock.lock()
    if !force && (now - lastAdbPollAt) < adbPollInterval {
      let cachedDevs = cachedAdbDevices
      let cachedMdns = cachedAdbMdnsEndpoints
      lock.unlock()
      return (cachedDevs, cachedMdns)
    }
    lock.unlock()

    guard ensureAdbServerRunningLocked(adbPath: adbPath) else {
      return ([], [])
    }

    let res = runAdb(binary: adbPath, args: ["devices", "-l"], timeoutSec: 6.0)
    var records: [ConnectedAdbRecord] = []
    if !res.timedOut && res.exitCode == 0 {
      for rawLine in res.output.components(separatedBy: .newlines) {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("List of devices") || trimmed.hasPrefix("*") {
          continue
        }
        let cols = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard cols.count >= 2 else { continue }
        let serial = cols[0]
        let state = cols[1]
        var model = ""
        for token in cols.dropFirst(2) where token.hasPrefix("model:") {
          model = String(token.dropFirst("model:".count)).replacingOccurrences(of: "_", with: " ")
        }
        records.append(ConnectedAdbRecord(serial: serial, state: state, modelName: model))
      }
    }

    let mdnsRes = runAdb(binary: adbPath, args: ["mdns", "services"], timeoutSec: 5.0)
    var mdnsList: [BonjourEndpoint] = []
    if !mdnsRes.timedOut && mdnsRes.exitCode == 0 {
      for rawLine in mdnsRes.output.components(separatedBy: .newlines) {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("List of discovered") || trimmed.hasPrefix("*") {
          continue
        }
        let cols = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard cols.count >= 3,
              let kind = kindForServiceType(cols[1]),
              let colonIdx = cols[2].lastIndex(of: ":") else {
          continue
        }
        let ip = String(cols[2][..<colonIdx])
        let port = Int(cols[2][cols[2].index(after: colonIdx)...]) ?? 0
        guard isIpv4Literal(ip), port > 0 else { continue }
        let svcName = cols[0]
        let key = "\(kind.rawValue)|\(svcName)"
        mdnsList.append(
          BonjourEndpoint(
            key: key,
            kind: kind,
            serviceName: svcName,
            hostName: "",
            ipv4List: [ip],
            port: port,
            modelName: "",
            apiLevel: ""
          )
        )
      }
    }

    lock.lock()
    cachedAdbDevices = records
    cachedAdbMdnsEndpoints = mdnsList
    lastAdbPollAt = Date().timeIntervalSince1970
    lock.unlock()
    return (records, mdnsList)
  }

  private func runAdb(
    binary: String,
    args: [String],
    timeoutSec: TimeInterval
  ) -> (exitCode: Int32, output: String, timedOut: Bool) {
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: binary)
    proc.arguments = args

    var env = ProcessInfo.processInfo.environment
    // Force macOS native Bonjour instead of adb's built-in Openscreen mDNS,
    // which fails to bind dynamic bridge100 multicast routes under host TUN.
    env["ADB_MDNS_OPENSCREEN"] = "0"
    proc.environment = env

    let outPipe = Pipe()
    proc.standardOutput = outPipe
    proc.standardError = outPipe

    var collected = Data()
    let dataLock = NSLock()
    outPipe.fileHandleForReading.readabilityHandler = { handle in
      let chunk = handle.availableData
      if !chunk.isEmpty {
        dataLock.lock()
        collected.append(chunk)
        dataLock.unlock()
      }
    }

    let doneSem = DispatchSemaphore(value: 0)
    proc.terminationHandler = { _ in
      doneSem.signal()
    }

    do {
      try proc.run()
    } catch {
      outPipe.fileHandleForReading.readabilityHandler = nil
      return (-1, error.localizedDescription, false)
    }

    let waitRes = doneSem.wait(timeout: .now() + timeoutSec)
    var timedOut = false
    if waitRes == .timedOut {
      timedOut = true
      proc.terminate()
      if doneSem.wait(timeout: .now() + 0.4) == .timedOut && proc.isRunning {
        kill(proc.processIdentifier, SIGKILL)
        _ = doneSem.wait(timeout: .now() + 0.3)
      }
    }

    outPipe.fileHandleForReading.readabilityHandler = nil
    if !timedOut {
      let remaining = outPipe.fileHandleForReading.availableData
      if !remaining.isEmpty {
        dataLock.lock()
        collected.append(remaining)
        dataLock.unlock()
      }
    }
    dataLock.lock()
    let finalData = collected
    dataLock.unlock()

    let text = String(data: finalData, encoding: .utf8) ?? ""
    return (timedOut ? -1 : proc.terminationStatus, text, timedOut)
  }
}
