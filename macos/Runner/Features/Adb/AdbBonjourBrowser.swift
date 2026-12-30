import Darwin
import Foundation

final class AdbBonjourBrowser: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
  private let lock = NSLock()
  private var connectBrowser: NetServiceBrowser?
  private var pairingBrowser: NetServiceBrowser?
  private var legacyBrowser: NetServiceBrowser?
  private var activeServices: [String: NetService] = [:]
  private var resolvedEndpoints: [String: AdbBonjourEndpoint] = [:]

  override init() {
    super.init()
    restartOnMain()
  }

  func snapshotEndpoints() -> [String: AdbBonjourEndpoint] {
    lock.lock()
    defer { lock.unlock() }
    return resolvedEndpoints
  }

  func restartOnMain() {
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
      cb.searchForServices(ofType: AdbBonjourKind.tlsConnect.rawValue, inDomain: "local.")
      self.connectBrowser = cb

      let pb = NetServiceBrowser()
      pb.delegate = self
      pb.includesPeerToPeer = true
      pb.searchForServices(ofType: AdbBonjourKind.tlsPairing.rawValue, inDomain: "local.")
      self.pairingBrowser = pb

      let lb = NetServiceBrowser()
      lb.delegate = self
      lb.includesPeerToPeer = true
      lb.searchForServices(ofType: AdbBonjourKind.legacyTcp.rawValue, inDomain: "local.")
      self.legacyBrowser = lb
    }

    if Thread.isMainThread {
      work()
    } else {
      DispatchQueue.main.async(execute: work)
    }
  }

  func netServiceBrowser(
    _ browser: NetServiceBrowser,
    didFind service: NetService,
    moreComing: Bool
  ) {
    guard let kind = AdbBonjourKind.fromServiceType(service.type) else { return }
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
    guard let kind = AdbBonjourKind.fromServiceType(service.type) else { return }
    let key = "\(kind.rawValue)|\(service.name)"
    lock.lock()
    activeServices.removeValue(forKey: key)
    resolvedEndpoints.removeValue(forKey: key)
    lock.unlock()
  }

  func netServiceDidResolveAddress(_ sender: NetService) {
    guard let kind = AdbBonjourKind.fromServiceType(sender.type), sender.port > 0 else { return }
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

    let endpoint = AdbBonjourEndpoint(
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
}
