import AppKit

@MainActor final class AppDock {
  private struct Item {
    let element: AXUIElement
    let url: URL?
    let app: DockApp
  }
  private var items = [String: Item]()
  private var images = [String: Data]()

  private func children(_ element: AXUIElement) -> [AXUIElement] {
    var value: CFTypeRef?
    AXUIElementSetMessagingTimeout(element, 0.12)
    guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success
    else { return [] }
    return value as? [AXUIElement] ?? []
  }

  // AXChildren is in the Dock's own order, including recents, stacks and separators.
  func catalog() throws -> [DockApp] {
    guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock")
      .first?.processIdentifier else { throw LinkError.denied }
    let root = AXUIElementCreateApplication(pid)
    guard let list = children(root).first(where: { element in
      var role: CFTypeRef?
      return AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success &&
        role as? String == kAXListRole
    }) else { throw LinkError.denied }

    let keys = [kAXSubroleAttribute, kAXTitleAttribute, kAXURLAttribute, "AXIsApplicationRunning"] as CFArray
    var next = [String: Item]()
    var order = [DockApp]()
    for element in children(list) {
      var raw: CFArray?
      guard AXUIElementCopyMultipleAttributeValues(element, keys, [], &raw) == .success,
            let values = raw as? [Any], values.count == 4, let role = values[0] as? String else {
        throw LinkError.denied
      }
      let url = values[2] as? URL
      let name = values[1] as? String ?? url?.lastPathComponent ?? "Dock item"
      // Keep URLs and AX references local. A reused slot must not redirect a stale tap.
      let prior = items.values.first {
        $0.app.role == role && $0.url == url && CFEqual($0.element, element)
      }
      let id = prior?.app.id ?? UUID().uuidString
      let bundle = prior?.app.bundle ?? (role == "AXApplicationDockItem" && url?.isFileURL == true
        ? url.flatMap { Bundle(url: $0)?.bundleIdentifier } : nil)
      let app = DockApp(id: id, name: name, role: role, running: values[3] as? Bool ?? false, bundle: bundle)
      next[id] = Item(element: element, url: url, app: app)
      order.append(app)
    }
    guard !next.isEmpty, next.count == order.count else { throw LinkError.denied }
    images = images.filter { next[$0.key] != nil }
    items = next
    return order
  }

