import FlutterMacOS
import Foundation

final class AdbWirelessService {
  private let bonjourBrowser = AdbBonjourBrowser()
  private let runner = AdbProcessRunner()

  func inspectStatus(hotspotSubnet: String) -> [String: Any] {
    let adbPath = runner.locateAdbBinary()
    let hotspotPrefix = AdbDeviceMerger.extractIpv4Prefix24(from: hotspotSubnet)

    var adbRecords: [ConnectedAdbRecord]
    let mdnsFromAdb: [AdbBonjourEndpoint]
    if !adbPath.isEmpty {
      let polled = runner.pollConnectedState(adbPath: adbPath, force: false)
      adbRecords = polled.devices
      mdnsFromAdb = polled.mdnsEndpoints
    } else {
      adbRecords = []
      mdnsFromAdb = []
    }

    var endpointMap = bonjourBrowser.snapshotEndpoints()
    for ep in mdnsFromAdb where endpointMap[ep.key] == nil {
      endpointMap[ep.key] = ep
    }
    let endpoints = Array(endpointMap.values)

    if !adbPath.isEmpty {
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
            _ = runner.runAdb(binary: adbPath, args: ["disconnect", rec.serial], timeoutSec: 3.0)
          }
          didDeduplicate = true
        }
      }
      if didDeduplicate {
        runner.invalidateCache()
        adbRecords = runner.pollConnectedState(adbPath: adbPath, force: true).devices
      }
    }

    let mergedDevices = AdbDeviceMerger.mergeDevices(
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
    let adbPath = runner.locateAdbBinary()
    guard !adbPath.isEmpty else {
      return [
        "succeeded": false,
        "message": "未找到本机 adb 可执行文件，请先安装 Android SDK Platform-Tools",
      ]
    }

    let target = "\(trimmedHost):\(port)"
    runner.execLock.lock()
    defer { runner.execLock.unlock() }

    _ = runner.ensureServerRunningLocked(adbPath: adbPath)
    if let existingSerial = findConnectedSerialLocked(adbPath: adbPath, host: trimmedHost) {
      return [
        "succeeded": true,
        "message": "设备已处于连接状态 (\(existingSerial))",
      ]
    }

    var res = runner.runAdb(binary: adbPath, args: ["connect", target], timeoutSec: 10.0)

    var healedDaemon = false
    if runner.shouldAutoHealOutput(res.output) {
      _ = runner.runAdb(binary: adbPath, args: ["kill-server"], timeoutSec: 5.0)
      _ = runner.runAdb(binary: adbPath, args: ["start-server"], timeoutSec: 12.0)
      healedDaemon = true

      for _ in 0..<4 {
        Thread.sleep(forTimeInterval: 0.4)
        if let autoSerial = findConnectedSerialLocked(adbPath: adbPath, host: trimmedHost) {
          return [
            "succeeded": true,
            "message": "[已自动重启旧 ADB 守护进程并刷新权限] 已自动连接 \(autoSerial)",
          ]
        }
      }

      res = runner.runAdb(binary: adbPath, args: ["connect", target], timeoutSec: 10.0)
    }

    runner.invalidateCache()
    let connectedSerialAfter = findConnectedSerialLocked(adbPath: adbPath, host: trimmedHost)
    let lower = res.output.lowercased()
    let ok = connectedSerialAfter != nil ||
      (!res.timedOut &&
        (lower.contains("connected to") || lower.contains("already connected to")) &&
        !lower.contains("cannot connect") &&
        !lower.contains("failed to connect"))

    deduplicateTransportsLocked(adbPath: adbPath, host: trimmedHost)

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
    let adbPath = runner.locateAdbBinary()
    guard !adbPath.isEmpty else {
      return [
        "succeeded": false,
        "message": "未找到本机 adb 可执行文件，请先安装 Android SDK Platform-Tools",
      ]
    }

    let pairTarget = "\(trimmedHost):\(pairingPort)"
    runner.execLock.lock()
    defer { runner.execLock.unlock() }

    _ = runner.ensureServerRunningLocked(adbPath: adbPath)
    var pairRes = runner.runAdb(
      binary: adbPath,
      args: ["pair", pairTarget, trimmedCode],
      timeoutSec: 15.0
    )

    var healedDaemon = false
    if runner.shouldAutoHealOutput(pairRes.output) {
      _ = runner.runAdb(binary: adbPath, args: ["kill-server"], timeoutSec: 5.0)
      _ = runner.runAdb(binary: adbPath, args: ["start-server"], timeoutSec: 12.0)
      pairRes = runner.runAdb(
        binary: adbPath,
        args: ["pair", pairTarget, trimmedCode],
        timeoutSec: 15.0
      )
      healedDaemon = true
    }

    runner.invalidateCache()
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

    var effectiveConnectPort = connectPort
    if effectiveConnectPort <= 0 {
      for ep in bonjourBrowser.snapshotEndpoints().values
      where ep.kind == .tlsConnect && ep.ipv4List.contains(trimmedHost) && ep.port > 0 {
        effectiveConnectPort = ep.port
        break
      }
    }

    for _ in 0..<4 {
      Thread.sleep(forTimeInterval: 0.35)
      if let autoSerial = findConnectedSerialLocked(adbPath: adbPath, host: trimmedHost) {
        return [
          "succeeded": true,
          "message": "\(healNote)配对成功，已自动连接 \(autoSerial)",
        ]
      }
    }

    if effectiveConnectPort > 0 {
      let connTarget = "\(trimmedHost):\(effectiveConnectPort)"
      let connRes = runner.runAdb(binary: adbPath, args: ["connect", connTarget], timeoutSec: 8.0)
      runner.invalidateCache()
      deduplicateTransportsLocked(adbPath: adbPath, host: trimmedHost)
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
    let adbPath = runner.locateAdbBinary()
    guard !adbPath.isEmpty else {
      return [
        "succeeded": false,
        "message": "未找到本机 adb 可执行文件",
      ]
    }

    runner.execLock.lock()
    defer { runner.execLock.unlock() }
    _ = runner.ensureServerRunningLocked(adbPath: adbPath)

    if target.isEmpty {
      let res = runner.runAdb(binary: adbPath, args: ["disconnect"], timeoutSec: 5.0)
      runner.invalidateCache()
      let msg = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
      return [
        "succeeded": !res.timedOut && res.exitCode == 0,
        "message": msg.isEmpty ? "已断开所有无线 ADB 连接" : msg,
      ]
    }

    let serialsToDisconnect = findAllSerialsForTargetLocked(adbPath: adbPath, target: target)
    var outputs: [String] = []
    var allOk = true
    for serial in serialsToDisconnect {
      let res = runner.runAdb(binary: adbPath, args: ["disconnect", serial], timeoutSec: 5.0)
      if res.timedOut || res.exitCode != 0 {
        allOk = false
      }
      let out = res.output.trimmingCharacters(in: .whitespacesAndNewlines)
      if !out.isEmpty {
        outputs.append(out)
      }
    }
    runner.invalidateCache()
    let combined = outputs.joined(separator: " / ")
    return [
      "succeeded": allOk,
      "message": combined.isEmpty ? "已断开 \(target)" : combined,
    ]
  }

  func restartServerAndRefresh() -> [String: Any] {
    bonjourBrowser.restartOnMain()
    let adbPath = runner.locateAdbBinary()
    guard !adbPath.isEmpty else {
      return [
        "succeeded": false,
        "message": "已刷新 Bonjour 扫描，但本机未找到 adb 可执行文件",
      ]
    }
    runner.execLock.lock()
    defer { runner.execLock.unlock() }

    _ = runner.runAdb(binary: adbPath, args: ["kill-server"], timeoutSec: 5.0)
    let startRes = runner.runAdb(binary: adbPath, args: ["start-server"], timeoutSec: 12.0)
    runner.invalidateCache()
    _ = runner.pollConnectedStateLocked(adbPath: adbPath, force: true)
    let ok = !startRes.timedOut && (startRes.exitCode == 0 || runner.isAdbServerListening())
    return [
      "succeeded": ok,
      "message": ok
        ? "已使用原生 Bonjour 模式 (ADB_MDNS_OPENSCREEN=0) 重启 ADB 服务并重新扫描热点设备"
        : "重启 ADB 服务异常: \(startRes.output.trimmingCharacters(in: .whitespacesAndNewlines))",
    ]
  }

  // MARK: - Transport Matching & Deduplication

  private func serviceNamesForHost(_ host: String) -> Set<String> {
    var names: Set<String> = []
    for ep in bonjourBrowser.snapshotEndpoints().values
    where ep.kind == .tlsConnect && ep.ipv4List.contains(host) && !ep.serviceName.isEmpty {
      names.insert(ep.serviceName)
    }
    for ep in runner.snapshotCachedMdnsEndpoints()
    where ep.kind == .tlsConnect && ep.ipv4List.contains(host) && !ep.serviceName.isEmpty {
      names.insert(ep.serviceName)
    }
    return names
  }

  private func findConnectedSerialLocked(adbPath: String, host: String) -> String? {
    let polled = runner.pollConnectedStateLocked(adbPath: adbPath, force: true)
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

  private func findAllSerialsForTargetLocked(adbPath: String, target: String) -> [String] {
    let polled = runner.pollConnectedStateLocked(adbPath: adbPath, force: true)
    var host = target
    if let colonIdx = target.lastIndex(of: ":") {
      let candidate = String(target[..<colonIdx])
      if PosixSystemProbe.isIpv4Literal(candidate) {
        host = candidate
      }
    }
    let allKnown = Array(bonjourBrowser.snapshotEndpoints().values) + runner.snapshotCachedMdnsEndpoints()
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

  private func deduplicateTransportsLocked(adbPath: String, host: String) {
    let polled = runner.pollConnectedStateLocked(adbPath: adbPath, force: true)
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
        _ = runner.runAdb(binary: adbPath, args: ["disconnect", s], timeoutSec: 4.0)
      }
      runner.invalidateCache()
    }
  }
}

