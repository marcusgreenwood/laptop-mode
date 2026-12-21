import AppKit
import CryptoKit

// Only visible, newly appearing Notification Center banners qualify. Never open
// Notification Center, read its database, or persist notification contents.
struct BannerScanner {
  private var previous: Set<Int>?
  private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else {
      return nil
    }
    return value
  }
  private func strings(_ element: AXUIElement, depth: Int, budget: inout Int) -> [String] {
    guard depth < 10, budget > 0 else { return [] }
    budget -= 1
    if attribute(element, kAXRoleAttribute) as? String == kAXStaticTextRole,
      let value = attribute(element, kAXValueAttribute) as? String, !value.isEmpty
    {
      return [String(value.prefix(160))]
    }
    let children = attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    return children.prefix(20).flatMap { strings($0, depth: depth + 1, budget: &budget) }
  }
  mutating func newBanners(previews: Bool) -> [String] {
    guard
      let pid = NSRunningApplication.runningApplications(
        withBundleIdentifier: "com.apple.notificationcenterui"
      ).first?.processIdentifier,
      let windows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return [] }
    var ids = Set<Int>()
    var result = [String]()
    let screen = CGDisplayBounds(CGMainDisplayID())
    for w in windows where w[kCGWindowOwnerPID as String] as? pid_t == pid {
      guard let id = w[kCGWindowNumber as String] as? Int,
        let bounds = w[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: bounds),
        (245...510).contains(rect.width), (45...210).contains(rect.height),
        rect.minY >= screen.minY, rect.minY < screen.minY + 340,
        abs(screen.maxX - rect.maxX) < 85
      else { continue }
      ids.insert(id)
      guard let previous, !previous.contains(id) else { continue }
      var text = "New notification on your Mac"
      if previews && AXIsProcessTrusted() {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        for window in attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? [] {
          guard let pos = attribute(window, kAXPositionAttribute),
            CFGetTypeID(pos) == AXValueGetTypeID()
          else { continue }
          var point = CGPoint.zero
          guard AXValueGetValue(pos as! AXValue, .cgPoint, &point),
            hypot(rect.minX - point.x, rect.minY - point.y) < 20
          else { continue }
          var budget = 45
          let lines = strings(window, depth: 0, budget: &budget).prefix(3)
          if !lines.isEmpty { text = String(lines.joined(separator: " · ").prefix(240)) }
          break
        }
      }
      result.append(text)
    }
    previous = ids
    return result
  }
}

@MainActor final class BannerRelay {
  private var watch: Task<Void, Never>?
  private var recipient: String?
  private var previews = false
  weak var peer: Peer?
  var enabled = false {
    didSet {
      if !enabled { recipient = nil }
      refresh()
    }
  }
  var deliverStatus: (String) -> Void = { _ in }
  func request(_ value: String, from source: Peer) {
    switch value {
    case "alerts-off":
      previews = false
      recipient = nil
    case "alerts-on": previews = true
    case "push-off": recipient = nil
    default:
      guard value.hasPrefix("push:"), enabled, previews else { return }
      let token = String(value.dropFirst(5))
      guard (32...512).contains(token.count), token.allSatisfy({ $0.isHexDigit }),
        ApplePush.configured
      else {
        source.send(Data("push-unavailable".utf8))
        return
      }
      recipient = token
      source.send(Data("push-ready".utf8))
    }
    peer = source
    refresh()
  }
  func detach() {
    peer = nil
    previews = false
    refresh()
  }
  private func refresh() {
    watch?.cancel()
    if previews { peer?.send(Data((enabled ? "alerts-ready" : "alerts-blocked").utf8)) }
    guard enabled, previews || recipient != nil else { return }
    watch = Task { [weak self] in
      var scanner = BannerScanner()
      while !Task.isCancelled {
        guard let self else { return }
        let show = previews && peer != nil
        let scan = await Task.detached(priority: .utility) { [scanner] in
          var state = scanner
          let alerts = state.newBanners(previews: show)
          return (state, alerts)
        }.value
        guard !Task.isCancelled else { return }
        scanner = scan.0
        for text in scan.1 {
          if show, peer?.send(Data(("banner:" + text).utf8)) == true { continue }
          if let recipient {
            let message = await ApplePush.send(to: recipient)
            self.deliverStatus(message)
          }
        }
        try? await Task.sleep(for: .milliseconds(900))
      }
    }
  }
}

// Development APNs only. No Mac notification details leave the tailnet.
enum ApplePush {
  static let folder = URL.applicationSupportDirectory.appending(path: "LaptopHost")
  static var configured: Bool {
    FileManager.default.fileExists(atPath: folder.appending(path: "push.json").path)
  }
  private struct Config: Decodable { let teamID, keyID: String }
  private static func encode(_ bytes: Data) -> String {
    bytes.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(
      of: "/", with: "_"
    ).replacingOccurrences(of: "=", with: "")
  }
  private static var cached: (String, Date)?
  @MainActor private static func bearer() throws -> String {
    if let cached, Date.now.timeIntervalSince(cached.1) < 2700 { return cached.0 }
    let config = try JSONDecoder().decode(
      Config.self, from: Data(contentsOf: folder.appending(path: "push.json")))
    let key = try P256.Signing.PrivateKey(
      pemRepresentation: String(contentsOf: folder.appending(path: "AuthKey.p8"), encoding: .utf8))
    let header = try JSONSerialization.data(withJSONObject: ["alg": "ES256", "kid": config.keyID])
    let claims = try JSONSerialization.data(withJSONObject: [
      "iss": config.teamID, "iat": Int(Date.now.timeIntervalSince1970),
    ])
    let input = encode(header) + "." + encode(claims)
    let jwt = input + "." + encode(try key.signature(for: Data(input.utf8)).rawRepresentation)
    cached = (jwt, .now)
    return jwt
  }
  @MainActor static func send(to token: String) async -> String {
    do {
      var request = URLRequest(
        url: URL(string: "https://api.sandbox.push.apple.com/3/device/" + token)!,
        timeoutInterval: 10)
      request.httpMethod = "POST"
      request.setValue("bearer " + (try bearer()), forHTTPHeaderField: "authorization")
      request.setValue("local.tailremote.Duo", forHTTPHeaderField: "apns-topic")
      request.setValue("alert", forHTTPHeaderField: "apns-push-type")
      request.setValue("0", forHTTPHeaderField: "apns-expiration")
      request.httpBody = Data(
        #"{"aps":{"alert":{"title":"Laptop Mode","body":"New notification on your Mac"},"sound":"default"}}"#
          .utf8)
      let (_, response) = try await URLSession.shared.data(for: request)
      return (response as? HTTPURLResponse)?.statusCode == 200
        ? "Apple accepted push" : "Apple rejected push"
    } catch { return "Check the APNs key and connection" }
  }
}
