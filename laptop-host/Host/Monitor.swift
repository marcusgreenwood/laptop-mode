import CoreGraphics
import Foundation

@MainActor final class MainMonitor {
  private var phoneScreen: PhoneScreen?
  var screenID: CGDirectDisplayID? { phoneScreen?.screenID }
  private var switching = false
  private let preferenceURL: URL?
  private var generation = 0

  init(preferenceURL: URL? = nil) {
    self.preferenceURL = preferenceURL
  }

  func closeDesktop() throws {
    generation += 1
    phoneScreen = nil
    if let preferenceURL, FileManager.default.fileExists(atPath: preferenceURL.path) {
      try FileManager.default.removeItem(at: preferenceURL)
    }
  }

  func restoreDesktop() async throws {
    guard let preferenceURL, FileManager.default.fileExists(atPath: preferenceURL.path) else { return }
    let size = try String(contentsOf: preferenceURL, encoding: .utf8)
    try await applyDesktop(size, remember: false)
  }

  func setDesktop(_ value: String) async throws {
    if value == "main" { return try closeDesktop() }
    try await applyDesktop(value, remember: true)
  }

  private func applyDesktop(_ value: String, remember: Bool) async throws {
    guard !switching else { throw LinkError.denied }
    switching = true
    defer { switching = false }
    let request = generation
    let parts = value.split(separator: "x", omittingEmptySubsequences: false)
    guard parts.count == 2, let w = UInt32(parts[0]), let h = UInt32(parts[1]),
          (480...2560).contains(w), (480...2560).contains(h), w.isMultiple(of: 2), h.isMultiple(of: 2)
    else { throw LinkError.denied }
    let size = CGSize(width: Int(w), height: Int(h))
    if let screenID, CGDisplayIsActive(screenID) != 0, CGDisplayBounds(screenID).size == size {
      return
    }
    // WindowServer can silently keep the first timing when reusing a device.
    // Keep the previous desktop alive until the new screen reaches its requested size.
    let screen = PhoneScreen()
    guard screen.resizeWidth(w, height: h) else { throw LinkError.denied }
    for _ in 0..<20 {
      try await Task.sleep(for: .milliseconds(100))
      guard generation == request else { throw LinkError.denied }
      let id = screen.screenID
      if CGDisplayIsActive(id) != 0 && CGDisplayBounds(id).size == size {
        if remember, let preferenceURL {
          try value.write(to: preferenceURL, atomically: true, encoding: .utf8)
        }
        phoneScreen = screen
        return
      }
    }
    throw LinkError.denied
  }
  private var restore: (display: CGDirectDisplayID, original: CGDisplayMode, applied: Int32)?

  func options(_ selection: String = "") throws -> MonitorOptions {
    if let screenID {
      guard selection.isEmpty else { throw LinkError.denied }
      let size = CGDisplayBounds(screenID)
      let mode = MonitorOptions.Mode(id: "phone", label: "\(Int(size.width)) × \(Int(size.height))")
      return MonitorOptions(current: mode, modes: [mode], canRestore: false, supportsDesktop: true, phoneDesktop: true)
    }
    let display = CGMainDisplayID()
    guard let current = CGDisplayCopyDisplayMode(display),
          let available = CGDisplayCopyAllDisplayModes(display, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode]
    else {
      // A headless Mac may expose a fallback desktop without a mode list.
      let size = CGDisplayBounds(display)
      guard selection.isEmpty, size.width > 0, size.height > 0 else { throw LinkError.denied }
      let mode = MonitorOptions.Mode(id: "main", label: "\(Int(size.width)) × \(Int(size.height))")
      return MonitorOptions(current: mode, modes: [mode], canRestore: false,
                            supportsDesktop: PhoneScreen.available(), phoneDesktop: false)
    }
    func id(_ m: CGDisplayMode) -> String { "\(display)-\(m.ioDisplayModeID)" }
    func option(_ m: CGDisplayMode) -> MonitorOptions.Mode {
      let retina = m.pixelWidth > m.width ? " · HiDPI" : ""
      return .init(id: id(m), label: "\(m.width) × \(m.height)" + retina)
    }
    // Preserve the current refresh rate where macOS offers multiple timings.
    var choices = [String: CGDisplayMode]()
    for mode in available where mode.isUsableForDesktopGUI() && mode.width > 0 && mode.height > 0 {
      let key = option(mode).label
      if let old = choices[key], abs(old.refreshRate - current.refreshRate) <= abs(mode.refreshRate - current.refreshRate) { continue }
      choices[key] = mode
    }
    choices[option(current).label] = current
    let modes = choices.values.sorted { ($0.width, $0.height, $0.pixelWidth) > ($1.width, $1.height, $1.pixelWidth) }
    if restore?.display != display || restore?.applied != current.ioDisplayModeID { restore = nil }
    if selection.isEmpty {
      return MonitorOptions(current: option(current), modes: modes.map(option), canRestore: restore != nil, supportsDesktop: PhoneScreen.available(), phoneDesktop: false)
    }
    let target = selection == "restore" ? restore?.original : modes.first { id($0) == selection }
    guard let target, CGMainDisplayID() == display,
          CGDisplaySetDisplayMode(display, target, nil) == .success else { throw LinkError.denied }
    let original = restore?.original ?? current
    restore = id(original) == id(target) ? nil : (display, original, target.ioDisplayModeID)
    return try options()
  }
}
