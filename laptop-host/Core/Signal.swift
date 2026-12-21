import Foundation
import Network

struct HostPair: Codable {
  let host: String
  let ip: String
  let token: String
  let display: String
}
// Use the paired Mac's known tailnet address for TCP and its DNS name for TLS
// verification. No reverse proxy, alternate trust policy, redirect or cookie jar.
final class TrialRoute {
  private let address: IPv4Address
  private let name: String
  private let port: NWEndpoint.Port
  init(_ config: HostPair, port: UInt16) throws {
    guard let a = IPv4Address(config.ip), a.rawValue.first == 100,
      (64...127).contains(a.rawValue[1])
    else { throw LinkError.denied }
    address = a
    name = config.host
    self.port = NWEndpoint.Port(rawValue: port)!
  }
  #if DEBUG
    private let timing = NSLock()
    private var interval: (Double, Double) = (0, 0)
    var clockSample: (Double, Double) { timing.withLock { interval } }
  #endif
  func request(_ request: URLRequest) async throws -> (Int, Data) {
    let tls = NWProtocolTLS.Options()
    sec_protocol_options_set_tls_server_name(tls.securityProtocolOptions, name)
    let socket = NWConnection(
      host: .ipv4(address), port: port, using: NWParameters(tls: tls, tcp: NWProtocolTCP.Options()))
    let queue = DispatchQueue(label: "trial.signal")
    guard let url = request.url, url.host == name, url.port == Int(port.rawValue) else {
      throw LinkError.denied
    }
    var header =
      "\(request.httpMethod ?? "GET") \(url.path(percentEncoded:true)) HTTP/1.1\r\nHost: \(name):\(port.rawValue)\r\nConnection: close\r\n"
    for (key, value) in request.allHTTPHeaderFields ?? [:] { header += "\(key): \(value)\r\n" }
    let body = request.httpBody ?? Data()
    header += "Content-Length: \(body.count)\r\n\r\n"
    let payload = Data(header.utf8) + body
    let reply = AsyncThrowingStream<Data, Error> { out in
      func read() {
        socket.receive(minimumIncompleteLength: 1, maximumLength: 65536) { bytes, _, done, error in
          #if DEBUG
            self.timing.withLock {
              if self.interval.1 == 0 { self.interval.1 = ProcessInfo.processInfo.systemUptime }
            }
          #endif
          if let bytes { out.yield(bytes) }
          if let error { out.finish(throwing: error) } else if done { out.finish() } else { read() }
        }
      }
      socket.stateUpdateHandler = { state in
        switch state {
        case .failed(let e), .waiting(let e): out.finish(throwing: e)
        case .ready:
          #if DEBUG
            self.timing.withLock { self.interval.0 = ProcessInfo.processInfo.systemUptime }
          #endif
          socket.send(
            content: payload,
            completion: .contentProcessed { error in
              if let error { out.finish(throwing: error) } else { read() }
            })
        default: break
        }
      }
      socket.start(queue: queue)
      queue.asyncAfter(deadline: .now() + 10) { out.finish(throwing: LinkError.timedOut) }
    }
    defer { socket.cancel() }
    var bytes = Data()
    for try await chunk in reply {
      bytes += chunk
      guard bytes.count < (url.path == "/v1/tool" ? DesktopTool.envelope : 256 * 1024) else {
        throw LinkError.negotiation
      }
    }
    guard let separator = bytes.range(of: Data("\r\n\r\n".utf8)) else {
      throw LinkError.negotiation
    }
    let meta = String(decoding: bytes[..<separator.lowerBound], as: UTF8.self).lowercased()
    guard let word = meta.split(separator: " ").dropFirst().first, let code = Int(word) else {
      throw LinkError.negotiation
    }
    var content = bytes[separator.upperBound...]
    if meta.contains("transfer-encoding: chunked") {
      var result = Data()
      while let line = content.range(of: Data("\r\n".utf8)) {
        guard let n = Int(String(decoding: content[..<line.lowerBound], as: UTF8.self), radix: 16),
          n >= 0
        else { throw LinkError.negotiation }
        if n == 0 { return (code, result) }
        content = content[line.upperBound...]
        guard n <= content.count - 2 else { throw LinkError.negotiation }
        result += content.prefix(n)
        content = content.dropFirst(n + 2)
      }
      throw LinkError.negotiation
    }
    return (code, Data(content))
  }
}

// Tools use a separate short HTTPS request so transfers don't queue behind input.
struct DesktopTool: Codable {
  static let limit = 4 * 1024 * 1024
  static let envelope = 6 * 1024 * 1024
  var action: String
  var name = ""
  var data: Data?
  var apps: [String: Data]?
  var dock: [DockApp]?
  var detail = ""
  func encoded() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    let bytes = try encoder.encode(self)
    guard bytes.count < Self.envelope else { throw LinkError.denied }
    return bytes
  }
  static func validName(_ name: String) -> Bool {
    !name.isEmpty && !name.hasPrefix(".") && name.utf8.count <= 180 && !name.contains("/")
      && !name.contains(":") && !name.contains("\\")
      && !name.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
  }
}

// A standalone request, independent of the desktop's SDP and session ticket.
struct BackgroundTyping: Codable {
  let id: UUID
  let issued: Date
  let text: String
  var readReply: Bool? = nil
}

struct MonitorOptions: Codable {
  struct Mode: Codable, Identifiable {
    let id: String
    let label: String
  }
  let current: Mode
  let modes: [Mode]
  let canRestore: Bool
  var supportsDesktop: Bool?
  var phoneDesktop: Bool?
}

struct DockApp: Codable, Identifiable, Equatable {
  let id: String
  let name: String
  let role: String
  let running: Bool
  let bundle: String?
  static let batchSize = 12
  var separator: Bool { role == "AXSeparatorDockItem" }
  var spacer: Bool { role == "AXSpacerDockItem" || role == "AXSmallSpacerDockItem" }
}

// IDs live only for the duration of one open Dock menu.
struct DockCommand: Codable {
  let id: UUID
  let title: String
  let enabled: Bool
  let marked: Bool
  let children: [DockCommand]
}