final class AdbFeatureHandler: FlutterFeatureHandler {
  private let service: AdbWirelessService

  init(service: AdbWirelessService) {
    self.service = service
  }

  var channelName: String { TunBridgeChannelName.management }
  var supportedMethods: Set<String> {
    [
      "inspectAdbStatus",
      "adbConnect",
      "adbPair",
      "adbDisconnect",
      "adbRestartServer",
    ]
  }

  func handle(
    method: String,
    args: [String: Any],
    queue: DispatchQueue,
    result: @escaping FlutterResult
  ) {
    switch method {
    case "inspectAdbStatus":
      let hotspotSubnet = args["hotspotSubnet"] as? String ?? "192.168.2.0/24"
      queue.async { [service] in
        let st = service.inspectStatus(hotspotSubnet: hotspotSubnet)
        DispatchQueue.main.async { result(st) }
      }
    case "adbConnect":
      let host = args["host"] as? String ?? ""
      let port = args["port"] as? Int ?? 0
      queue.async { [service] in
        let res = service.connectDevice(host: host, port: port)
        DispatchQueue.main.async { result(res) }
      }
    case "adbPair":
      let host = args["host"] as? String ?? ""
      let pairingPort = args["pairingPort"] as? Int ?? 0
      let pairingCode = args["pairingCode"] as? String ?? ""
      let connectPort = args["connectPort"] as? Int ?? 0
      queue.async { [service] in
        let res = service.pairDevice(
          host: host,
          pairingPort: pairingPort,
          pairingCode: pairingCode,
          connectPort: connectPort
        )
        DispatchQueue.main.async { result(res) }
      }
    case "adbDisconnect":
      let endpoint = args["endpoint"] as? String ?? ""
      queue.async { [service] in
        let res = service.disconnectDevice(endpoint: endpoint)
        DispatchQueue.main.async { result(res) }
      }
    case "adbRestartServer":
      queue.async { [service] in
        let res = service.restartServerAndRefresh()
        DispatchQueue.main.async { result(res) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
