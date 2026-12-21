import CryptoKit
import Foundation

@main enum ControlPairTests {
  static func main() throws {
    var receipts = TypingReceipts()
    let now = Date(), request = UUID()
    precondition(receipts.accept(id: request, issued: now, now: now))
    precondition(!receipts.accept(id: request, issued: now, now: now))
    precondition(!receipts.accept(id: UUID(), issued: now.addingTimeInterval(-31), now: now))
    precondition(!receipts.accept(id: UUID(), issued: now.addingTimeInterval(31), now: now))
    print("Typing receipts, duplicate suppression and expiry passed")
    let file = URL.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let secret = Data(String(repeating: "a", count: 64).utf8)
    let phone = String(repeating: "b", count: 64)
    let other = String(repeating: "c", count: 64)
    let verifier = Data(SHA256.hash(data: secret + Data(phone.utf8)))
    let pair = ControlPair(verifier: verifier)
    func check() throws {
      guard let saved = ControlPair.load(at: file) else { fatalError() }
      let client = ControlPair.authenticate(phone, secret: secret, pair: saved)
      precondition(client == .phone && saved.allows(client) && !saved.allows(nil))
      let lab = ControlPair.authenticate(
        String(decoding: secret, as: UTF8.self), secret: secret, pair: saved)
      precondition(lab == .lab && !saved.allows(lab))
      precondition(ControlPair.authenticate(other, secret: secret, pair: saved) == nil)
      precondition(ControlPair.authenticate(phone, secret: Data(other.utf8), pair: saved) == nil)
      precondition(ControlPair.authenticate(phone, secret: secret, pair: nil) == nil)
    }
    try pair.save(to: file)
    try check()
    for oldValue in [false, true] {
      try JSONSerialization.data(withJSONObject: ["verifier": verifier.base64EncodedString(),
        "remember": oldValue, "includeTools": false]).write(to: file)
      try check()
    }
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let extra = folder.appending(path: "phones")
    try FileManager.default.createDirectory(at: extra, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let primary = folder.appending(path: "control-pair.json")
    try pair.save(to: primary)
    let second = ControlPair(
      verifier: Data(SHA256.hash(data: secret + Data(other.utf8))))
    try second.save(to: extra.appending(path: "Work.json"))
    var book = PhoneDirectory(base: primary)
    precondition(book.identify(phone, secret: secret)?.1 == "iPhone")
    precondition(book.identify(other, secret: secret)?.1 == "Work")
    precondition(book.identify(String(decoding: secret, as: UTF8.self), secret: secret)?.0 == .lab)
    precondition(!PhoneDirectory.valid("../other") && !PhoneDirectory.valid("iphone"))
    try book.update("Work", pair: nil)
    precondition(book.identify(other, secret: secret) == nil)
    precondition(PhoneDirectory(base: primary).phones.count == 1)
    precondition(book.identify(phone, secret: secret)?.1 == "iPhone")
    var invite = PairingInvite(host: "mac.test.ts.net", ip: "100.64.0.1")
    precondition(invite.code.count == 6 && invite.code.allSatisfy { $0.isNumber })
    let code = invite.code
    var expired = invite
    precondition(!expired.consume(code, now: expired.deadline))
    var limited = invite
    for _ in 0..<5 { precondition(!limited.consume("wrong!")) }
    precondition(!limited.consume(code))
    precondition(invite.consume(code))
    precondition(!invite.consume(code))
    let enrolled = try book.enroll(secret: secret)
    precondition(enrolled.token.count == 64)
    precondition(book.identify(enrolled.token, secret: secret)?.1 == enrolled.name)
    var reopened = PhoneDirectory(base: primary)
    precondition(reopened.identify(enrolled.token, secret: secret)?.1 == enrolled.name)
    try reopened.update(enrolled.name, pair: nil)
    precondition(reopened.identify(enrolled.token, secret: secret) == nil)
    precondition(reopened.identify(phone, secret: secret)?.1 == "iPhone")
    print("One-time code, timeout, attempt limit, enrollment and independent revocation passed")
    print("Automatic paired control, legacy pairings, revoke, lab isolation, invalid credentials and key rotation passed")
  }
}
