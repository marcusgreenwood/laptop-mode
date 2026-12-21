import AppKit
import CryptoKit
import Network
import WebRTC

// Lab only. Tailscale Serve terminates HTTPS. No web UI or public network listener.
@MainActor final class Server {
  #if TYPING_FIXTURE
  private static let typingPrefix = "type-fixture:"
  #else
  private static let typingPrefix = "type-return:"
  #endif
  var invite: PairingInvite?
  var pairingUpdate: (String) -> Void = { _ in }

  private func pairPhone(_ connection: NWConnection, code: String) {
    guard var request = invite else { reply(connection, 403, "denied"); return }
    let accepted = request.consume(code)
    invite = request.remaining == 0 ? nil : request
    guard accepted else {
      if invite == nil { pairingUpdate("Too many attempts. Choose Pair iPhone again.") }
      reply(connection, 403, "denied")
      return
    }
    do {
      let phone = try directory.enroll(secret: token)
      let pair = HostPair(host: request.host, ip: request.ip, token: phone.token, display: "main")
      reply(connection, 200, String(decoding: try JSONEncoder().encode(pair), as: UTF8.self))
      pairingUpdate("Paired " + phone.name)
    } catch {
      pairingUpdate("Could not save the pairing. Check host folder permissions.")
      reply(connection, 500, "failed")
    }
  }
  private var typing = false
  private var receipts = TypingReceipts()
  private struct PendingReply {
    let id: UUID
    let phone: String
    let task: Task<Void, Never>
    var response: (Int, String)?
    var lastRead = ContinuousClock.now
  }
  private var pendingReply: PendingReply?
  private func canRequestReply(_ name: String) -> Bool {
    canType(name) || (client == .phone && activeName == name && controlAllowed &&
      peer?.connection.connectionState == .connected)
  }
  private func canType(_ name: String) -> Bool {
    directory.phones[name]?.allows(.phone) == true &&
      (peer == nil || (client == .phone && activeName == name))
  }
  private var tools = DesktopTools()
  private var microphone: PhoneMicrophone?
  private var pendingVoice: Task<Void, Never>?
  private var voiceAgent: VoiceAgent?
  private var pendingID: UUID?
  private func endMicrophone() {
    pendingVoice?.cancel()
    pendingVoice = nil
    pendingID = nil
    microphone?.stop()
    microphone = nil
    voiceAgent?.finish()
    voiceAgent = nil
  }
  private func voice(_ data: Data, peer: Peer) {
    guard let request = try? JSONDecoder().decode(VoiceRequest.self, from: data), request.valid
    else { return }
    let id = request.id.uuidString
    guard client == .phone, controlAllowed, AXIsProcessTrusted(), microphone == nil,
      pendingID == nil,
      peer.connection.connectionState == .connected, peer.microphoneReady,
      PhoneMicrophone.loopback() != nil
    else {
      peer.send(Data("mic-unavailable:\(id)".utf8))
      return
    }
    guard let target = request.target else {
      startBridge(request, peer: peer)
      return
    }
    guard toolsAllowed else {
      peer.send(Data("mic-permission:\(id)".utf8))
      return
    }
    let agent = VoiceAgent()
    voiceAgent = agent
    pendingID = request.id
    pendingVoice = Task { [weak self, weak peer] in
      defer {
        if let self, self.pendingID == request.id {
          self.pendingID = nil
          self.pendingVoice = nil
        }
      }
      do {
        try await agent.prepare(target, automatic: request.mode == .voiceButton)
        try Task.checkCancellation()
        guard let self, let peer, self.peer === peer, self.pendingID == request.id,
          self.toolsAllowed, self.controlAllowed, agent.focused
        else { throw VoiceAgent.Failure.focus }
        self.startBridge(request, peer: peer)
      } catch {
        guard let self, self.pendingID == request.id else { return }
        self.endMicrophone()
        let reason = (error as? VoiceAgent.Failure)?.rawValue ?? "launch"
        peer?.send(Data("mic-\(reason):\(id)".utf8))
      }
    }
  }

