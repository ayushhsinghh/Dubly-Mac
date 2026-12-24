import AppKit
import AVFoundation
import AudioBridge

struct Issue: LocalizedError {
    let message: String
    init(_ text: String) { message = text }
    var errorDescription: String? { message }
}

enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject)
    static func address(_ key: UInt32) -> AudioObjectPropertyAddress {
        .init(mSelector: key, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
    static func read<T>(_ id: UInt32, _ key: UInt32, _ value: inout T) -> Bool {
        var a = address(key), size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0) == noErr
        }
    }
    static var output: UInt32 {
        var device: UInt32 = 0
        _ = read(system, kAudioHardwarePropertyDefaultOutputDevice, &device)
        return device
    }
    static func object(for pid: pid_t) -> UInt32 {
        var pid = pid, id: UInt32 = 0, size: UInt32 = 4
        var a = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        guard AudioObjectGetPropertyData(system, &a, 4, &pid, &size, &id) == noErr else { return 0 }
        return id
    }
    struct Source: Identifiable, Equatable {
        let id: Int32
        let name: String
    }
    static func sources() -> [Source] {
        var key = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &key, 0, nil, &size) == 0, size > 0 else { return [] }
        var ids = [UInt32](repeating: 0, count: Int(size)/4)
        guard AudioObjectGetPropertyData(system, &key, 0, nil, &size, &ids) == 0 else { return [] }
        return ids.compactMap { id -> Source? in
            var pid: pid_t = 0, active: UInt32 = 0
            guard read(id, kAudioProcessPropertyPID, &pid), pid > 0, pid != getpid(),
                  read(id, kAudioProcessPropertyIsRunningOutput, &active), active != 0 else { return nil }
            let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "Audio process"
            return Source(id: pid, name: "\(name) · \(pid)")
        }.sorted { $0.name < $1.name }
    }
}

final class Ring: @unchecked Sendable {
    let raw: OpaquePointer
    init(_ count: UInt32, channels: UInt32) throws {
        guard let p = pipeNew(count, channels) else { throw Issue("Audio memory unavailable.") }
        raw = p
    }
    deinit { pipeFree(raw) }
    func node(_ format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: format) { [self] _, _, frames, buffers in
            pipePull(raw, buffers, frames)
            return noErr
        }
    }
}

final class InputConverter {
    let input: AVAudioPCMBuffer
    private let converted: AVAudioPCMBuffer
    private let converter: AVAudioConverter
    private let noise: OpaquePointer?

    init(rate: Double, model: String?) throws {
        guard (8000...384000).contains(rate),
              let mono = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let pcm = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false),
              let input = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: UInt32(rate / 50)),
              let result = AVAudioPCMBuffer(pcmFormat: pcm, frameCapacity: 1024),
              let converter = AVAudioConverter(from: mono, to: pcm) else { throw Issue("Unsupported audio format.") }
        self.converter = converter
        converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        self.input = input
        converted = result
        if let model {
            guard let instance = noiseNew(model) else { throw Issue("GTCRN could not start. Check the model file.") }
            noise = instance
        } else { noise = nil }
    }
    deinit { if let noise { noiseFree(noise) } }
    func encode(_ stereo: AVAudioPCMBuffer) throws -> Data {
        let frames = stereo.frameLength
        guard frames <= input.frameCapacity, let channels = stereo.floatChannelData,
              let mono = input.floatChannelData?[0] else { throw Issue("Input buffer mismatch.") }
        input.frameLength = frames
        for i in 0..<Int(frames) { mono[i] = (channels[0][i] + channels[1][i]) * 0.5 }
        var supplied = false
        var error: NSError?
        converted.frameLength = 0
        let result = converter.convert(to: converted, error: &error) { [input] _, status in
            if supplied { status.pointee = .noDataNow; return nil }
            supplied = true
            status.pointee = .haveData
            return input
        }
        guard result != .error, let ptr = converted.int16ChannelData?[0] else { throw Issue("Sample conversion failed.") }
        if let noise, noiseProcess(noise, ptr, converted.frameLength) == 0 { throw Issue("Noise reduction failed.") }
        return Data(bytes: ptr, count: Int(converted.frameLength)*2)
    }
}

