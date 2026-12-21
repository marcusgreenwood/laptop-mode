import AppKit
import CoreImage

enum PairingAddress {
  static func read() throws -> PairingInvite {
    struct Status: Decodable {
      struct Machine: Decodable { let DNSName: String; let TailscaleIPs: [String] }
      let `Self`: Machine
      let BackendState: String
    }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/Applications/Tailscale.app/Contents/MacOS/Tailscale")
    task.arguments = ["status", "--json"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    try task.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    let status = try JSONDecoder().decode(Status.self, from: data)
    let host = status.Self.DNSName.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
    guard status.BackendState == "Running", host.hasSuffix(".ts.net"),
          let ip = status.Self.TailscaleIPs.first(where: { $0.hasPrefix("100.") })
    else { throw LinkError.denied }
    return PairingInvite(host: host, ip: ip)
  }
}

extension Host: NSWindowDelegate {
  @objc func pairPhone() {
    guard let server else { report("Allow Screen Recording and reopen the host"); return }
    pairingPanel?.close()
    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 450),
                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
    panel.title = "Pair iPhone"
    panel.isReleasedWhenClosed = false
    panel.hidesOnDeactivate = false
    panel.sharingType = .none
    panel.delegate = self
    pairingPanel = panel
    finishPairing("Checking Tailscale…")
    panel.center()
    NSApp.activate(ignoringOtherApps: true)
    panel.makeKeyAndOrderFront(nil)
    pairingTask = Task { [weak self] in
      let request = await Task.detached { try? PairingAddress.read() }.value
      guard let self, !Task.isCancelled else { return }
      guard let request else { finishPairing("Connect Tailscale, then choose Pair iPhone again."); return }
      server.invite = request
      let stack = NSStackView()
      stack.orientation = .vertical
      stack.spacing = 12
      stack.alignment = .centerX
      stack.distribution = .gravityAreas
      panel.contentView = stack
      @MainActor func label(_ text: String, _ font: NSFont = .systemFont(ofSize: 14)) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        stack.addView(field, in: .center)
        return field
      }
      _ = label("Laptop Mode → Add computer", .boldSystemFont(ofSize: 18))
      let json = try? JSONEncoder().encode(["host": request.host, "ip": request.ip, "code": request.code])
      if let json, let qr = CIFilter(name: "CIQRCodeGenerator", parameters: ["inputMessage": json])?.outputImage {
        let scaled = qr.transformed(by: .init(scaleX: 6, y: 6))
        let image = NSImage(size: scaled.extent.size)
        image.addRepresentation(NSCIImageRep(ciImage: scaled))
        let view = NSImageView(image: image)
        view.imageScaling = .scaleProportionallyUpOrDown
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.white.cgColor
        view.layer?.borderColor = NSColor.white.cgColor
        view.layer?.borderWidth = 2
        view.widthAnchor.constraint(equalToConstant: 210).isActive = true
        view.heightAnchor.constraint(equalToConstant: 210).isActive = true
        stack.addView(view, in: .center)
      }
      let address = label(request.host)
      address.isSelectable = true
      address.widthAnchor.constraint(lessThanOrEqualToConstant: 410).isActive = true
      _ = label(request.code, .monospacedDigitSystemFont(ofSize: 38, weight: .semibold))
      _ = label("Only pair a phone you trust with full Mac control.")
      let timer = label("")
      while request.deadline > .now {
        timer.stringValue = "Expires in \(ContinuousClock.now.duration(to: request.deadline).components.seconds + 1)s"
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
      }
      finishPairing("Code expired. Choose Pair iPhone again.")
    }
  }

  func finishPairing(_ message: String) {
    pairingTask?.cancel()
    server?.invite = nil
    let label = NSTextField(wrappingLabelWithString: message)
    label.alignment = .center
    let view = NSView()
    pairingPanel?.contentView = view
    view.addSubview(label)
    label.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      label.centerYAnchor.constraint(equalTo: view.centerYAnchor), label.widthAnchor.constraint(equalToConstant: 390)])
  }

  func windowWillClose(_ notification: Notification) {
    pairingTask?.cancel()
    pairingTask = nil
    server?.invite = nil
    pairingPanel = nil
  }
}