  private func startBridge(_ request: VoiceRequest, peer: Peer) {
    let id = request.id.uuidString
    guard let bridge = PhoneMicrophone(request) else {
      endMicrophone()
      peer.send(Data("mic-unavailable:\(id)".utf8))
      return
    }
    if let agent = voiceAgent { bridge.targetFocused = { [weak agent] in agent?.focused == true } }
    microphone = bridge
    bridge.acknowledge = { [weak peer] in
      peer?.send(Data("mic-ack:\(id)".utf8))
    }
    bridge.failed = { [weak self, weak peer, weak bridge] in
      guard let self, let bridge, self.microphone === bridge else { return }
      self.endMicrophone()
      peer?.send(Data("mic-failed:\(id)".utf8))
    }
    if !peer.send(Data("mic-ready:\(id)".utf8)) { endMicrophone() }
  }
  private var toolsAllowed = false
  private var ticket = UUID().uuidString
  private var curtains = [NSWindow]()
  private var escape: Any?
  func uncover() {
    curtains.forEach { $0.orderOut(nil) }
    curtains.removeAll()
    if let escape { NSEvent.removeMonitor(escape) }
    escape = nil
  }
  func togglePrivacy() {
    if !curtains.isEmpty {
      uncover()
      return
    }
    guard client == .phone, controlAllowed, capture?.excludesHost == true else {
      status("Privacy requires an approved phone session")
      return
    }
    for screen in NSScreen.screens {
      let window = NSWindow(
        contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
      window.level = .screenSaver
      window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
      window.backgroundColor = .black
      window.ignoresMouseEvents = true
      window.orderFrontRegardless()
      curtains.append(window)
    }
    escape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
      if event.keyCode == 53 { self?.uncover() }
    }
    if escape == nil { uncover() }
  }
  private func workspace(for name: String) -> DesktopTools {
    if let existing = workspaces[name] { return existing }
    let url = directory.base.deletingLastPathComponent().appendingPathComponent("desktop-" + name + ".txt")
    let workspace = DesktopTools(desktopURL: url)
    workspaces[name] = workspace
    return workspace
  }

