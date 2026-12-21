import AVFoundation

// One tap, two destinations. Recognition stays on the phone. Only bounded
// 20 ms mono packets are handed to WebRTC, never a transcript.
final class VoicePackets: @unchecked Sendable {
    private let converter: AVAudioConverter
    private var bytes = Data()
    init?(_ input: AVAudioFormat) {
        guard
            let mono = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
            let converter = AVAudioConverter(from: input, to: mono)
        else { return nil }
        self.converter = converter
    }
    // Called serially by the input tap.
    func push(_ input: AVAudioPCMBuffer, send: (Data) -> Void) {
        let capacity = ceil(Double(input.frameLength) * 16000 / input.format.sampleRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: UInt32(capacity)) else {
            return
        }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, flag in
            if supplied {
                flag.pointee = .noDataNow
                return nil
            }
            supplied = true
            flag.pointee = .haveData
            return input
        }
        guard status != .error, let samples = out.int16ChannelData?[0] else { return }
        bytes.append(Data(bytes: samples, count: Int(out.frameLength) * 2))
        while bytes.count >= VoiceRequest.samples * 2 {
            send(Data(bytes.prefix(VoiceRequest.samples * 2)))
            bytes.removeFirst(VoiceRequest.samples * 2)
        }
    }
}
