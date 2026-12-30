import AppKit
import FlutterMacOS
import Foundation

final class TrafficControlAndPcapService {
  private let fileManager = FileManager.default
  private let lock = NSLock()

  private var rulesFileURL: URL {
    let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    let dir = appSupport.appendingPathComponent("TunBridge", isDirectory: true)
    if !fileManager.fileExists(atPath: dir.path) {
      try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    return dir.appendingPathComponent("traffic_rules.json")
  }

  func loadTrafficRules() -> [String: Any] {
    lock.lock()
    defer { lock.unlock() }

    guard let data = try? Data(contentsOf: rulesFileURL),
          let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
      return [
        "clientPolicies": [[String: Any]](),
        "portForwards": [[String: Any]](),
        "customDnsRules": [[String: Any]](),
      ]
    }
    return [
      "clientPolicies": obj["clientPolicies"] as? [[String: Any]] ?? [],
      "portForwards": obj["portForwards"] as? [[String: Any]] ?? [],
      "customDnsRules": obj["customDnsRules"] as? [[String: Any]] ?? [],
    ]
  }

  func saveTrafficRules(_ args: [String: Any]) -> [String: Any] {
    lock.lock()
    var current: [String: Any] = [
      "clientPolicies": [[String: Any]](),
      "portForwards": [[String: Any]](),
      "customDnsRules": [[String: Any]](),
    ]
    if let data = try? Data(contentsOf: rulesFileURL),
       let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
      current["clientPolicies"] = obj["clientPolicies"] as? [[String: Any]] ?? []
      current["portForwards"] = obj["portForwards"] as? [[String: Any]] ?? []
      current["customDnsRules"] = obj["customDnsRules"] as? [[String: Any]] ?? []
    }

    if let cp = args["clientPolicies"] as? [[String: Any]] {
      current["clientPolicies"] = cp
    }
    if let pf = args["portForwards"] as? [[String: Any]] {
      current["portForwards"] = pf
    }
    if let dns = args["customDnsRules"] as? [[String: Any]] {
      current["customDnsRules"] = dns
    }

    if let encoded = try? JSONSerialization.data(withJSONObject: current, options: [.prettyPrinted]) {
      try? encoded.write(to: rulesFileURL, options: .atomic)
    }
    lock.unlock()
    return current
  }

  func exportPcapToDownloads(sourcePath: String) -> [String: Any] {
    let src = sourcePath.isEmpty ? "/tmp/tunbridge-capture.pcap" : sourcePath
    guard fileManager.fileExists(atPath: src),
          let attrs = try? fileManager.attributesOfItem(atPath: src),
          let size = attrs[.size] as? UInt64,
          size > 24 else {
      return [
        "succeeded": false,
        "exportedPath": "",
        "message": "当前没有可导出的有效 PCAP 抓包文件，请先开始抓包",
      ]
    }

    let downloadsDir = fileManager.urls(for: .downloadsDirectory, in: .userDomainMask).first
      ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    let fileName = "TunBridge-Capture-\(formatter.string(from: Date())).pcap"
    let destURL = downloadsDir.appendingPathComponent(fileName)

    do {
      if fileManager.fileExists(atPath: destURL.path) {
        try fileManager.removeItem(at: destURL)
      }
      try fileManager.copyItem(at: URL(fileURLWithPath: src), to: destURL)
      DispatchQueue.main.async {
        NSWorkspace.shared.activateFileViewerSelecting([destURL])
      }
      return [
        "succeeded": true,
        "exportedPath": destURL.path,
        "message": "已导出至 \(destURL.path)（可在 Wireshark 中直接打开分析）",
      ]
    } catch {
      return [
        "succeeded": false,
        "exportedPath": "",
        "message": "导出 PCAP 文件失败: \(error.localizedDescription)",
      ]
    }
  }
}

final class TrafficControlFeatureHandler: FlutterFeatureHandler {
  private let service: TrafficControlAndPcapService

  init(service: TrafficControlAndPcapService) {
    self.service = service
  }

  var channelName: String { TunBridgeChannelName.management }
  var supportedMethods: Set<String> {
    [
      "loadTrafficRules",
      "saveTrafficRules",
      "exportPcapFile",
    ]
  }

  func handle(
    method: String,
    args: [String: Any],
    queue: DispatchQueue,
    result: @escaping FlutterResult
  ) {
    switch method {
    case "loadTrafficRules":
      queue.async { [service] in
        let payload = service.loadTrafficRules()
        DispatchQueue.main.async { result(payload) }
      }
    case "saveTrafficRules":
      queue.async { [service] in
        let payload = service.saveTrafficRules(args)
        DispatchQueue.main.async { result(payload) }
      }
    case "exportPcapFile":
      let src = args["sourcePath"] as? String ?? "/tmp/tunbridge-capture.pcap"
      queue.async { [service] in
        let payload = service.exportPcapToDownloads(sourcePath: src)
        DispatchQueue.main.async { result(payload) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}
