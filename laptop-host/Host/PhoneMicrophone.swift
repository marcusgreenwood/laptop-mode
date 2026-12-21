import AVFoundation
import AppKit
import CoreAudio

// Bind playback only to the loopback output. VoiceAgent manages the
// optional, temporary default input separately.
@MainActor final class PhoneMicrophone {
  private let engine = AVAudioEngine()
  private let player = AVAudioPlayerNode()
  private let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
  private let device: AudioDeviceID
  let request: VoiceRequest
  private var pending = 0
  private var pressed = false
  private var stopped = false
  private var lastAck: ContinuousClock.Instant?
  private var last = ContinuousClock.now
  private var timer: Task<Void, Never>?
  var targetFocused: () -> Bool = { true }
  var acknowledge: (() -> Void)?
  var failed: (() -> Void)?

  static func loopback() -> AudioDeviceID? {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    let system = AudioObjectID(kAudioObjectSystemObject)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else {
      return nil
    }
    var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else {
      return nil
    }
    address.mSelector = kAudioDevicePropertyDeviceUID
    for device in devices {
      var uid: Unmanaged<CFString>?
      size = UInt32(MemoryLayout.size(ofValue: uid))
      if AudioObjectGetPropertyData(device, &address, 0, nil, &size, &uid) == noErr,
        let value = uid?.takeRetainedValue(), value as String == "BlackHole2ch_UID"
      {
        return device
      }
    }
    return nil
  }

  private var routed: Bool {
    guard let unit = engine.outputNode.audioUnit else { return false }
    var actual: AudioDeviceID = 0
    var size = UInt32(MemoryLayout.size(ofValue: actual))
    return AudioUnitGetProperty(
      unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
      0, &actual, &size) == noErr && actual == device
  }

  init?(_ request: VoiceRequest) {
    guard request.valid, let target = Self.loopback() else { return nil }
    self.request = request
    device = target
    var selected = target
    guard let unit = engine.outputNode.audioUnit,
      AudioUnitSetProperty(
        unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
        &selected, UInt32(MemoryLayout.size(ofValue: selected))) == noErr, routed
    else { return nil }
    engine.attach(player)
    engine.connect(player, to: engine.mainMixerNode, format: format)
    do { try engine.start() } catch { return nil }
    guard routed else {
      engine.stop()
      return nil
    }
    player.play()
    timer = Task { [weak self] in
      let start = ContinuousClock.now
      while !Task.isCancelled {
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        guard let self else { return }
        if !self.engine.isRunning || !self.routed || !AXIsProcessTrusted()
          || self.last.duration(to: .now) > .seconds(self.pressed ? 2 : 5)
          || start.duration(to: .now) > .seconds(65)
        {
          self.stop()
          self.failed?()
          return
        }
      }
    }
  }

  private func key(_ down: Bool) {
    guard let code = LabInput.keyCodes[request.code],
      let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
    else { return }
    var flags: CGEventFlags = []
    if request.modifiers.contains("MetaLeft") { flags.insert(.maskCommand) }
    if request.modifiers.contains("AltLeft") { flags.insert(.maskAlternate) }
    if request.modifiers.contains("ControlLeft") { flags.insert(.maskControl) }
    if request.modifiers.contains("ShiftLeft") { flags.insert(.maskShift) }
    event.flags = flags
    event.post(tap: .cghidEventTap)
  }

  func receive(_ packet: Data) {
    guard !stopped, let data = request.audio(packet), engine.isRunning, routed,
      pending < 6, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 320),
      let channel = buffer.floatChannelData?[0]
    else { return }
    last = .now
    if !pressed {
      guard targetFocused() else {
        stop()
        failed?()
        return
      }
      pressed = true
      if request.mode == .hold {
        key(true)
      } else if request.mode == .toggle || request.mode == .startOnly {
        Input.apply(.key(request.code, request.modifiers))
      }
    }
    buffer.frameLength = 320
    data.withUnsafeBytes { raw in
      for i in 0..<320 {
        channel[i] = Float(raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) / 32768
      }
    }
    if lastAck.map({ $0.duration(to: .now) >= .seconds(1) }) ?? true {
      lastAck = .now
      acknowledge?()
    }
    pending += 1
    player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
      Task { @MainActor in self?.pending -= 1 }
    }
  }

  func stop() {
    guard !stopped else { return }
    stopped = true
    timer?.cancel()
    player.stop()
    engine.stop()
    if pressed && request.mode == .hold { key(false) }
    if pressed && request.mode == .toggle && targetFocused() {
      Input.apply(.key(request.code, request.modifiers))
    }
  }
}
