import Security
import Network
import SwiftUI
import WebRTC


extension HostPair {
    static func paired(_ host:String, importPair:Bool = false) -> Self? {
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"LaptopMode.Host", kSecAttrAccount as String:host]
        #if DEBUG
        let provision = true
        #else
        let provision = importPair
        #endif
        let file = URL.documentsDirectory.appending(path:"LaptopPair.json")
        if provision, let data = try? Data(contentsOf:file),
           let pair = try? JSONDecoder().decode(Self.self,from:data),
           pair.host == host, Endpoint.parse(host)?.host == host,
           pair.token.count == 64, pair.token.allSatisfy({$0.isHexDigit}),
           (try? TrialRoute(pair,port:8443)) != nil {
            if pair.storePairing() {
                try? FileManager.default.removeItem(at:file)
            } else { return nil }
            if importPair { return pair }
        } else if importPair { return nil }
        var item:CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData as String:true]){$1} as CFDictionary,&item) == errSecSuccess,
              let data = item as? Data, let pair = try? JSONDecoder().decode(Self.self,from:data),
              pair.host == host else { return nil }
        return pair
    }

    func storePairing() -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        let query: [String:Any] = [kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"LaptopMode.Host", kSecAttrAccount as String:host]
        let attributes: [String:Any] = [kSecValueData as String:data,
                kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let result = SecItemUpdate(query as CFDictionary,attributes as CFDictionary)
        return result == errSecSuccess || (result == errSecItemNotFound &&
                SecItemAdd(query.merging(attributes){$1} as CFDictionary,nil) == errSecSuccess)
    }

    static func forget(_ host:String) -> Bool {
        if let pair = paired(host), !MacUnlock.remove(pair) { return false }
        let prefs = UserDefaults.standard
        for key in prefs.dictionaryRepresentation().keys where key.hasPrefix("workspace."+host+".") {
            prefs.removeObject(forKey:key)
        }
        let query:[String:Any] = [kSecClass as String:kSecClassGenericPassword,
            kSecAttrService as String:"LaptopMode.Host", kSecAttrAccount as String:host]
        let result = SecItemDelete(query as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { return false }
        DesktopViewport.forget(host)
        for prefix in ["useLaptopHost.","alerts.","push.","autoFit.","agentVoice.","actionsShareWithOpenAI."] {
            UserDefaults.standard.removeObject(forKey:prefix+host)
        }
        return true
    }
    func post(_ path:String, body:Data, ticket:String? = nil) async throws -> (Int,Data) {
        let route = try TrialRoute(self,port:8443)
        guard let url = URL(string:"https://\(host):8443/v1/\(path)") else { throw LinkError.denied }
        var request = URLRequest(url:url)
        request.httpMethod = "POST"
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        request.setValue(path == "session" ? "application/sdp" : "application/json", forHTTPHeaderField:"Content-Type")
        if let ticket { request.setValue(ticket,forHTTPHeaderField:"X-Laptop-Session") }
        if path == "session" {
            let limit = UserDefaults.standard.integer(forKey: NativeDesktop.limitKey)
            request.setValue(String(limit), forHTTPHeaderField: "X-Laptop-Video-Limit")
        }
        if UserDefaults.standard.bool(forKey: NativeDesktop.reducedKey) {
            request.setValue("reduced", forHTTPHeaderField: "X-Laptop-Quality")
        }
        if path == "session" { request.setValue("local-v1", forHTTPHeaderField:"X-Laptop-Pointer") }
        if path == "session", !UserDefaults.standard.bool(forKey:NativeDesktop.muteKey) {
            request.setValue("opus-v1",forHTTPHeaderField:"X-Laptop-Audio")
        }
        request.httpBody = body
        return try await route.request(request)
    }
}

