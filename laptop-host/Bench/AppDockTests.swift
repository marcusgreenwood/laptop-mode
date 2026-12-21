import AppKit

@main enum AppDockTests {
  @MainActor static func main() async throws {
    let dock = AppDock()
    let start = Date()
    let apps = try dock.catalog()
    let refresh = try dock.catalog()
    precondition(apps.map(\.id) == refresh.map(\.id))
    precondition(Set(apps.map(\.id)).count == apps.count)
    print("Live Dock items", apps.count, "dividers", apps.filter(\.separator).count,
          "running", apps.filter(\.running).count, "seconds for two reads", Date().timeIntervalSince(start))
    let targets = apps.filter { !$0.separator && !$0.spacer }
    var count = 0
    for index in stride(from: 0, to: targets.count, by: DockApp.batchSize) {
      let ids = targets[index...].prefix(DockApp.batchSize).map(\.id)
      let icons = try dock.icons(ids)
      for data in icons.values {
        guard let bitmap = NSBitmapImageRep(data: data) else { fatalError() }
        precondition(bitmap.pixelsWide == 96 && bitmap.pixelsHigh == 96)
        count += 1
      }
    }
    print("Decoded", count, "icons for", targets.count, "items")
    precondition((try? dock.icons(Array(repeating: "x", count: DockApp.batchSize + 1))) == nil)
    do { try dock.launch("/not/an/app"); fatalError() } catch LinkError.denied {}
    if let divider = apps.first(where: \.separator) {
      do { try dock.launch(divider.id); fatalError() } catch LinkError.denied {}
    }
    guard CommandLine.arguments.contains("--menus") else { return }
    for app in targets.filter({ $0.role == "AXApplicationDockItem" }).prefix(3) {
      let token = UUID()
      defer { dock.closeMenu(token) }
      let rows = try dock.openMenu(app.id, token: token)
      let data = try JSONEncoder().encode(rows)
      let decoded = try JSONDecoder().decode([DockCommand].self, from: data)
      print("Menu rows", decoded.count, "submenus", rows.filter { !$0.children.isEmpty }.count)
      precondition(decoded.contains { !$0.title.isEmpty && $0.enabled })
      do { try dock.choose(UUID(), token: UUID()); fatalError() } catch LinkError.denied {}
      if let divider = rows.first(where: { $0.title.isEmpty }) {
        do { try dock.choose(divider.id, token: token); fatalError() } catch LinkError.denied {}
      }
      dock.closeMenu(token)
      try await Task.sleep(for: .milliseconds(250))
    }
  }
}