  func icons(_ ids: [String]) throws -> [String: Data] {
    guard ids.count <= DockApp.batchSize else { throw LinkError.denied }
    var result = [String: Data]()
    for id in ids {
      guard let item = items[id], !item.app.separator, !item.app.spacer else { continue }
      if let cached = images[id] { result[id] = cached; continue }
      let icon: NSImage
      if item.app.role == "AXTrashDockItem", let trash = NSImage(named: NSImage.trashEmptyName) {
        icon = trash
      } else if let url = item.url, url.isFileURL {
        icon = NSWorkspace.shared.icon(forFile: url.path)
      } else { continue }
      guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap) else { continue }
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = context
      icon.draw(in: NSRect(x: 0, y: 0, width: 96, height: 96))
      NSGraphicsContext.restoreGraphicsState()
      if let png = bitmap.representation(using: .png, properties: [:]) {
        images[id] = png
        result[id] = png
      }
    }
    return result
  }

  func launch(_ id: String) throws {
    guard items[id] != nil else { throw LinkError.denied }
    _ = try catalog()
    guard let item = items[id], !item.app.separator, !item.app.spacer,
          AXUIElementPerformAction(item.element, kAXPressAction as CFString) == .success
    else { throw LinkError.denied }
  }

  private var menuToken: UUID?
  private var menuItem: String?
  private var choices = [UUID: () throws -> Void]()
  private var expiry: Task<Void, Never>?

  private func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
    var value: CFTypeRef?
    AXUIElementSetMessagingTimeout(element, 0.1)
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value
  }

  func closeMenu(_ token: UUID? = nil) {
    guard token == nil || token == menuToken else { return }
    expiry?.cancel()
    expiry = nil
    menuItem = nil
    menuToken = nil
    choices.removeAll()
  }

  // Build a phone-only menu. Reading the window list and menu bar never presses
  // the Dock item, changes focus, or asks Dock to present a menu.
  func openMenu(_ id: String, token: UUID) throws -> [DockCommand] {
    closeMenu()
    guard items[id] != nil else { throw LinkError.denied }
    _ = try catalog()
    guard let item = items[id], !item.app.separator, !item.app.spacer else { throw LinkError.denied }
    menuItem = id
    menuToken = token

    func command(_ title: String, marked: Bool = false, action: @escaping () throws -> Void) -> DockCommand {
      let key = UUID()
      choices[key] = action
      return DockCommand(id: key, title: title, enabled: true, marked: marked, children: [])
    }
    let divider = DockCommand(id: UUID(), title: "", enabled: false, marked: false, children: [])
    var rows = [DockCommand]()
    let app = item.app.bundle.flatMap { bundle in
      NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first {
        $0.activationPolicy == .regular && !$0.isTerminated
      }
    }
    if let app {
      let root = AXUIElementCreateApplication(app.processIdentifier)
      let windows = attribute(root, kAXWindowsAttribute) as? [AXUIElement] ?? []
      for window in windows.prefix(50) {
        guard let title = attribute(window, kAXTitleAttribute) as? String, !title.isEmpty else { continue }
        let main = attribute(window, kAXMainAttribute) as? Bool == true
        rows.append(command(title, marked: main) { [weak self] in
          guard let self, !app.isTerminated, self.attribute(window, kAXTitleAttribute) as? String == title
          else { throw LinkError.denied }
          if self.attribute(window, kAXMinimizedAttribute) as? Bool == true {
            AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
          }
          if app.isHidden { app.unhide() }
          app.activate(options: [])
          guard AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success
          else { throw LinkError.denied }
        })
      }
      if !rows.isEmpty { rows.append(divider) }

      // Use the app's actual localized New commands when accessible without opening a menu.
      if let raw = attribute(root, kAXMenuBarAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID() {
        let bar = raw as! AXUIElement
        if let file = children(bar).dropFirst(2).first, let menu = children(file).first {
          for entry in children(menu).prefix(12) {
            guard let key = attribute(entry, kAXMenuItemCmdCharAttribute) as? String,
                  ["n","t"].contains(key.lowercased()),
                  let title = attribute(entry, kAXTitleAttribute) as? String, !title.isEmpty,
                  attribute(entry, kAXEnabledAttribute) as? Bool == true else { continue }
            rows.append(command(title) { [weak self] in
              guard let self, !app.isTerminated,
                    self.attribute(entry, kAXTitleAttribute) as? String == title,
                    self.attribute(entry, kAXEnabledAttribute) as? Bool == true else { throw LinkError.denied }
              app.activate(options: [])
              guard AXUIElementPerformAction(entry, kAXPressAction as CFString) == .success
              else { throw LinkError.denied }
            })
          }
        }
      }
    }

    if let url = item.url, url.isFileURL {
      let reveal = command("Show in Finder") {
        NSWorkspace.shared.activateFileViewerSelecting([url])
      }
      rows.append(DockCommand(id: UUID(), title: "Options", enabled: true, marked: false, children: [reveal]))
    }
    if let app {
      var actions: CFArray?
      AXUIElementCopyActionNames(item.element, &actions)
      if (actions as? [String])?.contains("AXShowExpose") == true {
        rows.append(command("Show All Windows") {
          guard !app.isTerminated,
                AXUIElementPerformAction(item.element, "AXShowExpose" as CFString) == .success
          else { throw LinkError.denied }
        })
      }
      let hidden = app.isHidden
      rows.append(command(hidden ? "Show" : "Hide") {
        guard !app.isTerminated, hidden ? app.unhide() : app.hide() else { throw LinkError.denied }
        if hidden { app.activate(options: []) }
      })
      if item.app.bundle != "com.apple.finder" {
        rows.append(command("Quit") {
          guard !app.isTerminated, app.terminate() else { throw LinkError.denied }
        })
      }
    } else {
      rows.append(command("Open") { [weak self] in
        guard let self else { throw LinkError.denied }
        try self.launch(id)
      })
    }
    expiry = Task { @MainActor [weak self] in
      do { try await Task.sleep(for: .seconds(90)) } catch { return }
      self?.closeMenu(token)
    }
    return rows
  }

  func choose(_ id: UUID, token: UUID) throws {
    guard token == menuToken else { throw LinkError.denied }
    defer { closeMenu(token) }
    guard let item = menuItem, let action = choices[id] else { throw LinkError.denied }
    _ = try catalog()
    guard items[item] != nil else { throw LinkError.denied }
    try action()
  }
}