private final class DesktopRenderer: NSObject, RTCVideoRenderer {
    private let view: DesktopSurface
    private var drawn = 0
    private var presented = 0
    private var pending: (RTCVideoFrame, Double)?
    private var stopped = false
    let notify: (Int32, Int32) -> Void
    private let lock = NSLock()
    private var decoded = 0
    private var sampleStart = ProcessInfo.processInfo.systemUptime
    private var maxGap = 0.0
    private var lastFrame: Double?
    func sample() -> (Int, Double, Int, Int, Int) {
        lock.withLock {
            let now = ProcessInfo.processInfo.systemUptime
            defer { decoded = 0; sampleStart = now; maxGap = 0; drawn = 0; presented = 0 }
            return (decoded, now - sampleStart, Int(maxGap * 1000), drawn, presented)
        }
    }
    private var previous: (Int32, Int32) = (0, 0)
    init(view: DesktopSurface, notify: @escaping (Int32, Int32) -> Void) {
        self.view = view
        self.notify = notify
    }
    func setSize(_ size: CGSize) {}
    func renderFrame(_ frame: RTCVideoFrame?) {
        guard let frame else { return }
        let schedule = lock.withLock {
            guard !stopped else { return false }
            let now = ProcessInfo.processInfo.systemUptime
            if let lastFrame { maxGap = max(maxGap, now - lastFrame) }
            lastFrame = now
            decoded += 1
            let schedule = pending == nil
            pending = (frame, now)
            return schedule
        }
        if schedule { DispatchQueue.main.async { [weak self] in self?.drawLatest() } }
    }
    @MainActor private func drawLatest() {
        guard let (frame, arrived) = lock.withLock({ defer { pending = nil }; return pending }) else { return }
        let size = (frame.width, frame.height)
        if previous != size {
            previous = size
            notify(size.0, size.1)
        }
        let submitted = view.submit(frame, arrived: arrived) { [weak self] in
            guard let self else { return }
            self.lock.withLock { self.presented += 1 }
        }
        if submitted { lock.withLock { drawn += 1 } }
    }
    func stop() { lock.withLock { stopped = true; pending = nil } }
}

@MainActor final class NativeDesktop {
    nonisolated static let muteKey = "laptopHostMuted"
    private(set) var audio: DesktopAudio?
    nonisolated static let limitKey = "laptopVideoLongEdge"
    nonisolated static let reducedKey = "laptopHostReducedVideo"
    let view = DesktopSurface()
    private var task: Task<Void,Never>?
    private var peer: Peer?
    private var track: RTCVideoTrack?
    private var first: DesktopRenderer?
    private var lastReply = ContinuousClock.now
    private weak var owner: Remote?