// The engine outputs only this process's sound. The tap explicitly excludes this process.
final class AudioPath {
    private let engine = AVAudioEngine()
    private var tap: UInt32 = 0, aggregate: UInt32 = 0
    private var io: AudioDeviceIOProcID?
    private var original: AVAudioSourceNode?, translated: AVAudioSourceNode?
    private var inputRing: Ring?, originalRing: Ring?, voiceRing: Ring?
    private var worker: DispatchSourceTimer?
    private var device: UInt32 = 0
    private var sourceObject: UInt32 = 0
    private let voiceFormat = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    var changedDevice: Bool { device != HAL.output || !engine.isRunning }
    var speaking: Bool { voiceRing.map { pipeReady($0.raw) > 0 } ?? false }
    var pendingMS: Int { Int(voiceRing.map { pipeReady($0.raw) } ?? 0) / 24 }
    var dropped: Bool { [inputRing, originalRing, voiceRing].contains { ($0.map { pipeDrops($0.raw) } ?? 0) > 0 } }
    func sourceExists(_ pid: Int32) -> Bool { pid == 0 || HAL.object(for: pid) == sourceObject }
    func levels(_ dry: Double, _ wet: Double) {
        original?.volume = Float(dry)
        translated?.volume = Float(wet)
    }
    private func check(_ value: OSStatus, _ action: String) throws {
        if value != noErr { throw Issue("\(action) (\(value)). Check System Audio Recording access in System Settings.") }
    }
    func start(pid: Int32, model: String?, dry: Double, wet: Double,
               deliver: @escaping (Result<Data, Error>) -> Void) throws {
        device = HAL.output
        guard device != 0 else { throw Issue("Choose a sound output device.") }
        _ = engine.outputNode
        let description: CATapDescription
        if pid == 0 {
            let me = HAL.object(for: getpid())
            guard me != 0 else { throw Issue("Cannot exclude Dubly from capture. Reopen the app.") }
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: [me])
        } else {
            sourceObject = HAL.object(for: pid)
            guard sourceObject != 0, pid != getpid() else { throw Issue("Play audio and select the source again.") }
            description = CATapDescription(stereoMixdownOfProcesses: [sourceObject])
        }
        description.name = "Dubly Live"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped
        try check(AudioHardwareCreateProcessTap(description, &tap), "Could not capture audio")
        var asbd = AudioStreamBasicDescription()
        guard HAL.read(tap, kAudioTapPropertyFormat, &asbd), asbd.mFormatID == kAudioFormatLinearPCM,
              asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0, asbd.mBitsPerChannel == 32,
              asbd.mChannelsPerFrame == 2,
              let stereo = AVAudioFormat(standardFormatWithSampleRate: asbd.mSampleRate, channels: 2) else {
            throw Issue("Select a stereo output device and retry.")
        }
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Dubly Capture", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]]
        ]
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregate), "Cannot open the audio tap")
        let encoder = try InputConverter(rate: stereo.sampleRate, model: model)
        let frames = encoder.input.frameCapacity
        guard let stereoBlock = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: frames) else { throw Issue("Audio allocation failed.") }
        stereoBlock.frameLength = frames
        let mic = try Ring(UInt32(stereo.sampleRate), channels: 2)
        let dryRing = try Ring(UInt32(stereo.sampleRate / 4), channels: 2)
        let voice = try Ring(24000 * 15, channels: 1)
        inputRing = mic; originalRing = dryRing; voiceRing = voice
        let a = dryRing.node(stereo), b = voice.node(voiceFormat)
        original = a; translated = b
        engine.attach(a); engine.attach(b)
        engine.connect(a, to: engine.mainMixerNode, format: stereo)
        engine.connect(b, to: engine.mainMixerNode, format: voiceFormat)
        levels(dry, wet)
        try engine.start()
        try check(AudioDeviceCreateIOProcIDWithBlock(&io, aggregate, nil) { _, buffers, _, _, _ in
            pipePush(dryRing.raw, buffers)
            pipePush(mic.raw, buffers)
        }, "Cannot connect to system sound")
        try check(AudioDeviceStart(aggregate, io), "Cannot start system sound")
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "Dubly.input", qos: .userInitiated))
        timer.schedule(deadline: .now(), repeating: .milliseconds(10))
        timer.setEventHandler {
            while pipeReady(mic.raw) >= frames {
                pipePull(mic.raw, stereoBlock.mutableAudioBufferList, frames)
                do { deliver(.success(try encoder.encode(stereoBlock))) }
                catch { deliver(.failure(error)); return }
            }
        }
        worker = timer
        timer.resume()
    }
    func play(_ data: Data) throws {
        guard let ring = voiceRing, !data.isEmpty, data.count % 2 == 0, data.count <= 720000,
              let buffer = AVAudioPCMBuffer(pcmFormat: voiceFormat, frameCapacity: UInt32(data.count/2)),
              let samples = buffer.floatChannelData?[0] else { throw Issue("Bad translation audio.") }
        buffer.frameLength = buffer.frameCapacity
        data.withUnsafeBytes { raw in
            for i in 0..<data.count/2 {
                samples[i] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: 2*i, as: Int16.self))) / 32768
            }
        }
        pipePush(ring.raw, buffer.audioBufferList)
    }
    func stop() {
        worker?.cancel(); worker = nil
        if let io { AudioDeviceStop(aggregate, io); AudioDeviceDestroyIOProcID(aggregate, io); self.io = nil }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate); aggregate = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
        engine.stop()
    }
    deinit { stop() }
}
