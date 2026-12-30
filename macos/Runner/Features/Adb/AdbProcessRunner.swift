import Darwin
import Foundation

final class AdbProcessRunner {
  let execLock = NSLock()
  private let cacheLock = NSLock()
  private var cachedDevices: [ConnectedAdbRecord] = []
  private var cachedMdnsEndpoints: [AdbBonjourEndpoint] = []
  private var lastPollAt: TimeInterval = 0
  private let pollInterval: TimeInterval = 2.5

  func locateAdbBinary() -> String {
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

  func invalidateCache() {
    cacheLock.lock()
    lastPollAt = 0
    cacheLock.unlock()
  }

  func snapshotCachedMdnsEndpoints() -> [AdbBonjourEndpoint] {
    cacheLock.lock()
    defer { cacheLock.unlock() }
    return cachedMdnsEndpoints
  }

  func shouldAutoHealOutput(_ output: String) -> Bool {
    return output.localizedCaseInsensitiveContains("No route to host") ||
      output.localizedCaseInsensitiveContains("protocol fault") ||
      output.localizedCaseInsensitiveContains("Connection reset by peer") ||
      output.localizedCaseInsensitiveContains("cannot connect to daemon")
  }

  func isAdbServerListening() -> Bool {
    return PosixSystemProbe.probeLocalTcpPort(5037, timeoutMs: 80)
  }

  func ensureServerRunningLocked(adbPath: String) -> Bool {
    if isAdbServerListening() {
      return true
    }
    // Cold-starting `adb fork-server` on macOS takes ~3.01s before writing ACK to fd 4;
    // a <=3.0s timeout kills the client early and aborts the daemon with SIGPIPE (Broken pipe).
    _ = runAdb(binary: adbPath, args: ["start-server"], timeoutSec: 12.0)
    return isAdbServerListening()
  }

  func pollConnectedState(
    adbPath: String,
    force: Bool
  ) -> (devices: [ConnectedAdbRecord], mdnsEndpoints: [AdbBonjourEndpoint]) {
    let now = Date().timeIntervalSince1970
    cacheLock.lock()
    if !force && (now - lastPollAt) < pollInterval {
      let devs = cachedDevices
      let mdns = cachedMdnsEndpoints
      cacheLock.unlock()
      return (devs, mdns)
    }
    cacheLock.unlock()

    // Non-blocking tryLock during passive polling so UI polling never blocks behind an active pair/connect,
    // and never races with an in-progress `adb start-server`.
    if !force {
      guard execLock.try() else {
        cacheLock.lock()
        let devs = cachedDevices
        let mdns = cachedMdnsEndpoints
        cacheLock.unlock()
        return (devs, mdns)
      }
      defer { execLock.unlock() }
      return pollConnectedStateLocked(adbPath: adbPath, force: false)
    }

    execLock.lock()
    defer { execLock.unlock() }
    return pollConnectedStateLocked(adbPath: adbPath, force: true)
  }

  func pollConnectedStateLocked(
    adbPath: String,
    force: Bool
  ) -> (devices: [ConnectedAdbRecord], mdnsEndpoints: [AdbBonjourEndpoint]) {
    let now = Date().timeIntervalSince1970
    cacheLock.lock()
    if !force && (now - lastPollAt) < pollInterval {
      let devs = cachedDevices
      let mdns = cachedMdnsEndpoints
      cacheLock.unlock()
      return (devs, mdns)
    }
    cacheLock.unlock()

    guard ensureServerRunningLocked(adbPath: adbPath) else {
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
    var mdnsList: [AdbBonjourEndpoint] = []
    if !mdnsRes.timedOut && mdnsRes.exitCode == 0 {
      for rawLine in mdnsRes.output.components(separatedBy: .newlines) {
        let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("List of discovered") || trimmed.hasPrefix("*") {
          continue
        }
        let cols = trimmed.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard cols.count >= 3,
              let kind = AdbBonjourKind.fromServiceType(cols[1]),
              let colonIdx = cols[2].lastIndex(of: ":") else {
          continue
        }
        let ip = String(cols[2][..<colonIdx])
        let port = Int(cols[2][cols[2].index(after: colonIdx)...]) ?? 0
        guard PosixSystemProbe.isIpv4Literal(ip), port > 0 else { continue }
        let svcName = cols[0]
        let key = "\(kind.rawValue)|\(svcName)"
        mdnsList.append(
          AdbBonjourEndpoint(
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

    cacheLock.lock()
    cachedDevices = records
    cachedMdnsEndpoints = mdnsList
    lastPollAt = Date().timeIntervalSince1970
    cacheLock.unlock()
    return (records, mdnsList)
  }

  func runAdb(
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
