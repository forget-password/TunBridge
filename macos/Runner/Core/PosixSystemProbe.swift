import Darwin
import Foundation

struct RouteTableSnapshot {
  let defaultInterface: String
  let defaultGateway: String
  let splitRouteUtuns: Set<String>
}

struct NatPlistSnapshot {
  let enabled: Bool
  let natType: String
  let primaryDevice: String
  let ssid: String

  func toDictionary() -> [String: Any] {
    return [
      "enabled": enabled,
      "natType": natType,
      "primaryDevice": primaryDevice,
      "ssid": ssid,
    ]
  }
}

enum PosixSystemProbe {
  static let defaultNatPlistPath = "/Library/Preferences/SystemConfiguration/com.apple.nat.plist"

  private static let cacheLock = NSLock()
  private static var cachedHardwareSummary: String = ""
  private static var cachedRoutes: RouteTableSnapshot?
  private static var cachedRoutesAt: TimeInterval = 0
  private static var cachedScopedDns: String = ""
  private static var cachedScopedDnsAt: TimeInterval = 0

  static func readHardwareSummary() -> String {
    cacheLock.lock()
    if !cachedHardwareSummary.isEmpty {
      let val = cachedHardwareSummary
      cacheLock.unlock()
      return val
    }
    cacheLock.unlock()

    let brand = readSysctlString("machdep.cpu.brand_string")
    let model = readSysctlString("hw.model")
    let summary: String
    if !brand.isEmpty && !model.isEmpty {
      summary = "\(brand) (\(model))"
    } else {
      summary = !brand.isEmpty ? brand : model
    }

    cacheLock.lock()
    cachedHardwareSummary = summary
    cacheLock.unlock()
    return summary
  }

  static func readSysctlString(_ name: String) -> String {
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

  static func readSysctlInt(_ name: String) -> Int {
    var val: Int32 = 0
    var size = MemoryLayout<Int32>.size
    guard sysctlbyname(name, &val, &size, nil, 0) == 0 else {
      return 0
    }
    return Int(val)
  }

  static func probeLocalTcpPort(_ port: Int, timeoutMs: Int32 = 100) -> Bool {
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
    let pollRes = poll(&pfd, 1, timeoutMs)
    guard pollRes > 0, (pfd.revents & Int16(POLLOUT)) != 0 else { return false }

    var soError: Int32 = 0
    var len = socklen_t(MemoryLayout<Int32>.size)
    guard getsockopt(sock, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 else {
      return false
    }
    return soError == 0
  }

  static func formatSockaddrIn(_ ptr: UnsafePointer<sockaddr>) -> String {
    var addr = ptr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
    var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
    guard inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
      return ""
    }
    return String(cString: buffer)
  }

  static func ipv4PrefixLength(_ netmaskPtr: UnsafePointer<sockaddr>?) -> Int {
    guard let ptr = netmaskPtr, Int32(ptr.pointee.sa_family) == AF_INET else {
      return 0
    }
    let mask = ptr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
      $0.pointee.sin_addr.s_addr
    }
    return mask.nonzeroBitCount
  }

  static func formatSockaddrIn6(_ ptr: UnsafePointer<sockaddr>) -> String {
    var addr = ptr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
    var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
    guard inet_ntop(AF_INET6, &addr, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else {
      return ""
    }
    return String(cString: buffer)
  }

  static func isIpv4Literal(_ text: String) -> Bool {
    var addr = in_addr()
    return inet_pton(AF_INET, text, &addr) == 1
  }

  static func parseIpv4Routes() -> RouteTableSnapshot {
    let now = Date().timeIntervalSince1970
    cacheLock.lock()
    if let cached = cachedRoutes, (now - cachedRoutesAt) < 2.2 {
      cacheLock.unlock()
      return cached
    }
    cacheLock.unlock()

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
    let snap = RouteTableSnapshot(
      defaultInterface: defaultIf,
      defaultGateway: defaultGw,
      splitRouteUtuns: splitUtuns.isEmpty ? hasHighSplit : splitUtuns
    )
    cacheLock.lock()
    cachedRoutes = snap
    cachedRoutesAt = Date().timeIntervalSince1970
    cacheLock.unlock()
    return snap
  }

  static func readScopedDnsSummary() -> String {
    let now = Date().timeIntervalSince1970
    cacheLock.lock()
    if !cachedScopedDns.isEmpty && (now - cachedScopedDnsAt) < 4.5 {
      let val = cachedScopedDns
      cacheLock.unlock()
      return val
    }
    cacheLock.unlock()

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

    let summary = server.isEmpty ? "系统默认解析" : "Scoped \(scopedIf) -> \(server)"
    cacheLock.lock()
    cachedScopedDns = summary
    cachedScopedDnsAt = Date().timeIntervalSince1970
    cacheLock.unlock()
    return summary
  }

  static func readNatPlist(atPath path: String = defaultNatPlistPath) -> NatPlistSnapshot {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
          let nat = root["NAT"] as? [String: Any] else {
      return NatPlistSnapshot(
        enabled: false,
        natType: "Default",
        primaryDevice: "",
        ssid: "Mac Wi-Fi Hotspot"
      )
    }

    let enabled = ((nat["Enabled"] as? NSNumber)?.intValue ?? 0) != 0
    let natType = nat["NatType"] as? String ?? "Default"
    let primaryIf = (nat["PrimaryInterface"] as? [String: Any])?["Device"] as? String ?? ""
    let ssid = (nat["AirPort"] as? [String: Any])?["NetworkName"] as? String ?? "Mac Wi-Fi Hotspot"

    return NatPlistSnapshot(
      enabled: enabled,
      natType: natType,
      primaryDevice: primaryIf,
      ssid: ssid
    )
  }

  static func runReadOnlyCommand(_ launchPath: String, arguments: [String]) -> String {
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
