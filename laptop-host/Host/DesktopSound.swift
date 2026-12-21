import AVFoundation

// ScreenCaptureKit delivers planar Float32 PCM. Accumulate exactly one 20 ms
// Opus packet per conversion, independent of the capture callback's block size.
final class DesktopSound {
  private let converter: AVAudioConverter
  private let pcm: AVAudioPCMBuffer
  private let packet: AVAudioCompressedBuffer

  init?() {
    guard let input = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2),
      let output = AVAudioFormat(settings: [
        AVFormatIDKey: kAudioFormatOpus,
        AVSampleRateKey: 48000, AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 128000,
      ]),
      let encoder = AVAudioConverter(from: input, to: output),
      let buffer = AVAudioPCMBuffer(pcmFormat: input, frameCapacity: 960)
    else { return nil }
    encoder.bitRate = 128000
    converter = encoder
    pcm = buffer
    packet = AVAudioCompressedBuffer(format: output, packetCapacity: 1, maximumPacketSize: 4096)
  }

  func push(_ sample: CMSampleBuffer, send: (Data) -> Void) {
    guard let desc = sample.formatDescription, let format = desc.audioStreamBasicDescription,
      format.mSampleRate == 48000, format.mChannelsPerFrame == 2,
      format.mFormatID == kAudioFormatLinearPCM,
      format.mFormatFlags & kAudioFormatFlagIsFloat != 0,
      format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0,
      let channels = pcm.floatChannelData
    else { return }
    try? sample.withAudioBufferList { buffers, _ in
      guard buffers.count == 2, let left = buffers[0].mData, let right = buffers[1].mData else {
        return
      }
      var offset = 0
      let count = min(
        sample.numSamples, Int(min(buffers[0].mDataByteSize, buffers[1].mDataByteSize)) / 4)
      while offset < count {
        let start = Int(pcm.frameLength)
        let n = min(960 - start, count - offset)
        channels[0].advanced(by: start).update(
          from: left.assumingMemoryBound(to: Float.self) + offset, count: n)
        channels[1].advanced(by: start).update(
          from: right.assumingMemoryBound(to: Float.self) + offset, count: n)
        offset += n
        pcm.frameLength += UInt32(n)
        guard pcm.frameLength == 960 else { continue }
        var supplied = false
        var error: NSError?
        packet.packetCount = 0
        packet.byteLength = 0
        let status = converter.convert(to: packet, error: &error) { [pcm] _, flag in
          flag.pointee = supplied ? .noDataNow : .haveData
          defer { supplied = true }
          return supplied ? nil : pcm
        }
        pcm.frameLength = 0
        if status != .error, packet.packetCount == 1, packet.byteLength > 0 {
          send(Data(bytes: packet.data, count: Int(packet.byteLength)))
        }
      }
    }
  }
}