    private var subscription: String?
    func syncAlerts() {
        subscription = nil
        updateAlerts()
    }
    private func updateAlerts() {
        guard let owner, let peer else { return }
        var commands = [owner.alerts ? "alerts-on" : "alerts-off"]
        #if LAPTOP_PUSH
        if owner.alerts && owner.backgroundAlerts {
            if let token = MacAlerts.shared.token { commands.append("push:"+token) }
        } else { commands.append("push-off") }
        #endif
        let signature = commands.joined()
        guard subscription != signature else { return }
        for command in commands where !peer.send(Data(command.utf8)) { return }
        subscription = signature
        #if LAPTOP_PUSH
        if owner.alerts && owner.backgroundAlerts && MacAlerts.shared.token == nil {
            Task { await MacAlerts.shared.register() }
        }
        #endif
    }
    private var network: NWPathMonitor?
    private var expensive = false
    func beginVoice(_ request:VoiceRequest,captions:Bool) {
        guard let owner, owner.ready, owner.inputAllowed, let peer else { return }
        owner.voiceLink.start(request,peer:peer,captions:captions)
    }
    func start(_ remote:Remote, pair:HostPair, retry:Int = 0) {
        stop()
        subscription = nil
        owner = remote
        remote.ticket = nil
        let monitor = NWPathMonitor()
        network = monitor
        monitor.pathUpdateHandler = { [weak self,weak monitor] path in
            Task { @MainActor in
                guard let self, let monitor, self.network === monitor else { return }
                self.expensive = path.isExpensive || path.isConstrained
            }
        }
        monitor.start(queue:DispatchQueue(label:"laptop.network"))
        remote.videoSize = nil
        remote.temporaryLowBandwidth = false
        remote.inputAllowed = false
        let began = ContinuousClock.now
        task = Task { [weak self,weak remote] in
            guard let self, let remote else { return }
            do {
                let p = try Peer(route:.tailnet)
                peer = p
                if !UserDefaults.standard.bool(forKey:Self.muteKey), let output = DesktopAudio() {
                    audio = output
                    p.onSound = { [weak output,weak remote] data in
                        guard let voice = remote?.voiceLink, !voice.active || voice.duplex else { return }
                        output?.play(data)
                    }
                }
                let start = ContinuousClock.now
                let frame = DesktopRenderer(view: view) { [weak self,weak p,weak remote] width, height in
                    guard let self, let p, self.peer === p, let remote else { return }
                    let label = "\(width) × \(height)"
                    remote.videoSize = label
                    #if DEBUG
                    if CommandLine.arguments.contains("-checkVideoSize") {
                        try? label.write(to: URL.documentsDirectory.appending(path: "video-size.txt"), atomically: true, encoding: .utf8)
                    }
                    #endif
                    guard !remote.ready else { return }
                    remote.ready = true
                }
                first = frame
                p.onTrack = { [weak self, weak p] video in
                    guard let self, let p, self.peer === p else { return }
                    self.track = video
                    video.add(frame)
                }
                #if DEBUG
                let probe = CommandLine.arguments.contains("-verifyVoiceRoute") ? VoiceRouteProbe() : nil
                #endif
                p.onMessage = { [weak self, weak p, weak remote] data in
                    guard let self, let p, self.peer === p else { return }
                    switch String(decoding:data,as:UTF8.self) {
                    case let message where message.hasPrefix("type-result:"):
                        let parts = message.split(separator: ":")
                        if parts.count == 3, let id = self.typingID, parts[1] == id.uuidString {
                            self.typingResult = TypingResult(rawValue: String(parts[2])) ?? .unknown
                        }
                    case let message where message.hasPrefix("mic-"): remote?.voiceLink.receive(message)
                        #if DEBUG
                        probe?.receive(message)
                        #endif
                    case let message where message.hasPrefix("cursor:"):
                        guard let state = try? JSONDecoder().decode(CursorState.self, from: Data(data.dropFirst(7))),
                              state.sequence == self.sequence, state.width > 1, state.height > 1 else { return }
                        self.view.desktopWidth = CGFloat(state.width)
                        self.extent = CGSize(width: state.width-1, height: state.height-1)
                        self.cursor = CGPoint(x: state.x, y: state.y)
                        self.view.setPointer(self.cursor)
                    case "quality:low": remote?.temporaryLowBandwidth = true
                    case "quality:hd": remote?.temporaryLowBandwidth = false
                    case "pong":
                        self.lastReply = .now
                    case let value where value.hasPrefix("ticket:"):
                        if let id = UUID(uuidString:String(value.dropFirst(7))) { remote?.ticket = id.uuidString }
                    case "alerts-ready": remote?.alertState = "Forwarding while connected"
                    case "alerts-blocked": remote?.alertState = "Turn on forwarding in the Mac menu."
                    case "push-ready": remote?.alertState = "Background alerts registered"
                    case "push-unavailable": remote?.alertState = "Set up the APNs key on the Mac."
                    case let message where message.hasPrefix("banner:"):
                        if remote?.alerts == true { remote?.banner = String(message.dropFirst(7)) }
                    case "enabled": remote?.inputAllowed = true
                    case "blocked": remote?.voiceLink.stop(); remote?.inputAllowed = false; remote?.ticket = nil
                    default: break
                    }
                }
                let offer = try await p.offer(label:"laptop.v1")
                try Task.checkCancellation()
                let (code,data) = try await pair.post("session",body:Data(offer.utf8))
                try Task.checkCancellation()
                guard code == 200 else { throw code == 409 ? LinkError.busy : LinkError.denied }
                try await p.accept(String(decoding:data,as:UTF8.self))
                try Task.checkCancellation()
                lastReply = .now
                #if DEBUG
                var motionSamples = [String]()
                var trace = [String]()
                var previousDelay = 0.0
                var previousCount = 0.0
                #endif
                var direct = false
                while !Task.isCancelled {
                    #if DEBUG
                    if remote.ready, remote.inputAllowed, p.microphoneReady {
                        await probe?.run(p, tools: remote.ticket != nil)
                    }
                    #endif
                    let (frames, seconds, gap, drawn, presented) = frame.sample()
                    let rate = Int((Double(frames) / max(seconds, 0.001)).rounded())
                    if seconds > 0.5 {
                        if drawn > 0 { direct = true }
                        let displayRate = Int((Double(presented) / seconds).rounded())
                        if remote.ready {
                            let fps = direct ? displayRate : rate
                            p.send(Data("display-fps:\(fps)".utf8))
                        }
                    }
                    #if DEBUG
                    if CommandLine.arguments.contains("-checkVideoSize"), seconds > 0.5, motionSamples.count < 12 {
                        motionSamples.append("\(remote.videoSize ?? "waiting") \(frames) \(seconds)")
                        try? motionSamples.joined(separator:"\n").write(to:URL.documentsDirectory.appending(path:"motion-fps.txt"), atomically:true, encoding:.utf8)
                    }
                    #endif
                    if p.connection.connectionState == .failed || lastReply.duration(to:.now) > .seconds(12) { throw LinkError.timedOut }
                    if !remote.ready && start.duration(to:.now) > .seconds(18) { throw LinkError.noVideo }
                    #if DEBUG
                    if CommandLine.arguments.contains("-checkVideoSize") {
                        let stats = await p.connection.statistics()
                        guard !Task.isCancelled, self.peer === p else { return }
                        for item in stats.statistics.values where item.type == "inbound-rtp" && item.values["kind"] as? String == "video" {
                            let count = (item.values["jitterBufferEmittedCount"] as? NSNumber)?.doubleValue ?? 0
                            let delay = (item.values["jitterBufferDelay"] as? NSNumber)?.doubleValue ?? 0
                            let ms = count > previousCount ? Int(1000 * (delay - previousDelay) / (count - previousCount)) : nil
                            previousDelay = delay
                            previousCount = count
                            let fields = ["frameWidth","frameHeight","framesReceived","framesDecoded","bytesReceived","keyFramesDecoded","framesDropped","packetsLost","freezeCount","totalDecodeTime"]
                            let text = fields.compactMap { k in item.values[k].map { "\(k)=\($0)" } }.joined(separator:" ")
                            try? text.write(to:URL.documentsDirectory.appending(path:"video-stats.txt"),atomically:true,encoding:.utf8)
                            if trace.count < 50 {
                                trace.append("fps=\(rate) gap=\(gap) buffer=\(ms ?? -1) metalTarget=0 drawn=\(drawn) presented=\(presented) seconds=\(seconds) \(text)")
                                try? trace.joined(separator:"\n").write(to:URL.documentsDirectory.appending(path:"burst.txt"),atomically:true,encoding:.utf8)
                            }
                        }
                    }
                    #endif
                    p.send(Data((view.zoomed ? "zoom:on" : "zoom:off").utf8))
                    updateAlerts()
                    let save = UserDefaults.standard.bool(forKey:"autoPower") &&
                        (expensive || ProcessInfo.processInfo.isLowPowerModeEnabled)
                    p.send(Data((save ? "energy:on" : "energy:off").utf8))
                    _ = p.send(Data("ping".utf8))
                    if !remote.inputAllowed || remote.ticket == nil { p.send(Data("request-input".utf8)) }
                    try await Task.sleep(for:.seconds(1))
                }
            } catch {
                guard !Task.isCancelled else { return }
                let attempt = remote.ready && began.duration(to:.now) > .seconds(60) ? 0 : retry
                remote.ready = false
                remote.inputAllowed = false
                remote.ticket = nil
                if attempt < 3 && (error as? LinkError) != .denied {
                        stop()
                    task = Task { [weak self,weak remote] in
                        do { try await Task.sleep(for:.seconds(1 << attempt)) } catch { return }
                        guard let self, let remote, !Task.isCancelled else { return }
                        self.start(remote,pair:pair,retry:attempt+1)
                    }
                    return
                }
                remote.error = (error as? LinkError) == .busy ? "Laptop Host is busy. Stop the other session on your Mac and retry." : "Couldn’t reach Laptop Host. Check the Mac menu bar app, pairing and Tailscale."
                stop()
            }
        }
    }
    private var cursor: CGPoint?
    private var extent = CGSize.zero
    var scrollHeight: CGFloat { extent.height > 0 ? extent.height + 1 : 0 }
    private var sequence: UInt32 = 0
    private var dragging = false
    private var orderedUntil = ContinuousClock.now
    private var pendingPoint: PointerPacket?
    private var settle: Task<Void,Never>?

