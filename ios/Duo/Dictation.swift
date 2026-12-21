import Combine
import AVFoundation
import Speech

@MainActor
final class Dictation: ObservableObject {
    enum Phase { case idle, requesting, listening, finishing }
    @Published private(set) var phase = Phase.idle
    @Published private(set) var text = ""
    @Published var issue: String?
    var active: Bool { phase != .idle }
    let output = PassthroughSubject<String, Never>()
    private var transcript = LiveTranscript()
    private var streaming: Task<Void, Never>?
    private var engine: AVAudioEngine?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var sessionID = UUID()
    private var previousAudio: (AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)?
    private var interruption: NSObjectProtocol?

    private var live = true

    func start(live: Bool = true) {
        guard !active else { return }
        self.live = live
        issue = nil
        transcript = LiveTranscript()
        phase = .requesting
        let id = sessionID
        Task { [self] in
            let permission = await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
            }
            guard id == sessionID else { return }
            guard permission == .authorized else {
                finish("Allow Speech Recognition for Laptop Mode in Settings.")
                return
            }
            let allowed = await AVAudioApplication.requestRecordPermission()
            guard id == sessionID else { return }
            guard allowed else {
                finish("Allow microphone access for Laptop Mode in Settings.")
                return
            }
            guard let recognizer = SFSpeechRecognizer(locale: .current),
                  recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
                finish("On-device dictation is unavailable. Check your iPhone language and Dictation settings.")
                return
            }
            self.recognizer = recognizer
            do {
                let audio = AVAudioSession.sharedInstance()
                previousAudio = (audio.category, audio.mode, audio.categoryOptions)
                try audio.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .mixWithOthers])
                try audio.setActive(true)
                let engine = AVAudioEngine()
                let input = engine.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    finish("No microphone is available.")
                    return
                }
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.requiresOnDeviceRecognition = true
                request.shouldReportPartialResults = true
                request.addsPunctuation = true
                self.request = request
                self.engine = engine
                input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                    request.append(buffer)
                }
                recognition = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    let words = result?.bestTranscription.formattedString
                    let done = result?.isFinal == true || error != nil
                    Task { @MainActor in
                        guard let self, id == self.sessionID else { return }
                        if let words, !words.isEmpty { self.text = words }
                        if done {
                            if error != nil && (self.phase == .listening || !self.live) {
                                self.finish("Recognition stopped. Try again.")
                            } else {
                                self.complete()
                            }
                        }
                    }
                }
                interruption = NotificationCenter.default.addObserver(
                    forName: AVAudioSession.interruptionNotification, object: audio, queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        guard let self, id == self.sessionID else { return }
                        self.finish("Dictation interrupted.")
                    }
                }
                try engine.start()
                beginStreaming()
            } catch {
                finish("Couldn’t start the microphone. Try again.")
            }
        }
    }

    private func beginStreaming() {
        phase = .listening
        guard live else { return }
        streaming = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                guard let self, !Task.isCancelled else { return }
                let chunk = self.transcript.tick(self.text)
                if !chunk.isEmpty { self.output.send(chunk) }
            }
        }
    }

    func beforeEnter() -> String {
        transcript.pressEnter(text)
    }

    private func complete() {
        DictationArchive.add(text)
        let chunk = live ? transcript.flush(text) : text
        if !chunk.isEmpty { output.send(chunk) }
        finish(text.isEmpty ? "No speech recognized. Try again." : nil)
    }

    private func endAudio() {
        if let interruption { NotificationCenter.default.removeObserver(interruption) }
        interruption = nil
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
        request?.endAudio()
        request = nil
        if let (category, mode, options) = previousAudio {
            let audio = AVAudioSession.sharedInstance()
            try? audio.setActive(false, options: .notifyOthersOnDeactivation)
            try? audio.setCategory(category, mode: mode, options: options)
            previousAudio = nil
        }
    }

    func stop() {
        guard phase == .listening else { return }
        phase = .finishing
        endAudio()
        let id = sessionID
        Task { [self] in
            try? await Task.sleep(for: .seconds(2))
            guard sessionID == id else { return }
            if live { complete() }
            else { finish("Couldn’t finalize the voice command. Try again.") }
        }
    }

    private func finish(_ message: String?) {
        streaming?.cancel()
        streaming = nil
        sessionID = UUID()
        endAudio()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        transcript = LiveTranscript()
        text = ""
        issue = message
        phase = .idle
    }

    func cancel() {
        guard active else { return }
        finish(nil)
    }
}
