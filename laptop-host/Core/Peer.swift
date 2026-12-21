import Foundation
import WebRTC

enum LinkError: Error { case negotiation, timedOut, noRoute, noVideo, busy, denied, noDisplay }
enum Route {
  case loopback, tailnet

  func filter(_ sdp: String, requireAddress: Bool = true) throws -> String {
    var count = 0
    let lines = sdp.components(separatedBy: .newlines).filter { !$0.isEmpty }.filter { line in
      guard line.hasPrefix("a=candidate:") else { return true }
      let fields = line.split(separator: " ")
      guard fields.count >= 8, fields[2].lowercased() == "udp", fields[7] == "host" else {
        return false
      }
      let parts = fields[4].split(separator: ".")
      let valid =
        self == .loopback
        ? fields[4] == "127.0.0.1"
        : parts.count == 4 && parts[0] == "100" && (64...127).contains(Int(parts[1]) ?? -1)
      if valid { count += 1 }
      return valid
    }
    if count == 0 && requireAddress { throw LinkError.noRoute }
    return lines.joined(separator: "\r\n") + "\r\n"
  }
}

final class Peer: NSObject, RTCPeerConnectionDelegate, RTCDataChannelDelegate {
  private static let factory: RTCPeerConnectionFactory = {
    #if os(macOS)
    // M158 exposes field trials through the global initializer in its Swift bridge.
    // Request interactive playout instead of allowing a long queue after idle periods.
    RTCInitFieldTrialDictionary(["WebRTC-ForceSendPlayoutDelay": "min_ms:0,max_ms:0"])
    #endif
    RTCInitializeSSL()
    let f = RTCPeerConnectionFactory(
      encoderFactory: DesktopEncoderFactory(),
      decoderFactory: DesktopDecoderFactory())
    let options = RTCPeerConnectionFactoryOptions()
    options.ignoreLoopbackNetworkAdapter = false
    options.ignoreVPNNetworkAdapter = false
    f.setOptions(options)
    return f
  }()
  private let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
  private(set) var connection: RTCPeerConnection!
  private var channel: RTCDataChannel?
  private var microphone: RTCDataChannel?
  var onMicrophone: ((Data) -> Void)?
  var microphoneReady: Bool { microphone?.readyState == .open }
  func sendMicrophone(_ packet:Data) -> Bool {
    guard let microphone, microphoneReady, packet.count == VoiceRequest.size,
          microphone.bufferedAmount < UInt64(VoiceRequest.size * 4) else { return false }
    return microphone.sendData(RTCDataBuffer(data:packet,isBinary:true))
  }
  var onSound: ((Data) -> Void)?
  private var sound: RTCDataChannel?
  func sendSound(_ packet:Data) {
    guard let sound, sound.readyState == .open, sound.bufferedAmount < 2048 else { return }
    sound.sendData(RTCDataBuffer(data:packet,isBinary:true))
  }
  private var hover: RTCDataChannel?
  var onPoint: ((PointerPacket) -> Void)?
  private var videoSender: RTCRtpSender?
  private var videoSource: RTCVideoSource?
  private var capturer: RTCVideoCapturer?
  var onTrack: ((RTCVideoTrack) -> Void)?
  var onMessage: ((Data) -> Void)?
  var onState: ((RTCPeerConnectionState) -> Void)?
  let route: Route
  init(route: Route) throws {
    self.route = route
    super.init()
    let config = RTCConfiguration()
    config.sdpSemantics = .unifiedPlan
    config.tcpCandidatePolicy = .disabled
    config.bundlePolicy = .maxBundle
    config.iceServers = []
    guard
      let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: self)
    else { throw LinkError.negotiation }
    connection = pc
  }
  func close() {
    microphone?.delegate = nil
    sound?.delegate = nil
    hover?.delegate = nil
    channel?.delegate = nil
    connection.delegate = nil
    connection.close()
  }
  private func local(_ description: RTCSessionDescription, requireAddress: Bool) async throws
    -> String
  {
    try await connection.setLocalDescription(description)
    for _ in 0..<150 {
      if connection.iceGatheringState == .complete { break }
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    guard let sdp = connection.localDescription?.sdp else { throw LinkError.negotiation }
    return try route.filter(sdp, requireAddress: requireAddress)
  }
  func offer(label: String) async throws -> String {
    let receive = RTCRtpTransceiverInit()
    receive.direction = .recvOnly
    guard connection.addTransceiver(of: .video, init: receive) != nil else {
      throw LinkError.noVideo
    }
    channel = connection.dataChannel(forLabel: label, configuration: RTCDataChannelConfiguration())
    channel?.delegate = self
    if label == "laptop.v1" {
      let options = RTCDataChannelConfiguration()
      options.isOrdered = false
      options.maxRetransmits = 0
      hover = connection.dataChannel(forLabel:"pointer.v1",configuration:options)
      hover?.delegate = self
      let mic = RTCDataChannelConfiguration()
      mic.isOrdered = true
      mic.maxRetransmits = 0
      microphone = connection.dataChannel(forLabel:"microphone.v1",configuration:mic)
      microphone?.delegate = self
      if onSound != nil {
        let audio = RTCDataChannelConfiguration()
        audio.isOrdered = true
        audio.maxRetransmits = 0
        sound = connection.dataChannel(forLabel:"opus.v1",configuration:audio)
        sound?.delegate = self
      }
    }
    return try await local(connection.offer(for: constraints), requireAddress: false)
  }
  func accept(_ answer: String) async throws {
    try await connection.setRemoteDescription(
      RTCSessionDescription(type: .answer, sdp: route.filter(answer)))
  }
  func answer(_ offer: String, highResolution: Bool = false) async throws -> String {
    let source = Self.factory.videoSource(forScreenCast: true)
    videoSource = source
    capturer = RTCVideoCapturer(delegate: source)
    let track = Self.factory.videoTrack(with: source, trackId: "desktop")
    let incoming = try route.filter(offer, requireAddress: false)
    try await connection.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: incoming))
    guard let sender = connection.add(track, streamIds: ["screen"]) else { throw LinkError.noVideo }
    let response = try await local(connection.answer(for: constraints), requireAddress: true)
    videoSender = sender
    configureVideo(highResolution: highResolution)
    return response
  }
  func configureVideo(highResolution: Bool) {
    guard let sender = videoSender else { return }
    let parameters = sender.parameters
    if highResolution {
      parameters.degradationPreference = NSNumber(
        value: RTCDegradationPreference.maintainResolution.rawValue)
    }
    for enc in parameters.encodings {
      enc.maxBitrateBps = highResolution ? 18_000_000 : 5_000_000
      enc.maxFramerate = highResolution ? 60 : 30
    }
    sender.parameters = parameters
    if highResolution {
      // Sparse desktop changes can drive the bandwidth estimate below the
      // cost of the first detailed frame. Keep pacing headroom on the HD
      // profile. Unchanged desktops still only send changed frames.
      connection.setBweMinBitrateBps(8_000_000, currentBitrateBps: 12_000_000, maxBitrateBps: 18_000_000)
    } else {
      // Release the HD pacing floor as well as the sender cap.
      connection.setBweMinBitrateBps(0, currentBitrateBps: 2_500_000, maxBitrateBps: 5_000_000)
    }
  }
  func push(_ buffer: CVPixelBuffer, at ns: Int64) {
    guard let capturer else { return }
    let frame = RTCVideoFrame(
      buffer: RTCCVPixelBuffer(pixelBuffer: buffer), rotation: ._0, timeStampNs: ns)
    videoSource?.capturer(capturer, didCapture: frame)
  }
  @discardableResult func send(_ data: Data) -> Bool {
    guard let channel, channel.readyState == .open, channel.bufferedAmount < 32768 else {
      return false
    }
    return channel.sendData(RTCDataBuffer(data: data, isBinary: false))
  }
  // Position snapshots are disposable. Clicks, dragging, and final positions
  // always go over the ordered control channel.
  var hoverReady: Bool { hover?.readyState == .open }
  @discardableResult func sendPoint(_ point: PointerPacket, reliable: Bool) -> Bool {
    let fast = !reliable && hoverReady
    guard let output = fast ? hover : channel, output.readyState == .open,
          output.bufferedAmount < (fast ? 256 : 32768) else { return false }
    return output.sendData(RTCDataBuffer(data: point.bytes, isBinary:true))
  }
  func peerConnection(_ pc: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
    DispatchQueue.main.async { [weak self] in
      guard let self else {return}
      switch dataChannel.label {
      case "laptop.v1" where self.channel == nil: self.channel = dataChannel
      case "microphone.v1" where self.microphone == nil: self.microphone = dataChannel
      case "opus.v1" where self.sound == nil: self.sound = dataChannel
      case "pointer.v1" where self.hover == nil: self.hover = dataChannel
      default: return
      }
      dataChannel.delegate = self
    }
  }
  func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
    guard buffer.data.count <= 4096 else { return }
    if channel.label == "microphone.v1" {
      if buffer.isBinary && buffer.data.count == VoiceRequest.size {
        DispatchQueue.main.async { [weak self] in self?.onMicrophone?(buffer.data) }
      }
      return
    }
    if channel.label == "opus.v1" {
      if buffer.isBinary, (1...1275).contains(buffer.data.count) {
        DispatchQueue.main.async { [weak self] in self?.onSound?(buffer.data) }
      }
      return
    }
    if buffer.isBinary {
      guard let point = PointerPacket(buffer.data) else { return }
      DispatchQueue.main.async { [weak self] in self?.onPoint?(point) }
    } else if channel.label == "laptop.v1" || channel.label == "input" {
      DispatchQueue.main.async { [weak self] in self?.onMessage?(buffer.data) }
    }
  }
  func peerConnection(
    _ pc: RTCPeerConnection, didAdd receiver: RTCRtpReceiver, streams: [RTCMediaStream]
  ) {
    if let track = receiver.track as? RTCVideoTrack {
      DispatchQueue.main.async { [weak self] in self?.onTrack?(track) }
    }
  }
  func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCPeerConnectionState) {
    DispatchQueue.main.async { [weak self] in self?.onState?(state) }
  }
  func dataChannelDidChangeState(_ channel: RTCDataChannel) {}
  func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCSignalingState) {}
  func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCIceGatheringState) {}
  func peerConnection(_ pc: RTCPeerConnection, didChange state: RTCIceConnectionState) {}
  func peerConnection(_ pc: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
  func peerConnection(_ pc: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
  func peerConnectionShouldNegotiate(_ pc: RTCPeerConnection) {}
  func peerConnection(_ pc: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
  func peerConnection(_ pc: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
}

// Separate from the legacy viewer's input protocol.
enum LabInput: Codable, Equatable {
  case move(Int, Int)
  case click, down, up
  case wheel(Int, Int)
  case press(Int, [String])
  case key(String, [String])
  case text(String)
  case delete, enter
  static func valid(_ mods: [String]) -> Bool {
    mods.count <= 4
      && mods.allSatisfy { ["MetaLeft", "AltLeft", "ControlLeft", "ShiftLeft"].contains($0) }
  }
  var acceptable: Bool {
    switch self {
    case .key(let code, let mods): return Self.keyCodes[code] != nil && Self.valid(mods)
    case .press(let button, let mods): return [0, 2].contains(button) && Self.valid(mods)
    case .wheel(let x, let y), .move(let x, let y):
      return (-300...300).contains(x) && (-300...300).contains(y)
    case .text(let text):
      return (1...128).contains(text.utf16.count)
        && !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    default: return true
    }
  }
}

extension LabInput {
  static let keyCodes: [String: UInt16] = [
    "F1":122, "F2":120, "F3":99, "F4":118, "F5":96, "F6":97,
    "F7":98, "F8":100, "F9":101, "F10":109, "F11":103, "F12":111,
    "F13":105, "F14":107, "F15":113, "F16":106, "F17":64, "F18":79, "F19":80, "F20":90,
    "KeyA": 0, "KeyS": 1, "KeyD": 2, "KeyF": 3, "KeyH": 4, "KeyG": 5, "KeyZ": 6, "KeyX": 7,
    "KeyC": 8, "KeyV": 9, "KeyB": 11,
    "KeyQ": 12, "KeyW": 13, "KeyE": 14, "KeyR": 15, "KeyY": 16, "KeyT": 17, "Digit1": 18,
    "Digit2": 19, "Digit3": 20,
    "Digit4": 21, "Digit6": 22, "Digit5": 23, "Equal": 24, "Digit9": 25, "Digit7": 26, "Minus": 27,
    "Digit8": 28,
    "Digit0": 29, "BracketRight": 30, "KeyO": 31, "KeyU": 32, "BracketLeft": 33, "KeyI": 34,
    "KeyP": 35,
    "Enter": 36, "KeyL": 37, "KeyJ": 38, "Quote": 39, "KeyK": 40, "Semicolon": 41, "Backslash": 42,
    "Comma": 43,
    "Slash": 44, "KeyN": 45, "KeyM": 46, "Period": 47, "Tab": 48, "Space": 49, "Backquote": 50,
    "Backspace": 51,
    "Escape": 53, "Delete": 117, "ArrowLeft": 123, "ArrowRight": 124, "ArrowDown": 125,
    "ArrowUp": 126,
  ]
  static func commands(_ action: String, code: String, delta: CGPoint, button: Int, mods: [String])
    -> [Self]
  {
    let x = Int(max(-300, min(300, delta.x.rounded())))
    let y = Int(max(-300, min(300, delta.y.rounded())))
    switch action {
    case "key": return [.key(code, mods)]
    case "move": return [.move(x, y)]
    case "wheel": return [.wheel(x, y)]
    case "down": return [.down]
    case "up", "release": return [.up]
    case "click", "tap": return [.press(button, mods)]
    case "text":
      var result = [Self]()
      var part = ""
      func flush() {
        if !part.isEmpty {
          result.append(.text(part))
          part = ""
        }
      }
      for char in code {
        if char.isNewline || char == "\t" {
          flush()
          result.append(char == "\t" ? .key("Tab", []) : .enter)
        } else {
          if part.utf16.count + char.utf16.count > 128 { flush() }
          part.append(char)
        }
      }
      flush()
      return result
    default: return []
    }
  }
}

// WebRTC's stock Apple factory advertises level 3.1, too low for a Retina desktop.
// Keep its supported H.264 profiles and packetization modes, negotiate level 5.1.
private func desktopCodecs(_ codecs: [RTCVideoCodecInfo]) -> [RTCVideoCodecInfo] {
  codecs.map { info in
    var parameters = info.parameters
    guard let profile = parameters["profile-level-id"], profile.count == 6 else { return info }
    parameters["profile-level-id"] = String(profile.prefix(4)) + "33"
    return RTCVideoCodecInfo(name: info.name, parameters: parameters)
  }
}
private final class DesktopEncoderFactory: RTCVideoEncoderFactoryH264 {
  #if os(macOS)
  override func createEncoder(_ info: RTCVideoCodecInfo) -> RTCVideoEncoder? {
    guard info.parameters["packetization-mode"] == "1", info.parameters["profile-level-id"]?.hasPrefix("64") == true else { return super.createEncoder(info) }
    return DesktopEncoder(info)
  }
  #endif
  override func supportedCodecs() -> [RTCVideoCodecInfo] { desktopCodecs(super.supportedCodecs()) }
}
private final class DesktopDecoderFactory: RTCVideoDecoderFactoryH264 {
  override func supportedCodecs() -> [RTCVideoCodecInfo] { desktopCodecs(super.supportedCodecs()) }
}

// Eight bytes, network byte order. Absolute coordinates prevent lost packets
// from permanently shifting the pointer. The sequence is shared across channels.
struct PointerPacket: Equatable {
  let sequence: UInt32
  let x: UInt16
  let y: UInt16
  init(_ sequence:UInt32, position:CGPoint) {
    self.sequence = sequence
    x = UInt16((max(0,min(1,position.x))*65535).rounded())
    y = UInt16((max(0,min(1,position.y))*65535).rounded())
  }
  init?(_ data: Data) {
    guard data.count == 8 else { return nil }
    sequence = data.withUnsafeBytes { UInt32(bigEndian:$0.loadUnaligned(as:UInt32.self)) }
    x = data.withUnsafeBytes { UInt16(bigEndian:$0.loadUnaligned(fromByteOffset:4,as:UInt16.self)) }
    y = data.withUnsafeBytes { UInt16(bigEndian:$0.loadUnaligned(fromByteOffset:6,as:UInt16.self)) }
  }
  var bytes:Data {
    var bytes = Data()
    withUnsafeBytes(of:sequence.bigEndian) {bytes.append(contentsOf:$0)}
    withUnsafeBytes(of:x.bigEndian) {bytes.append(contentsOf:$0)}
    withUnsafeBytes(of:y.bigEndian) {bytes.append(contentsOf:$0)}
    return bytes
  }
  func isNewer(than prior:UInt32) -> Bool { Int32(bitPattern:sequence &- prior) > 0 }
  var position:CGPoint { CGPoint(x:CGFloat(x)/65535,y:CGFloat(y)/65535) }
}

struct CursorState: Codable {
  let sequence: UInt32
  let width,height:Int
  let x,y:Double
}

// Short control messages travel reliably. Microphone packets have a separate
// ordered, zero-retransmit channel and are scoped to a single utterance.
struct VoiceTarget: Codable, Equatable {
  let bundleID: String
  let name: String
  let useSystemInput: Bool

  static func matches(_ label: String, start: Bool) -> Bool {
    let text = label.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
    let labels = start
      ? ["voice mode","start voice mode","enter voice mode","open voice mode","use voice mode","start voice conversation","start voice chat","voice chat","start voice"]
      : ["end voice mode","exit voice mode","stop voice mode","end voice conversation","end voice chat","stop voice chat","end voice"]
    return labels.contains(text)
  }
}

struct VoiceRequest: Codable {
  enum Mode: String, Codable { case toggle, hold, startOnly, microphone, voiceButton }
  let id: UUID
  let mode: Mode
  let code: String
  let modifiers: [String]

  var target: VoiceTarget? = nil
  var valid: Bool {
    if let target { guard !target.bundleID.isEmpty && target.bundleID.utf8.count <= 255 && target.name.utf8.count <= 255 else { return false } }
    if mode == .voiceButton { return target != nil }
    return mode == .microphone || (LabInput.keyCodes[code] != nil && LabInput.valid(modifiers)
      && Set(modifiers).count == modifiers.count)
  }
  static let samples = 320
  static let size = 36 + samples * 2
  func packet(_ pcm: Data) -> Data? {
    guard pcm.count == Self.samples * 2 else { return nil }
    return Data(id.uuidString.utf8) + pcm
  }
  func audio(_ packet: Data) -> Data? {
    guard packet.count == Self.size, packet.starts(with:id.uuidString.utf8) else { return nil }
    return Data(packet.dropFirst(36))
  }
}