  func closePhoneScreens() {
    if tools.monitor.screenID != nil { stop() }
    for name in directory.phones.keys {
      do { try workspace(for: name).monitor.closeDesktop() }
      catch { status("Could not clear the saved desktop for " + name) }
    }
  }
  func revoke(_ name: String) {
    do { try directory.update(name, pair: nil) } catch {
      status("Pairing changed. Restart the host.")
      return
    }
    try? workspace(for: name).monitor.closeDesktop()
    workspaces[name] = nil
    banners.enabled = false
    if activeName == name { stop() }
    status("Revoked " + name)
  }
  let banners = BannerRelay()
  let token: Data
  private(set) var directory: PhoneDirectory
  private var activeName: String?
  private var workspaces = [String: DesktopTools]()
  private var client: ControlPair.Client?
  private var automatic: Bool {
    guard let activeName else { return false }
    return directory.phones[activeName]?.allows(client) == true
  }
  let listener: NWListener
  var peer: Peer?
  var capture: Capture?
  var pending = 0
  private var lastBeat = ContinuousClock.now
  private var controlAllowed = false
  private var cursorTask: Task<Void, Never>?
  private var lastSequence: UInt32 = 0
  private var lastPoint: CGPoint?
  private var lastMove = ContinuousClock.now
  private func startCursor(_ p: Peer) {
    cursorTask = Task { [weak self, weak p] in
      var previous: CGPoint?
      var ack: UInt32?
      while !Task.isCancelled {
        guard let self, let p, self.peer === p else { return }
        let screen = CGDisplayBounds(Input.displayID)
        if let point = CGEvent(source: nil)?.location,
          point != previous || ack != lastSequence,
          lastPoint == nil || lastMove.duration(to: .now) > .milliseconds(30)
        {
          let cursor = CursorState(
            sequence: lastSequence, width: Int(screen.width), height: Int(screen.height),
            x: (point.x - screen.minX) / max(1, screen.width - 1),
            y: (point.y - screen.minY) / max(1, screen.height - 1))
          if let data = try? JSONEncoder().encode(cursor), p.send(Data("cursor:".utf8) + data) {
            previous = point
            ack = lastSequence
            lastPoint = screen.contains(point) ? point : nil
          }
        }
        try? await Task.sleep(for: .milliseconds(25))
      }
    }
  }
  private func enablePairedControl() {
    guard automatic, let peer, peer.connection.connectionState == .connected else { return }
    guard AXIsProcessTrusted() else {
      status("Allow Accessibility on this Mac first")
      return
    }
    controlAllowed = true
    toolsAllowed = true
    status("Remote control enabled • paired phone")
    peer.send(Data("enabled".utf8))
    if toolsAllowed { peer.send(Data("ticket:\(ticket)".utf8)) }
  }
  var status: (String) -> Void = { _ in }
  init(secret: Data, pairURL: URL) throws {
    guard secret.count == 64 else { throw LinkError.denied }
    token = secret
    directory = PhoneDirectory(base: pairURL)
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 17643)
    listener = try NWListener(using: params)
  }
  func start() {
    listener.newConnectionHandler = { [weak self] c in
      Task { @MainActor in
        guard let self, self.pending < 8 else {
          c.cancel()
          return
        }
        self.pending += 1
        c.stateUpdateHandler = { [weak self] state in
          if case .cancelled = state { Task { @MainActor in self?.pending -= 1 } }
        }
        c.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { c.cancel() }
        self.read(c, RequestBuffer())
      }
    }
    listener.stateUpdateHandler = { [weak self] state in
      Task { @MainActor in self?.status("Listener: \(state)") }
    }
    listener.start(queue: .main)
  }
  @MainActor private final class RequestBuffer { var data = Data() }
  private func read(_ c: NWConnection, _ partial: RequestBuffer) {
    c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] bytes, _, _, _ in
      Task { @MainActor in
        guard let self, let bytes, !bytes.isEmpty,
          partial.data.count + bytes.count <= DesktopTool.envelope + 8192
        else {
          c.cancel()
          return
        }
        partial.data.append(bytes)
        let data = partial.data
        guard let separator = data.range(of: Data("\r\n\r\n".utf8)) else {
          if data.count < 8192 { self.read(c, partial) } else { c.cancel() }
          return
        }
        guard separator.lowerBound < 8192 else {
          c.cancel()
          return
        }
        let lines = String(decoding: data[..<separator.lowerBound], as: UTF8.self).components(
          separatedBy: "\r\n")
        var fields = [String: String]()
        for line in lines.dropFirst() {
          let parts = line.split(separator: ":", maxSplits: 1)
          guard parts.count == 2, fields[parts[0].lowercased()] == nil else {
            c.cancel()
            return
          }
          fields[parts[0].lowercased()] = parts[1].trimmingCharacters(in: .whitespaces)
        }
        #if LATENCY_TEST
          let clock = lines.first == "POST /v1/clock HTTP/1.1"
        #else
          let clock = false
        #endif
        let tool = lines.first == "POST /v1/tool HTTP/1.1"
        #if TYPING_FIXTURE
          let typingRequest = lines.first == "POST /v1/type-fixture HTTP/1.1"
        #else
          let typingRequest = lines.first == "POST /v1/type HTTP/1.1"
        #endif
        let readReply = lines.first == "POST /v1/type-reply HTTP/1.1"
        let power = lines.first == "POST /v1/power HTTP/1.1"
        let identify = lines.first == "POST /v1/identify HTTP/1.1"
        let pairing = lines.first == "POST /v1/pair HTTP/1.1"
        guard pairing || identify || power || tool || clock || typingRequest || readReply || lines.first == "POST /v1/session HTTP/1.1",
          fields["tailscale-funnel-request"] == nil,
          fields["origin"] == nil, fields["transfer-encoding"] == nil,
          let size = Int(fields["content-length"] ?? ""),
          (1...(tool ? DesktopTool.envelope : (typingRequest ? 16384 : 120000))).contains(size),
          let header = fields["authorization"], header.hasPrefix("Bearer ")
        else { self.reply(c, 403, "denied"); return }
        if pairing {
          let payload = data[separator.upperBound...]
          guard size == 2, header.utf8.count == 13 else { self.reply(c, 403, "denied"); return }
          if payload.count < size { self.read(c, partial); return }
          guard payload.elementsEqual("{}".utf8) else { self.reply(c, 403, "denied"); return }
          self.pairPhone(c, code: String(header.dropFirst(7)))
          return
        }
        guard
          let (client, name) = self.directory.identify(
            String(header.dropFirst(7)), secret: self.token)
        else {
          self.reply(c, 403, "denied")
          return
        }
        if tool
          && !(self.activeName == name && client == .phone && self.client == .phone
            && self.toolsAllowed && self.controlAllowed
            && self.peer?.connection.connectionState == .connected
            && fields["x-laptop-session"] == self.ticket)
        {
          self.reply(c, 403, "denied")
          return
        }
        let body = data[separator.upperBound...]
        if body.count < size {
          self.read(c, partial)
          return
        }
        guard body.count == size else {
          c.cancel()
          return
        }
        #if LATENCY_TEST
          if clock {
            guard client == .phone else {
              self.reply(c, 403, "denied")
              return
            }
            self.reply(c, 200, String(ProcessInfo.processInfo.systemUptime))
            return
          }
        #endif
        if identify {
          guard client == .phone, body == Data("{}".utf8),
                let reply = try? JSONEncoder().encode(["service":"laptop-host", "name":Foundation.Host.current().localizedName ?? "Mac"]) else {
            self.reply(c,403,"denied")
            return
          }
          self.reply(c,200,String(decoding:reply,as:UTF8.self))
          return
        }
        if power {
          guard client == .phone, let name, self.canType(name),
                let action = String(data:body,encoding:.utf8), ["lock","wake","sleep"].contains(action),
                let reply = try? WorkspaceTools.run(DesktopTool(action:"power",name:action)) else {
              self.reply(c,403,"denied");return
          }
          self.reply(c,200,reply.detail)
          return
        }
        if readReply {
          guard client == .phone, let name, self.canRequestReply(name),
                let entry = self.pendingReply, entry.phone == name,
                String(decoding: body, as: UTF8.self) == entry.id.uuidString else {
            self.reply(c, 403, "denied")
            return
          }
          self.pendingReply?.lastRead = .now
          // Stay inside the HTTP timeout. A 202 only continues the read, never typing.
          for _ in 0..<40 {
            guard self.pendingReply?.id == entry.id, self.canRequestReply(name) else {
              self.reply(c, 409, "expired")
              return
            }
            if let (code, message) = self.pendingReply?.response {
              self.pendingReply = nil
              self.reply(c, code, message)
              return
            }
            try? await Task.sleep(for: .milliseconds(100))
          }
          self.reply(c, 202, "waiting")
          return
        }
        if typingRequest {
          guard client == .phone, let name, self.canRequestReply(name) else {
            self.reply(c, 403, "denied")
            return
          }
          guard let request = try? JSONDecoder().decode(BackgroundTyping.self, from: body),
                !request.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                request.text.utf8.count <= 4096 else {
            self.reply(c, 400, "invalid")
            return
          }
          guard !self.typing, self.receipts.accept(id: request.id, issued: request.issued) else {
            self.reply(c, 409, "conflict")
            return
          }
          self.typing = true
          defer { self.typing = false }
          self.pendingReply?.task.cancel()
          self.pendingReply = nil
          @MainActor func authorized() -> Bool {
            #if TYPING_FIXTURE
            guard request.text == "hello there",
                  let pid = ProcessInfo.processInfo.environment["LAPTOP_SCRATCH_PID"].flatMap(Int32.init),
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
                  self.peer == nil, self.capture == nil else { return false }
            #endif
            return self.canRequestReply(name)
          }
          guard authorized(), let app = NSWorkspace.shared.frontmostApplication else {
            self.reply(c, 403, "denied")
            return
          }
          var result: String
          var reading = false
          if #available(macOS 14, *), request.readReply == true, let sample = try? await WindowReply.begin() {
            result = await VerifiedTyping.run(request.text) { authorized() && app.isActive && sample.active }
            if result == "entered" || result == "dispatched" {
              reading = true
              let task = Task { @MainActor in
                let response: (Int, String)
                do {
                  let text = try await sample.waitForReply(prompt: request.text) {
                    guard let entry = self.pendingReply, entry.id == request.id,
                          entry.lastRead.duration(to: .now) < .seconds(15) else { return false }
                    return authorized()
                  }
                  response = text.map { (200, $0) } ?? (408, "")
                } catch { response = (409, "") }
                guard self.pendingReply?.id == request.id else { return }
                self.pendingReply?.response = response
              }
              self.pendingReply = PendingReply(id: request.id, phone: name, task: task)
              Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(100))
                guard self?.pendingReply?.id == request.id else { return }
                self?.pendingReply?.task.cancel()
                self?.pendingReply = nil
              }
            }
          } else {
            result = await VerifiedTyping.run(request.text) { authorized() && app.isActive }
          }
          self.reply(c, 200, "\(request.id):\(result)" + (reading ? ":reading" : ""))
          return
        }
        if tool {
          do {
            let request = try JSONDecoder().decode(DesktopTool.self, from: body)
            if request.action == "desktopSize" {
              let monitor = self.tools.monitor
              let ticket = self.ticket
              try await monitor.setDesktop(request.name)
              guard self.ticket == ticket, self.toolsAllowed else {
                throw LinkError.denied
              }
              self.reply(c, 200, String(decoding: try DesktopTool(action: request.action).encoded(), as: UTF8.self))
              return
            }
            var result = try self.tools.run(request)
            if request.action == "health" {
              result.detail += " · " + EncoderMeter.shared.report()
            }
            let response = try result.encoded()
            self.reply(c, 200, String(decoding: response, as: UTF8.self))
          } catch { self.reply(c, 400, "unavailable") }
          return
        }
        // A suspended phone may lose its final bye. Only its own credential
        // can replace a stale session before the normal heartbeat expiry.
        if let name, self.activeName == name, self.peer != nil,
          self.lastBeat.duration(to: .now) > .seconds(6)
        {
          self.stop()
        }
        if self.peer != nil {
          self.reply(c, 409, "busy")
          return
        }
        do {
          let highResolution = client == .phone && fields["x-laptop-quality"] != "reduced"
          self.activeName = name
          if let name {
            self.tools = self.workspace(for: name)
          }
          let response = try await self.begin(
            String(decoding: body, as: UTF8.self), client: client, highResolution: highResolution,
            videoLimit: Int(fields["x-laptop-video-limit"] ?? "") ?? 0,
            sound: client == .phone && fields["x-laptop-audio"] == "opus-v1",
            localCursor: client == .phone && fields["x-laptop-pointer"] == "local-v1")
          self.reply(c, 200, response)
        } catch {
          self.status("Error: \(error.localizedDescription)")
          self.reply(c, 500, "session failed")
        }
      }
    }
  }
  func reply(_ c: NWConnection, _ code: Int, _ body: String) {
    let payload =
      "HTTP/1.1 \(code) Response\r\nConnection: close\r\nCache-Control: no-store\r\nContent-Type: text/plain\r\nContent-Length: \(body.utf8.count)\r\n\r\n"
      + body
    c.send(content: Data(payload.utf8), completion: .contentProcessed { _ in c.cancel() })
  }
  func begin(
    _ offer: String, client: ControlPair.Client, highResolution: Bool, videoLimit: Int, sound: Bool,
    localCursor: Bool
  ) async throws
    -> String
  {
    let p = try Peer(route: .tailnet)
    peer = p
    self.client = client
    lastBeat = .now
    if localCursor {
      p.onPoint = { [weak self, weak p] packet in
        guard let self, let p, self.peer === p, self.controlAllowed,
          packet.isNewer(than: self.lastSequence)
        else { return }
        self.capture?.activity()
        self.lastSequence = packet.sequence
        self.lastPoint = Input.point(packet)
        self.lastMove = .now
      }
    }
    p.onMicrophone = { [weak self, weak p] data in
      guard let self, let p, self.peer === p, self.controlAllowed, self.client == .phone else {
        return
      }
      self.microphone?.receive(data)
    }
    p.onMessage = { [weak self, weak p] data in
      MainActor.assumeIsolated {
        guard let self, let p, self.peer === p else { return }
        switch String(decoding: data, as: UTF8.self) {
        case "bye": self.stop()
        case "zoom:on","zoom:off":
          self.capture?.zoomed = data == Data("zoom:on".utf8)
        case let message where message.hasPrefix(Self.typingPrefix):
          let parts = message.split(separator: ":", maxSplits: 2)
          guard parts.count == 3, let id = UUID(uuidString: String(parts[1])) else { return }
          let prefix = "type-result:\(id):"
          guard !self.typing, self.client == .phone, self.controlAllowed else {
            p.send(Data((prefix + "blocked").utf8))
            return
          }
          self.typing = true
          self.capture?.activity()
          Task { @MainActor in
            defer { self.typing = false }
            let result = await VerifiedTyping.run(String(parts[2])) {
              #if TYPING_FIXTURE
              let pid = ProcessInfo.processInfo.environment["LAPTOP_SCRATCH_PID"].flatMap(Int32.init)
              let focused = pid != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
              self.status("Test pid set \(pid != nil) focused \(focused) trusted \(AXIsProcessTrusted())")
              guard parts[2] == "hello there", focused else { return false }
              #endif
              return self.peer === p && self.controlAllowed && self.client == .phone
                && p.connection.connectionState == .connected
            }
            if self.peer === p { p.send(Data((prefix + result).utf8)) }
          }
        case let message where message.hasPrefix("agent-begin:"):
          self.voice(Data(data.dropFirst(12)), peer: p)
        case let message where message.hasPrefix("mic-begin:"):
          self.voice(Data(data.dropFirst(10)), peer: p)
        case let message where message.hasPrefix("mic-stop:"):
          if (self.microphone?.request.id ?? self.pendingID)?.uuidString
            == String(message.dropFirst(9))
          {
            self.endMicrophone()
          }
        case let message where message.hasPrefix("display-fps:"):
          if let fps = Int(message.dropFirst(12)), (0...240).contains(fps) {
            self.capture?.feedback(fps)
          }
        case "energy:on", "energy:off":
          self.capture?.saveEnergy = data == Data("energy:on".utf8)
        case "ping":
          self.lastBeat = .now
          p.send(Data("pong".utf8))
        case "request-input":
          if self.controlAllowed {
            p.send(Data("enabled".utf8))
            if self.toolsAllowed { p.send(Data("ticket:\(self.ticket)".utf8)) }
            return
          }
          self.enablePairedControl()
        case let request where request.hasPrefix("alerts-") || request.hasPrefix("push"):
          self.banners.request(request, from: p)
        default:
          guard let cmd = try? JSONDecoder().decode(LabInput.self, from: data), cmd.acceptable
          else { return }
          if self.controlAllowed {
            self.capture?.activity()
            Input.apply(cmd, at: self.lastPoint)
          } else {
            p.send(Data("blocked".utf8))
          }
        }
      }
    }
    p.onState = { [weak self, weak p] state in
      Task { @MainActor in
        guard let self, let p, self.peer === p else { return }
        switch state {
        case .connected: self.enablePairedControl()
        case .closed, .failed: self.stop()
        case .disconnected:
          if let mic = self.microphone {
            p.send(Data("mic-failed:\(mic.request.id)".utf8))
          }
          self.endMicrophone()
          self.uncover()
          if self.controlAllowed { Input.apply(.up) }
          try? await Task.sleep(for: .seconds(5))
          if self.peer === p && p.connection.connectionState == .disconnected { self.stop() }
        default: break
        }
      }
    }
    do {
      let sdp = try await p.answer(offer, highResolution: highResolution)
      let pump = Capture(p, sound: sound, highResolution: highResolution, videoLimit: videoLimit, localCursor: localCursor)
      guard peer === p else { throw LinkError.denied }
      if client == .phone {
        do { try await tools.monitor.restoreDesktop() }
        catch { status("Could not restore the saved phone desktop") }
        guard peer === p else { throw LinkError.denied }
      }
      Input.selectedDisplay = tools.monitor.screenID
      pump.onFailure = { [weak self, weak pump] in
        guard let self, let pump, self.capture === pump else { return }
        self.uncover()
        pump.onFailure = { [weak self, weak pump] in
          if let self, let pump, self.capture === pump { self.stop() }
        }
        Task {
          await pump.stop()
          guard self.capture === pump else { return }
          do {
            try await pump.start()
            if self.capture !== pump { await pump.stop() }
          } catch { if self.capture === pump { self.stop() } }
        }
      }
      capture = pump
      try await pump.start()
      guard peer === p else {
        await pump.stop()
        throw LinkError.denied
      }
      lastBeat = .now
      if localCursor { startCursor(p) }
      monitor(p)
      return sdp
    } catch {
      if peer === p { stop() }
      throw error
    }
  }
  private func monitor(_ active: Peer) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self, weak active] in
      guard let self, let active, self.peer === active else { return }
      if self.lastBeat.duration(to: .now) > .seconds(self.client == .phone ? 18 : 90) {
        self.stop()
      } else {
        self.monitor(active)
      }
    }
  }
  func stop() {
    tools.dock.closeMenu()
    endMicrophone()
    uncover()
    ticket = UUID().uuidString
    cursorTask?.cancel()
    cursorTask = nil
    lastSequence = 0
    lastPoint = nil
    banners.detach()
    if controlAllowed { Input.apply(.up) }
    client = nil
    Input.selectedDisplay = nil
    activeName = nil
    tools = DesktopTools()
    toolsAllowed = false
    controlAllowed = false
    let prior = capture
    capture = nil
    peer?.close()
    peer = nil
    Task { await prior?.stop() }
    status("Ready for paired phones")
  }
}
