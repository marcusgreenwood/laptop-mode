import CoreGraphics
import Foundation

@main enum MonitorTests {
  @MainActor static func main() async throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    var monitor = MainMonitor(preferenceURL: file)
    let baseline = try monitor.options()
    precondition(baseline.modes.contains { $0.id == baseline.current.id })
    for invalid in ["-1x720", "1280x719", "1280x720x", "99999x720", "1x1"] {
      do {
        try await monitor.setDesktop(invalid)
        fatalError("Accepted invalid desktop size")
      } catch LinkError.denied {}
    }
    guard CommandLine.arguments.contains("--temporary-desktop") else { return }
    defer { try? monitor.closeDesktop() }
    for size in ["1920x1080", "2560x1440", "1280x720", "1440x900", "900x1600"] {
      try await monitor.setDesktop(size)
      try await Task.sleep(for: .milliseconds(900))
      let chosen = try monitor.options()
      precondition(chosen.phoneDesktop == true)
      print("Selected", size, "received", chosen.current.label)
      precondition(chosen.current.label == size.replacingOccurrences(of: "x", with: " × "))
    }
    let id = monitor.screenID
    try await monitor.restoreDesktop()
    precondition(monitor.screenID == id)
    do {
      try await monitor.setDesktop("1x1")
      fatalError("Invalid desktop accepted")
    } catch LinkError.denied {}
    monitor = MainMonitor(preferenceURL: file)
    try await Task.sleep(for: .seconds(1))
    let other = MainMonitor(preferenceURL: file.appendingPathExtension("other"))
    try await other.restoreDesktop()
    precondition(other.screenID == nil)
    try await monitor.restoreDesktop()
    let restored = try monitor.options()
    precondition(restored.current.label == "900 × 1600" && restored.phoneDesktop == true)
    print("Reconnected and restored after host recreation", restored.current.label)
    try await monitor.setDesktop("main")
    try await monitor.restoreDesktop()
    precondition(!FileManager.default.fileExists(atPath: file.path))
    try await Task.sleep(for: .seconds(1))
    let final = try monitor.options()
    print("Restored", final.current.label)
    precondition(final.current.label == baseline.current.label && monitor.screenID == nil)
  }
}
