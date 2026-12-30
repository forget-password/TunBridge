import AppKit
import Darwin
import Foundation

final class HelperSocketTransport {
  private let socketPath: String
  private let lock = NSLock()
  private var activeFd: Int32 = -1

  init(socketPath: String) {
    self.socketPath = socketPath
  }

  var isConnected: Bool {
    lock.lock()
    defer { lock.unlock() }
    return activeFd >= 0
  }

  @discardableResult
  func connectPersistent(forceReconnect: Bool) -> Bool {
    if forceReconnect {
      closePersistent()
    } else if isConnected {
      return true
    }

    let fd = Self.connectUnixSocket(path: socketPath)
    guard fd >= 0 else { return false }
    lock.lock()
    activeFd = fd
    lock.unlock()
    return true
  }

  func sendPersistent(_ payload: [String: Any]) -> [String: Any]? {
    lock.lock()
    let fd = activeFd
    lock.unlock()
    guard fd >= 0 else { return nil }
    return Self.sendRaw(fd: fd, payload: payload)
  }

  func sendOneShot(_ payload: [String: Any]) -> [String: Any]? {
    let fd = Self.connectUnixSocket(path: socketPath)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    return Self.sendRaw(fd: fd, payload: payload)
  }

  func closePersistent() {
    lock.lock()
    let fd = activeFd
    activeFd = -1
    lock.unlock()
    if fd >= 0 {
      close(fd)
    }
  }

  static func runWithAdminPrivileges(_ shellCommand: String) -> (Bool, String) {
    let escaped = shellCommand
      .replacingOccurrences(of: "\\", with: "\\\\")
      .replacingOccurrences(of: "\"", with: "\\\"")
    let source = "do shell script \"\(escaped)\" with administrator privileges"
    var errorDict: NSDictionary?
    let script = NSAppleScript(source: source)
    _ = script?.executeAndReturnError(&errorDict)
    if let err = errorDict {
      let msg = err[NSAppleScript.errorMessage] as? String ?? "管理员授权取消"
      return (false, msg)
    }
    return (true, "")
  }

  private static func connectUnixSocket(path: String) -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return -1 }

    var tv = timeval(tv_sec: 5, tv_usec: 0)
    _ = setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
    _ = setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let pathBytes = path.utf8CString
    let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
    guard pathBytes.count <= maxLen else {
      close(fd)
      return -1
    }
    withUnsafeMutablePointer(to: &addr.sun_path) { ptr in
      ptr.withMemoryRebound(to: CChar.self, capacity: maxLen) { dst in
        for i in 0..<pathBytes.count {
          dst[i] = pathBytes[i]
        }
      }
    }

    let rc = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    if rc != 0 {
      close(fd)
      return -1
    }
    return fd
  }

  private static func sendRaw(fd: Int32, payload: [String: Any]) -> [String: Any]? {
    guard var data = try? JSONSerialization.data(withJSONObject: payload, options: []) else {
      return nil
    }
    data.append(0x0A)

    let written = data.withUnsafeBytes { rawBuf -> Int in
      guard let base = rawBuf.baseAddress else { return -1 }
      return send(fd, base, data.count, 0)
    }
    guard written == data.count else { return nil }

    var lineData = Data()
    var byteBuf = [UInt8](repeating: 0, count: 1024)
    while true {
      let n = recv(fd, &byteBuf, byteBuf.count, 0)
      if n <= 0 { break }
      lineData.append(byteBuf, count: n)
      if let nlIdx = lineData.firstIndex(of: 0x0A) {
        lineData = lineData.subdata(in: 0..<nlIdx)
        break
      }
    }
    guard !lineData.isEmpty,
          let obj = try? JSONSerialization.jsonObject(with: lineData, options: []) as? [String: Any] else {
      return nil
    }
    return obj
  }
}