    private func flushPoint() {
        settle?.cancel()
        if let pendingPoint { peer?.sendPoint(pendingPoint, reliable: true) }
        pendingPoint = nil
    }

    private var typingID: UUID?
    private var typingResult: TypingResult?

    func typeAndReturn(_ text: String) async -> TypingResult {
        guard typingID == nil, let peer, peer.connection.connectionState == .connected else { return .blocked }
        flushPoint()
        let id = UUID()
        typingID = id
        typingResult = nil
        defer { typingID = nil; typingResult = nil }
        #if DEBUG
        let prefix = CommandLine.arguments.contains("-verifyTypingFixture") ? "type-fixture" : "type-return"
        #else
        let prefix = "type-return"
        #endif
        guard peer.send(Data("\(prefix):\(id):\(text)".utf8)) else { return .blocked }
        // Never replay an unacknowledged request, as Return may already have been sent.
        for _ in 0..<100 {
            if let typingResult { return typingResult }
            guard self.peer === peer, !Task.isCancelled else { break }
            try? await Task.sleep(for: .milliseconds(40))
        }
        return .unknown
    }

    func send(_ command: LabInput) {
        guard command.acceptable else { return }
        if case let .move(dx,dy) = command, var position = cursor {
            position.x = max(0,min(1,position.x + CGFloat(dx)/extent.width))
            position.y = max(0,min(1,position.y + CGFloat(dy)/extent.height))
            cursor = position
            view.movePointer(position)
            sequence &+= 1
            let packet = PointerPacket(sequence, position: position)
            let reliable = dragging || ContinuousClock.now < orderedUntil
            peer?.sendPoint(packet, reliable: reliable)
            if !reliable {
                pendingPoint = packet
                settle?.cancel()
                settle = Task { [weak self] in
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                    self?.flushPoint()
                }
            }
            return
        }
        flushPoint()
        if command == .down { dragging = true }
        if command == .up { dragging = false }
        orderedUntil = .now + .milliseconds(100)
        if let bytes = try? JSONEncoder().encode(command) { peer?.send(bytes) }
    }
    func stop() {
        owner?.workspace.drag = false
        owner?.voiceLink.stop()
        network?.cancel()
        network = nil
        settle?.cancel()
        pendingPoint = nil
        sequence = 0
        dragging = false
        cursor = nil
        view.setPointer(nil)
        view.clearWatchSnapshot()
        view.stopRefresh()
        audio?.stop()
        audio = nil
        task?.cancel()
        task = nil
        if let first { track?.remove(first) }
        first?.stop()
        first = nil
        track = nil
        let old = peer
        peer = nil
        if old?.send(Data("bye".utf8)) == true {
            DispatchQueue.main.asyncAfter(deadline:.now()+0.2) { old?.close() }
        } else { old?.close() }
    }
}
