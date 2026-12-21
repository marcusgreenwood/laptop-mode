#if DEBUG
import AVFoundation

// Exercise the phone encoder and Mac loopback without opening a physical mic or agent.
@MainActor final class VoiceRouteProbe {
    private let request = VoiceRequest(id: UUID(), mode: .microphone, code: "", modifiers: [])
    private var started = false
    private var ready = false
    private var acknowledged = false

    func receive(_ message: String) {
        if message == "mic-ready:\(request.id)" { ready = true }
        if message == "mic-ack:\(request.id)" { acknowledged = true }
    }

    func run(_ peer: Peer, tools: Bool) async {
        guard !started else { return }
        started = true
        var sent = 0
        defer {
            let report = "\(Date()) ready=\(ready) packets=\(sent) acknowledged=\(acknowledged) tools=\(tools)"
            try? report.write(to: URL.documentsDirectory.appending(path: "voice-route.txt"),
                              atomically: true, encoding: .utf8)
        }
        guard let source = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: 960),
              let samples = buffer.floatChannelData?[0], let converter = VoicePackets(source),
              let data = try? JSONEncoder().encode(request),
              peer.send(Data("mic-begin:".utf8) + data) else { return }
        defer { _ = peer.send(Data("mic-stop:\(request.id)".utf8)) }
        for _ in 0..<100 where !ready && !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard ready else { return }
        buffer.frameLength = 960
        for i in 0..<960 { samples[i] = 0.12 * sin(Float(i) * Float.pi / 24) }
        for _ in 0..<31 {
            guard !Task.isCancelled else { return }
            converter.push(buffer) { pcm in
                if let packet = request.packet(pcm), peer.sendMicrophone(packet) { sent += 1 }
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }
}
#endif
