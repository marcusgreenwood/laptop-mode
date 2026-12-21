import AppKit
import CryptoKit

@MainActor final class Host: NSObject, NSApplicationDelegate {
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var server: Server?
  #if CUSTOMER_HOST
  private let stateFolder = URL.applicationSupportDirectory.appendingPathComponent("Laptop Mode Host", isDirectory: true)
  #else
  private let stateFolder = Bundle.main.bundleURL.deletingLastPathComponent()
  #endif
  let state = NSMenuItem(title: "Laptop Mode Host", action: nil, keyEquivalent: "")
  func applicationDidFinishLaunching(_ notification: Notification) {
    item.button?.image = NSImage(
      systemSymbolName: "laptopcomputer", accessibilityDescription: "Laptop Mode Host")
    let menu = NSMenu()
    menu.addItem(state)
    #if CUSTOMER_HOST
    menu.addItem(withTitle: "Setup and support…", action: #selector(setupGuide), keyEquivalent: "").target = self
    menu.addItem(withTitle: "Source code and licences…", action: #selector(sourceGuide), keyEquivalent: "").target = self
    #endif
    menu.addItem(withTitle: "Pair iPhone…", action: #selector(pairPhone), keyEquivalent: "").target = self
    menu.addItem(withTitle: "Paired phones", action: nil, keyEquivalent: "").submenu = phones
    menu.addItem(
      withTitle: "Forward new Mac banners", action: #selector(toggleAlerts(_:)), keyEquivalent: ""
    ).target = self
    menu.addItem(
      withTitle: "Toggle privacy curtain (Esc to reveal)", action: #selector(privacy),
      keyEquivalent: ""
    ).target = self
    menu.addItem(withTitle: "Close phone desktops", action: #selector(closeScreens), keyEquivalent: "").target = self
    menu.addItem(withTitle: "Stop session", action: #selector(stop), keyEquivalent: "").target =
      self
    menu.addItem(
      withTitle: "Quit Laptop Mode Host", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    item.menu = menu
    guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
      report("Allow Screen Recording and reopen Laptop Mode Host")
      return
    }
    do {
      let path = stateFolder.appendingPathComponent("pair.key")
      #if CUSTOMER_HOST
      try FileManager.default.createDirectory(at: stateFolder, withIntermediateDirectories: true,
                                              attributes: [.posixPermissions: 0o700])
      if !FileManager.default.fileExists(atPath: path.path) {
        let secret = SymmetricKey(size: .bits256).withUnsafeBytes {
          $0.map { String(format: "%02x", $0) }.joined()
        }
        try Data(secret.utf8).write(to: path, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path.path)
      }
      #endif
      let server = try Server(
        secret: Data(contentsOf: path),
        pairURL: path.deletingLastPathComponent().appendingPathComponent("control-pair.json"))
      self.server = server
      refreshPhones()
      server.status = { [weak self] message in self?.report(message) }
      server.banners.deliverStatus = { [weak self] message in self?.report(message) }
      server.pairingUpdate = { [weak self] message in
        self?.refreshPhones()
        self?.finishPairing(message)
      }
      server.start()
    } catch { report(error.localizedDescription) }
  }
  @objc func setupGuide() {
    NSWorkspace.shared.open(URL(string: "https://laptopmode.ubio.dev/#setup")!)
  }
  @objc func sourceGuide() {
    NSWorkspace.shared.open(URL(string: "https://laptopmode.ubio.dev/licences.html")!)
  }
  func applicationWillTerminate(_ notification: Notification) { server?.stop() }
  @objc func toggleAlerts(_ sender: NSMenuItem) {
    guard let server else { return }
    server.banners.enabled.toggle()
    sender.state = server.banners.enabled ? .on : .off
  }
  var pairingPanel: NSPanel?
  var pairingTask: Task<Void, Never>?
  private let phones = NSMenu()
  private func refreshPhones() {
    phones.removeAllItems()
    guard let server else { return }
    for name in server.directory.phones.keys.sorted() {
      let group = NSMenu()
      phones.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = group
      let revoke = group.addItem(
        withTitle: "Revoke…", action: #selector(revoke(_:)), keyEquivalent: "")
      revoke.target = self
      revoke.representedObject = name
    }
    if phones.items.isEmpty {
      phones.addItem(withTitle: "No phones paired", action: nil, keyEquivalent: "")
    }
  }
  @objc func privacy() { server?.togglePrivacy() }
  @objc func revoke(_ sender: NSMenuItem) {
    guard let name = sender.representedObject as? String else { return }
    let alert = NSAlert()
    alert.messageText = "Revoke " + name + " and stop its session?"
    alert.informativeText = "Pair again from this Mac to restore access."
    alert.addButton(withTitle: "Cancel")
    alert.addButton(withTitle: "Revoke")
    if alert.runModal() == .alertSecondButtonReturn {
      server?.revoke(name)
      refreshPhones()
    }
  }
  @objc func closeScreens() { server?.closePhoneScreens() }
  @objc func stop() { server?.stop() }
  func report(_ value: String) {
    state.title = value
    let url = stateFolder.appendingPathComponent("host-status.txt")
    try? value.write(to: url, atomically: true, encoding: .utf8)
  }
}
@main enum Main {
  @MainActor static func main() {
    let app = NSApplication.shared
    let host = Host()
    app.delegate = host
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(host) { app.run() }
  }
}
