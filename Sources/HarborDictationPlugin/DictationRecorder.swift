// Adapted from Speak (https://github.com/mugoosse/speak), Sources/speak/Recorder.swift and
// Sources/speak/AudioDevices.swift. Copyright (C) 2026 Maxime Goossens. Licensed under the
// GNU Affero General Public License v3.0; see LICENSES/AGPL-3.0.txt and THIRD_PARTY_NOTICES.md.
// Modified for Harbor on 2026-12-06: always records from the system default input, logs
// through a closure, and reports the device name for the dock widget.

import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation

/// 16 kHz mono Float32: what the speech engines are fed.
let dictationSampleRate: Double = 16_000

enum DictationRecorderError: LocalizedError {
    case noInputDevice
    case noAudioUnit
    case cannotSelectDevice(OSStatus, String)
    case badFormat
    case cannotStart(OSStatus)

    var errorDescription: String? {
        switch self {
        case .noInputDevice: return "No microphone is connected."
        case .noAudioUnit: return "The audio system couldn't be opened."
        case .cannotSelectDevice(_, let name): return "\(name) couldn't be opened."
        case .badFormat: return "The microphone reported an audio format Harbor can't read."
        case .cannotStart: return "The microphone could not be started."
        }
    }
}

struct DictationAudioDevice: Equatable {
    let id: AudioDeviceID
    let uid: String
    let name: String

    /// The system default input (Sound settings), if it has input channels.
    static func defaultInput() -> DictationAudioDevice? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != 0, hasInput(id), let uid = string(id, kAudioDevicePropertyDeviceUID) else { return nil }
        return DictationAudioDevice(id: id, uid: uid, name: string(id, kAudioObjectPropertyName) ?? "Microphone")
    }

    /// Most output devices are listed too; this is what tells inputs apart.
    private static func hasInput(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration,
                                                 mScope: kAudioDevicePropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, raw) == noErr else { return false }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.contains { $0.mNumberChannels > 0 }
    }

    private static func string(_ id: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        // Unmanaged: CoreAudio hands back a +1 reference.
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }
}

/// Microphone capture: the default input → 16 kHz mono Float32 in memory.
///
/// A HAL audio unit rather than `AVAudioEngine`: the engine binds to a default-device
/// aggregate the moment `inputNode` is read, which flips a Bluetooth headset into its
/// hands-free profile (music goes mono, the first recording captures nothing). The HAL
/// unit takes its device before it is initialised, so no other device is opened.
final class DictationRecorder: @unchecked Sendable {
    private var unit: AudioUnit?
    private var converter: AVAudioConverter?
    private var scratch: AVAudioPCMBuffer?
    private var samples: [Float] = []
    private let lock = NSLock()
    private(set) var isRecording = false
    private(set) var deviceName: String?

    /// Once per recording, when audio really arrives ("the mic is live"), off the main thread.
    var onFirstBuffer: (@Sendable () -> Void)?
    private var sawFirstBuffer = false
    /// About thirty times a second while recording: loudness from 0 (quiet room) to 1 (shouting).
    var onLevel: (@Sendable (Float) -> Void)?
    /// Every converted chunk of 16 kHz mono audio, on the audio thread (live transcription).
    var onAudio: (@Sendable ([Float]) -> Void)?

