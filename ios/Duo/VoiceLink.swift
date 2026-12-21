import AVFoundation
import Speech
import SwiftUI

@MainActor final class VoiceLink: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var live = false
    @Published private(set) var caption = ""
    @Published private(set) var status = ""
    private var request: VoiceRequest?
    private weak var peer: Peer?
    private var engine: AVAudioEngine?
    private var previous: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var interruption: NSObjectProtocol?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var timer: Task<Void, Never>?
    private var lastAck = ContinuousClock.now
    private var captionUnavailable = false
    private var lastSent = ContinuousClock.now
    private var wantsCaptions = false
    private var captionAccess = false
    private(set) var duplex = false
    private var armed = false

    func start(_ voice: VoiceRequest, peer: Peer, captions: Bool) {
        guard !active, voice.valid else { return }
        self.peer = peer
        request = voice
        duplex =
            voice.target == nil
            ? UserDefaults.standard.bool(forKey: "voiceDuplex")
            : (UserDefaults.standard.object(forKey: "agentDuplex") as? Bool ?? true)
        active = true
        caption = ""
        status = "Preparing microphone…"
        timer = Task { [weak self, weak peer] in
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard let self, self.request?.id == voice.id else { return }
            guard allowed else {
                stop("Allow microphone access in Settings.")
                return
            }
            var authorized = false
            if captions {
                let result = await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
                }
                authorized = result == .authorized
            }
            guard self.request?.id == voice.id else { return }
            wantsCaptions = captions
            captionAccess = authorized
            for _ in 0..<20 where UIApplication.shared.applicationState != .active {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
            guard UIApplication.shared.applicationState == .active,
                let peer, peer.microphoneReady, let data = try? JSONEncoder().encode(voice),
                peer.send(Data((voice.target == nil ? "mic-begin:" : "agent-begin:").utf8) + data)
            else {
                stop("Microphone channel unavailable. Reconnect to Laptop Host.")
                return
            }
            armed = true
            status = voice.target.map { "Opening " + $0.name + "…" } ?? "Checking Mac audio…"
            do { try await Task.sleep(for: .seconds(voice.target == nil ? 5 : 12)) } catch { return }
            if self.request?.id == voice.id && !live {
                stop("No microphone response. Update Laptop Host and reconnect.")
            }
        }
    }

    func receive(_ value: String) {
        guard let request, armed else { return }
        let id = request.id
        switch value {
        case "mic-ready:\(id)" where !live:
            do { try record(request) } catch { stop("Couldn’t start the phone microphone.") }
        case "mic-ack:\(id)" where live:
            lastAck = .now
            let label =
                (request.target.map { $0.name + " · " } ?? "")
                + (captionUnavailable ? "Mic on · captions unavailable" : "Mic on")
            if status != label { status = label }
        case "mic-button:\(id)": stop("No voice button found. Choose the app’s shortcut in Mac → Actions.")
        case "mic-route:\(id)": stop("Couldn’t switch the Mac microphone. Check BlackHole 2ch.")
        case "mic-permission:\(id)": stop("Check the Mac connection and Accessibility access.")
        case "mic-focus:\(id)": stop("The agent didn’t come forward. Check the Mac and retry.")
        case "mic-launch:\(id)": stop("Couldn’t open this app. Choose another in Mac → Actions.")
        case "mic-unavailable:\(id)": stop("Check BlackHole 2ch and Accessibility on the Mac.")
        case "mic-failed:\(id)": stop("Mac audio stopped. Check the input and try again.")
        default: break
        }
    }

    private func record(_ voice: VoiceRequest) throws {
        guard UIApplication.shared.applicationState == .active else {
            stop()
            return
        }
        let session = AVAudioSession.sharedInstance()
        previous = (session.category, session.mode, session.categoryOptions)
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
        try session.setActive(true)
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0, let packets = VoicePackets(format) else {
            stop("No compatible phone microphone.")
            return
        }
        let speech = speechRequest(voice.id)
        captionUnavailable = speech == nil && wantsCaptions
        status = "Connecting microphone…"
        self.engine = engine
        input.installTap(onBus: 0, bufferSize: 960, format: format) { [weak self] buffer, _ in
            speech?.append(buffer)
            let arrived = ContinuousClock.now
            packets.push(buffer) { pcm in
                guard let packet = voice.packet(pcm) else { return }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.request?.id == voice.id, self.live,
                        arrived.duration(to: .now) < .milliseconds(200)
                    else { return }
                    if self.peer?.sendMicrophone(packet) == true { self.lastSent = .now }
                }
            }
        }
        interruption = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                if self?.request?.id == voice.id { self?.stop("Microphone interrupted.") }
            }
        }
        try engine.start()
        live = true
        timer?.cancel()
        lastSent = .now
        lastAck = .now
        let began = ContinuousClock.now
        timer = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self, self.request?.id == voice.id else { return }
                if self.lastSent.duration(to: .now) > .seconds(1) || self.lastAck.duration(to: .now) > .seconds(3)
                {
                    self.stop("Audio connection lost.")
                    return
                }
                if began.duration(to: .now) > .seconds(60) {
                    self.stop("One-minute microphone limit reached.")
                    return
                }
            }
        }
    }

    private func speechRequest(_ id: UUID) -> SFSpeechAudioBufferRecognitionRequest? {
        guard wantsCaptions, captionAccess, let recognizer = SFSpeechRecognizer(locale: .current),
            recognizer.isAvailable, recognizer.supportsOnDeviceRecognition
        else { return nil }
        self.recognizer = recognizer
        let speech = SFSpeechAudioBufferRecognitionRequest()
        speech.requiresOnDeviceRecognition = true
        speech.shouldReportPartialResults = true
        speech.addsPunctuation = true
        recognition = recognizer.recognitionTask(with: speech) { [weak self] result, error in
            let words = result?.bestTranscription.formattedString
            Task { @MainActor in
                guard let self, self.request?.id == id else { return }
                if let words { self.caption = String(words.suffix(180)) }
                if error != nil { self.captionUnavailable = true }
            }
        }
        return speech
    }

    func stop(_ message: String = "") {
        guard let request else {
            status = message
            caption = ""
            return
        }
        self.request = nil
        timer?.cancel()
        timer = nil
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        if armed { peer?.send(Data("mic-stop:\(request.id)".utf8)) }
        armed = false
        peer = nil
        if let (category, mode, options) = previous {
            let audio = AVAudioSession.sharedInstance()
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            try? audio.setCategory(category, mode: mode, options: options)
            previous = nil
        }
        live = false
        active = false
        caption = ""
        status = message
    }
}
