import AVFoundation
import WebRTC

// No microphone, keyboard events, desktop capture or audio playback.
@main enum VoiceTests {
  @MainActor static func main() async throws {
    let voice = VoiceRequest(id: UUID(), mode: .hold, code: "Space", modifiers: ["AltLeft"])
    let other = VoiceRequest(id: UUID(), mode: .microphone, code: "", modifiers: [])
    precondition(voice.valid && other.valid)
    let target = VoiceTarget(bundleID: "test.agent", name: "Agent", useSystemInput: true)
    let automatic = VoiceRequest(
      id: UUID(), mode: .voiceButton, code: "", modifiers: [], target: target)
    precondition(automatic.valid)
    let copy = try JSONDecoder().decode(VoiceRequest.self, from: JSONEncoder().encode(automatic))
    precondition(copy.target == target && copy.valid)
    precondition(!VoiceRequest(id: UUID(), mode: .voiceButton, code: "", modifiers: []).valid)
    for label in ["Voice mode", "Start Voice Mode", "  start voice chat  "] {
      precondition(
        VoiceTarget.matches(label, start: true) && !VoiceTarget.matches(label, start: false))
    }
    for label in [
      "Dictate", "Microphone", "Send", "Stop voice mode", "Share voice mode", "Voice settings",
    ] {
      precondition(!VoiceTarget.matches(label, start: true))
    }
    precondition(VoiceTarget.matches("Exit Voice Mode", start: false))
    print("Agent profile and voice button matching passed")
    precondition(!VoiceRequest(id: UUID(), mode: .hold, code: "Other", modifiers: []).valid)
    precondition(!VoiceRequest(id: UUID(), mode: .toggle, code: "Space", modifiers: ["bad"]).valid)
    precondition(voice.packet(Data()) == nil)
    var packets = [Data]()
    for rate in [44100.0, 48000.0] {
      let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
      let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
      let splitter = VoicePackets(format)!
      pcm.frameLength = 1024
      let start = packets.count
      for n in 0..<48 {
        for i in 0..<1024 { pcm.floatChannelData![0][i] = 0.25 * sin(Float(n * 1024 + i) * 0.05) }
        splitter.push(pcm) { bytes in
          precondition(bytes.count == 640)
          let packet = voice.packet(bytes)!
          precondition(voice.audio(packet) == bytes && other.audio(packet) == nil)
          precondition(voice.audio(Data(packet.dropLast())) == nil)
          packets.append(packet)
        }
      }
      let expected = Int(48 * 1024 * 50 / rate)
      precondition(
        abs(packets.count - start - expected) <= 1 && packets.last!.suffix(640).contains { $0 != 0 }
      )
    }
    print("PCM conversion and session checks passed")
    let phone = try Peer(route: .loopback)
    let host = try Peer(route: .loopback)
    defer {
      phone.close()
      host.close()
    }
    var received = [Data]()
    var wrongChannel = false
    host.onPoint = { _ in wrongChannel = true }
    host.onSound = { _ in wrongChannel = true }
    host.onMessage = { _ in wrongChannel = true }
    host.onMicrophone = { received.append($0) }
    let offer = try await phone.offer(label: "laptop.v1")
    try await phone.accept(host.answer(offer))
    for _ in 0..<100 {
      if phone.microphoneReady && host.microphoneReady { break }
      try await Task.sleep(for: .milliseconds(50))
    }
    guard phone.microphoneReady, host.microphoneReady else { throw LinkError.timedOut }
    precondition(!phone.sendMicrophone(Data()))
    for packet in packets.prefix(12) {
      precondition(phone.sendMicrophone(packet))
      try await Task.sleep(for: .milliseconds(20))
    }
    try await Task.sleep(for: .milliseconds(250))
    precondition(!wrongChannel && received == Array(packets.prefix(12)))
    print("12 synthetic microphone packets reached the host over WebRTC with desktop sound off")
  }
}