    private let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: dictationSampleRate, channels: 1, interleaved: false)!
    private static let maxFrames: UInt32 = 4096

    deinit { teardown() }

    func start() throws {
        guard !isRecording else { return }
        lock.lock(); samples.removeAll(); sawFirstBuffer = false; lock.unlock()
        guard let device = DictationAudioDevice.defaultInput() else { throw DictationRecorderError.noInputDevice }
        let unit = try build(on: device)
        self.unit = unit
        deviceName = device.name
        let status = AudioOutputUnitStart(unit)
        guard status == noErr else {
            // `stop()` won't tear down (not recording yet), and a live unit holds the device.
            teardown()
            throw DictationRecorderError.cannotStart(status)
        }
        isRecording = true
    }

    /// Stops and returns what was heard, or nil for under a tenth of a second.
    func stop() -> [Float]? {
        guard isRecording else { return nil }
        teardown()
        isRecording = false
        lock.lock(); let pcm = samples; samples.removeAll(); lock.unlock()
        return pcm.count > Int(dictationSampleRate / 10) ? pcm : nil
    }

    private func build(on device: DictationAudioDevice) throws -> AudioUnit {
        var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput,
                                             componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
        guard let component = AudioComponentFindNext(nil, &desc) else { throw DictationRecorderError.noAudioUnit }
        var made: AudioUnit?
        guard AudioComponentInstanceNew(component, &made) == noErr, let unit = made else { throw DictationRecorderError.noAudioUnit }

        // Input bus on, output bus off: otherwise the default output device opens too.
        var on: UInt32 = 1, off: UInt32 = 0
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &on, UInt32(MemoryLayout<UInt32>.size))
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &off, UInt32(MemoryLayout<UInt32>.size))

        var id = device.id
        let selected = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                            &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard selected == noErr else {
            AudioComponentInstanceDispose(unit)
            throw DictationRecorderError.cannotSelectDevice(selected, device.name)
        }

        // The device's own format, read after selecting it.
        var hardware = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioUnitGetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 1, &hardware, &size) == noErr,
              hardware.mSampleRate > 0, hardware.mChannelsPerFrame > 0,
              let inFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: hardware.mSampleRate,
                                           channels: hardware.mChannelsPerFrame, interleaved: false) else {
            AudioComponentInstanceDispose(unit)
            throw DictationRecorderError.badFormat
        }
        var client = inFormat.streamDescription.pointee
        guard AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 1, &client,
                                   UInt32(MemoryLayout<AudioStreamBasicDescription>.size)) == noErr else {
            AudioComponentInstanceDispose(unit)
            throw DictationRecorderError.badFormat
        }
        var maxFrames = Self.maxFrames
        AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &maxFrames, UInt32(MemoryLayout<UInt32>.size))

        converter = AVAudioConverter(from: inFormat, to: target)
        scratch = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: Self.maxFrames)
        guard converter != nil, scratch != nil else {
            AudioComponentInstanceDispose(unit)
            throw DictationRecorderError.badFormat
        }

        var callback = AURenderCallbackStruct(inputProc: DictationRecorder.render, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_SetInputCallback, kAudioUnitScope_Global, 0, &callback,
                             UInt32(MemoryLayout<AURenderCallbackStruct>.size))
        let initialised = AudioUnitInitialize(unit)
        guard initialised == noErr else {
            AudioComponentInstanceDispose(unit)
            throw DictationRecorderError.cannotStart(initialised)
        }
        return unit
    }

    /// The audio thread. Unretained `self` is safe: `teardown()` disposes the unit
    /// from `stop()` and `deinit`, so the unit never outlives this object.
    private static let render: AURenderCallback = { context, flags, timestamp, bus, frames, _ in
        Unmanaged<DictationRecorder>.fromOpaque(context).takeUnretainedValue().capture(flags, timestamp, bus, frames)
    }

    private func capture(_ flags: UnsafeMutablePointer<AudioUnitRenderActionFlags>, _ timestamp: UnsafePointer<AudioTimeStamp>,
                         _ bus: UInt32, _ frames: UInt32) -> OSStatus {
        guard let unit, let scratch, let conv = converter, frames <= scratch.frameCapacity else { return noErr }
        // `frameLength` first: the buffer list's byte sizes are derived from it on every access.
        scratch.frameLength = frames
        let status = AudioUnitRender(unit, flags, timestamp, bus, frames, scratch.mutableAudioBufferList)
        guard status == noErr else { return status }

        let capacity = AVAudioFrameCount(Double(frames) * dictationSampleRate / scratch.format.sampleRate) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return noErr }
        var err: NSError?
        var supplied = false
        conv.convert(to: out, error: &err) { _, state in
            if supplied { state.pointee = .noDataNow; return nil }
            supplied = true
            state.pointee = .haveData
            return scratch
        }
        guard err == nil, out.frameLength > 0, let ch = out.floatChannelData?[0] else { return noErr }

        let chunk = Array(UnsafeBufferPointer(start: ch, count: Int(out.frameLength)))
        lock.lock()
        samples.append(contentsOf: chunk)
        let first = !sawFirstBuffer
        sawFirstBuffer = true
        lock.unlock()
        if first { onFirstBuffer?() }
        onAudio?(chunk)
        report(chunk)
        return noErr
    }

    /// Loudness per ~32 ms window, so the meter moves smoothly.
    private func report(_ chunk: [Float]) {
        guard let onLevel else { return }
        let window = Int(dictationSampleRate / 31)
        var i = 0
        while i < chunk.count {
            let end = min(i + window, chunk.count)
            onLevel(Self.loudness(chunk[i..<end]))
            i = end
        }
    }

    /// RMS on a decibel scale: -55 dBFS (quiet room) → 0, -14 dBFS (shouting) → 1.
    static func loudness(_ window: ArraySlice<Float>) -> Float {
        guard !window.isEmpty else { return 0 }
        var sum: Float = 0
        for s in window { sum += s * s }
        let rms = (sum / Float(window.count)).squareRoot()
        guard rms > 0 else { return 0 }
        return min(1, max(0, (20 * log10f(rms) + 55) / 41))
    }

    /// Disposed, not just stopped: a stopped unit still holds its device.
    private func teardown() {
        if let unit {
            AudioOutputUnitStop(unit)
            AudioUnitUninitialize(unit)
            AudioComponentInstanceDispose(unit)
        }
        unit = nil
        converter = nil
        scratch = nil
    }
}
