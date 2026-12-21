import AppKit

@MainActor final class DesktopTools {
  let monitor: MainMonitor
  init(desktopURL: URL? = nil) {
    monitor = MainMonitor(preferenceURL: desktopURL)
  }
  let dock = AppDock()
  private var applications = [String: URL]()
  private var windows = [(AXUIElement, AXValue, AXValue)]()
  private var lastCPU = 0.0
  private var lastTime = 0.0

  private func health() -> String {
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    let cpu =
      Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
      + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
    let now = ProcessInfo.processInfo.systemUptime
    defer {
      lastCPU = cpu
      lastTime = now
    }
    let percent = lastTime == 0 ? "…" : "\(Int(100 * (cpu-lastCPU)/max(0.001,now-lastTime)))%"
    return "CPU \(percent) · Peak RAM \(usage.ru_maxrss / 1_048_576) MB · 1 session"
  }

  private func snapshot() {
    windows.removeAll()
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
      let element = AXUIElementCreateApplication(app.processIdentifier)
      AXUIElementSetMessagingTimeout(element, 0.15)
      var list: CFTypeRef?
      guard
        AXUIElementCopyAttributeValue(element, kAXWindowsAttribute as CFString, &list) == .success,
        let items = list as? [AXUIElement]
      else { continue }
      for window in items.prefix(24) {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard
          AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &position)
            == .success,
          AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &size) == .success,
          let position, let size, CFGetTypeID(position) == AXValueGetTypeID(),
          CFGetTypeID(size) == AXValueGetTypeID()
        else { continue }
        windows.append((window, position as! AXValue, size as! AXValue))
      }
    }
  }

  func run(_ request: DesktopTool) throws -> DesktopTool {
    var result = DesktopTool(action: request.action, detail: "Done")
    let board = NSPasteboard.general
    switch request.action {
    case "context":
      result = try WorkspaceTools.run(request)
      if request.name == "dock" { result.dock = try? dock.catalog() }
    case "dockMenu":
      guard let token = UUID(uuidString: request.detail) else { throw LinkError.denied }
      result.data = try JSONEncoder().encode(dock.openMenu(request.name, token: token))
    case "dockChoose":
      guard let id = UUID(uuidString: request.name), let token = UUID(uuidString: request.detail)
      else { throw LinkError.denied }
      try dock.choose(id, token: token)
    case "dockDismiss":
      guard let token = UUID(uuidString: request.detail) else { throw LinkError.denied }
      dock.closeMenu(token)
    case "dockLaunch": try dock.launch(request.name)
    case "shortcut","loginReady","loginSubmit", "moveWindow", "menu", "choose", "power": return try WorkspaceTools.run(request)
    case "monitor": result.data = try JSONEncoder().encode(monitor.options(request.name))
    case "health": result.detail = health()
    case "save":
      snapshot()
      result.detail = "Saved \(windows.count) windows until the host quits."
    case "restore":
      var restored = 0
      for (window, position, size) in windows {
        if AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, size) == .success,
          AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
            == .success
        {
          restored += 1
        }
      }
      result.detail = "Restored \(restored) of \(windows.count) windows."
    case "voiceAgents":
      let names = VoiceAgent.applications().mapValues {
        $0.deletingPathExtension().lastPathComponent
      }
      result.data = try JSONEncoder().encode(names)
    case "dock":
      result.data = try JSONEncoder().encode(dock.catalog())
    case "dockIcons":
      guard let data = request.data else { throw LinkError.denied }
      result.apps = try dock.icons(JSONDecoder().decode([String].self, from: data))
    case "apps":
      applications.removeAll()
      var icons = [String: Data]()
      for path in ["/Applications", "/System/Applications", "/System/Applications/Utilities"] {
        let urls = try? FileManager.default.contentsOfDirectory(
          at: URL(fileURLWithPath: path),
          includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        for url in urls ?? [] where url.pathExtension == "app" && icons.count < 250 {
          let name = url.deletingPathExtension().lastPathComponent
          let icon = NSWorkspace.shared.icon(forFile: url.path)
          let image = NSImage(size: NSSize(width: 40, height: 40), flipped: false) { rect in
            icon.draw(in: rect)
            return true
          }
          guard let tiff = image.tiffRepresentation,
            let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
            png.count < 16000
          else { continue }
          icons[name] = png
          applications[name] = url
        }
      }
      result.apps = icons
    case "launch":
      guard let app = applications[request.name] else { throw LinkError.denied }
      NSWorkspace.shared.openApplication(at: app, configuration: .init())
    case "read":
      if let png = board.data(forType: .png) {
        result.name = "png"
        result.data = png
      } else if let text = board.string(forType: .string) {
        result.data = Data(text.utf8)
      } else if let tiff = board.data(forType: .tiff), let image = NSBitmapImageRep(data: tiff) {
        result.name = "png"
        result.data = image.representation(using: .png, properties: [:])
      }
      guard let data = result.data, data.count <= DesktopTool.limit else { throw LinkError.denied }
    case "write", "upload":
      guard let data = request.data, data.count <= DesktopTool.limit else { throw LinkError.denied }
      if request.action == "write" {
        board.clearContents()
        guard board.setData(data, forType: request.name == "png" ? .png : .string) else {
          throw LinkError.denied
        }
      } else {
        guard DesktopTool.validName(request.name) else { throw LinkError.denied }
        let folder = try FileManager.default.url(
          for: .downloadsDirectory, in: .userDomainMask,
          appropriateFor: nil, create: false)
        try data.write(
          to: folder.appendingPathComponent(request.name), options: .withoutOverwriting)
        result.detail = "Saved to Mac Downloads."
      }
    case "download":
      guard
        let url =
          (board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
          as? [URL])?.first,
        DesktopTool.validName(url.lastPathComponent),
        let values = try? url.resourceValues(forKeys: [
          .isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey,
        ]),
        values.isRegularFile == true, values.isSymbolicLink == false,
        (values.fileSize ?? Int.max) <= DesktopTool.limit
      else { throw LinkError.denied }
      let file = try FileHandle(forReadingFrom: url)
      defer { try? file.close() }
      result.data = try file.read(upToCount: DesktopTool.limit + 1) ?? Data()
      guard result.data?.count == values.fileSize else { throw LinkError.denied }
      result.name = url.lastPathComponent
    default: throw LinkError.denied
    }
    return result
  }
}
