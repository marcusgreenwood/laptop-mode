import CryptoKit
import Foundation

// A valid phone pairing grants control. Legacy preference fields are ignored.
struct ControlPair: Codable {
  let verifier: Data

  static func load(at url: URL) -> Self? {
    guard let bytes = try? Data(contentsOf: url),
      let pair = try? JSONDecoder().decode(Self.self, from: bytes),
      pair.verifier.count == 32
    else { return nil }
    return pair
  }

  func save(to url: URL) throws {
    try JSONEncoder().encode(self).write(to: url, options: .atomic)
  }

  enum Client { case lab, phone }
  static func authenticate(_ bearer: String, secret: Data, pair: Self?) -> Client? {
    let token = Data(bearer.utf8)
    guard token.count == 64 else { return nil }
    if SHA256.hash(data: token) == SHA256.hash(data: secret) { return .lab }
    guard let pair, SHA256.hash(data: secret + token) == pair.verifier else { return nil }
    return .phone
  }

  func allows(_ client: Client?) -> Bool { client == .phone }
}

struct PhoneDirectory {
  let base: URL
  private(set) var phones = [String: ControlPair]()
  init(base: URL) {
    self.base = base
    phones["iPhone"] = ControlPair.load(at: base)
    let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    for file in names where file.hasSuffix(".json") {
      let name = String(file.dropLast(5))
      guard Self.valid(name) else { continue }
      phones[name] = ControlPair.load(at: folder.appendingPathComponent(file))
    }
  }
  static func valid(_ name: String) -> Bool {
    name.lowercased() != "iphone"
      && name.range(of: "^[A-Za-z0-9_-]{1,32}$", options: .regularExpression) != nil
  }
  private var folder: URL { base.deletingLastPathComponent().appendingPathComponent("phones") }
  private func path(_ name: String) -> URL {
    name == "iPhone" ? base : folder.appendingPathComponent(name + ".json")
  }
  mutating func update(_ name: String, pair: ControlPair?) throws {
    guard let current = phones[name], ControlPair.load(at: path(name))?.verifier == current.verifier
    else {
      throw CocoaError(.fileReadUnknown)
    }
    if let pair {
      try pair.save(to: path(name))
    } else {
      try FileManager.default.removeItem(at: path(name))
    }
    phones[name] = pair
  }
  func identify(_ bearer: String, secret: Data) -> (ControlPair.Client, String?)? {
    if ControlPair.authenticate(bearer, secret: secret, pair: nil) == .lab { return (.lab, nil) }
    for (name, pair) in phones
    where ControlPair.authenticate(bearer, secret: secret, pair: pair) == .phone {
      return (.phone, name)
    }
    return nil
  }
}

// Reject stale and repeated requests, including a duplicate while Return is pending.
struct TypingReceipts {
  private var recent = [UUID: Date]()

  mutating func accept(id: UUID, issued: Date, now: Date = Date()) -> Bool {
    guard abs(now.timeIntervalSince(issued)) <= 30 else { return false }
    recent = recent.filter { $0.value >= now }
    guard recent[id] == nil, recent.count < 256 else { return false }
    recent[id] = issued.addingTimeInterval(30)
    return true
  }
}

struct PairingInvite {
  let code = String(format: "%06d", Int.random(in: 0..<1_000_000))
  let host: String
  let ip: String
  let deadline: ContinuousClock.Instant
  private(set) var remaining = 5

  init(host: String, ip: String, now: ContinuousClock.Instant = .now) {
    self.host = host
    self.ip = ip
    deadline = now + .seconds(120)
  }

  mutating func consume(_ input: String, now: ContinuousClock.Instant = .now) -> Bool {
    guard now < deadline, remaining > 0 else { return false }
    remaining -= 1
    guard input == code else { return false }
    remaining = 0
    return true
  }
}

extension PhoneDirectory {
  mutating func enroll(secret: Data) throws -> (name: String, token: String) {
    let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    let pair = ControlPair(verifier: Data(SHA256.hash(data: secret + Data(token.utf8))))
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                           attributes: [.posixPermissions: 0o700])
    let name = "iPhone-" + UUID().uuidString.prefix(8)
    let url = path(name)
    try JSONEncoder().encode(pair).write(to: url, options: .withoutOverwriting)
    phones[name] = pair
    return (name, token)
  }
}
