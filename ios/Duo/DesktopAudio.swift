import AVFoundation

@MainActor final class DesktopAudio {
  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private let decoder: AVAudioConverter
  private let packet: AVAudioCompressedBuffer
  private var pending = 0
  private var pendingLimit = 8
  private var packets = 0
  private var decoded = 0
  private var audible = 0
  private var played = 0
  private var stopped = false

  init?() {
    guard
      let input = AVAudioFormat(settings: [
        AVFormatIDKey: kAudioFormatOpus,
        AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2,
      ]),
      let output = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2),
      let converter = AVAudioConverter(from: input, to: output)
    else { return nil }
    decoder = converter
    packet = AVAudioCompressedBuffer(format: input, packetCapacity: 1, maximumPacketSize: 1275)
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: output)
  }

  func play(_ data: Data) {
    guard !stopped, (1...1275).contains(data.count) else { return }
    packets += 1
    packet.packetCount = 1
    packet.byteLength = UInt32(data.count)
    data.copyBytes(to: packet.data.assumingMemoryBound(to: UInt8.self), count: data.count)
    packet.packetDescriptions?.pointee = AudioStreamPacketDescription(
      mStartOffset: 0, mVariableFramesInPacket: 960, mDataByteSize: UInt32(data.count))
    guard let pcm = AVAudioPCMBuffer(pcmFormat: decoder.outputFormat, frameCapacity: 960) else {
      return
    }
    var error: NSError?
    var supplied = false
    let result = decoder.convert(to: pcm, error: &error) { [packet] _, flag in
      flag.pointee = supplied ? .noDataNow : .haveData
      defer { supplied = true }
      return supplied ? nil : packet
    }
    guard result != .error, pcm.frameLength > 0 else { return }
    decoded += 1
    if !engine.isRunning {
      do {
        let session = AVAudioSession.sharedInstance()
        if session.category != .playAndRecord {
          try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        }
        try session.setActive(true)
        try engine.start()
        // Played-back completions include hardware delay. Bluetooth
        // output must not consume the whole network jitter allowance.
        pendingLimit = min(40, 8 + Int(ceil(session.outputLatency / 0.02)))
      } catch { return }
    }
    guard pending < pendingLimit else { return }
    pending += 1
    #if DEBUG
      let signal =
        pcm.floatChannelData.map {
          UnsafeBufferPointer(start: $0[0], count: Int(pcm.frameLength)).contains {
            abs($0) > 0.002
          }
        } ?? false
    #endif
    player.scheduleBuffer(pcm, completionCallbackType: .dataPlayedBack) { [weak self] _ in
      Task { @MainActor in
        guard let self, !self.stopped else { return }
        self.pending -= 1
        self.played += 1
        #if DEBUG
          if signal { self.audible += 1 }
        #endif
      }
    }
    if !player.isPlaying && pending >= 2 { player.play() }
  }
  var stats: String {
    "audio packets=\(packets) decoded=\(decoded) played=\(played) signal=\(audible)"
  }
  func stop() {
    stopped = true
    player.stop()
    engine.stop()
  }
}
