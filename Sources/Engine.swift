import CoreAudio
import Foundation

let cableName = "VB-Cable"
let aggregateName = "MicBoost Internal"

func dB(_ v: Float) -> Float { 20 * log10(max(v, 1e-7)) }

func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
    .init(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
}

func stringProperty(_ id: AudioObjectID, _ s: AudioObjectPropertySelector) -> String {
    var a = address(s), v: Unmanaged<CFString>?
    var n = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, &v) == noErr else { return "" }
    return (v?.takeRetainedValue() as String?) ?? ""
}

func channels(_ id: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
    var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamConfiguration, mScope: scope, mElement: 0)
    var n: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &n) == noErr, n > 0 else { return 0 }
    let p = UnsafeMutableRawPointer.allocate(byteCount: Int(n), alignment: 16)
    defer { p.deallocate() }
    guard AudioObjectGetPropertyData(id, &a, 0, nil, &n, p) == noErr else { return 0 }
    return UnsafeMutableAudioBufferListPointer(p.assumingMemoryBound(to: AudioBufferList.self))
        .reduce(0) { $0 + Int($1.mNumberChannels) }
}

func devices(_ scope: AudioObjectPropertyScope) -> [AudioObjectID] {
    let sys = AudioObjectID(kAudioObjectSystemObject)
    var a = address(kAudioHardwarePropertyDevices), n: UInt32 = 0
    AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n)
    var ids = [AudioObjectID](repeating: 0, count: Int(n) / 4)
    AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &ids)
    return ids.filter { channels($0, scope) > 0 }
}

func name(_ id: AudioObjectID) -> String { stringProperty(id, kAudioObjectPropertyName) }

func findDevice(_ wanted: String, _ scope: AudioObjectPropertyScope) -> AudioObjectID? {
    devices(scope).first { name($0) == wanted }
}

/// Everything that can be boosted; the cable is where the result goes.
func microphones() -> [String] {
    devices(kAudioObjectPropertyScopeInput).map(name).filter { $0 != cableName && $0 != aggregateName }
}

/// The microphone to start with: the one macOS uses, unless that is already the cable.
func defaultMicrophone() -> String? {
    var a = address(kAudioHardwarePropertyDefaultInputDevice), id = AudioObjectID(0), n: UInt32 = 4
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &id)
    let all = microphones()
    return all.contains(name(id)) ? name(id) : all.first
}

func defaultOutput() -> (AudioObjectID, Float64) {
    var a = address(kAudioHardwarePropertyDefaultOutputDevice), id = AudioObjectID(0), n: UInt32 = 4
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &n, &id)
    var r = address(kAudioDevicePropertyNominalSampleRate), rate: Float64 = 0
    n = 8
    AudioObjectGetPropertyData(id, &r, 0, nil, &n, &rate)
    return (id, rate)
}

final class Engine {
    // Shared with the audio thread: 0 = gain, 1 = input peak, 2 = output peak, 3 = noise reduction on,
    // 4 = echo cancellation on, 5 = computer playback peak,
    // 6 = automatic volume on, 7 = its current gain in dB, 8 = audio callbacks seen.
    let shared = UnsafeMutablePointer<Float>.allocate(capacity: 9)
    private let dsp = Booster()
    private var micName = ""
    private var tap = AudioObjectID(0)
    private var output: (AudioObjectID, Float64) = (0, 0)
    private var aggregate = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?
    var running: Bool { proc != nil }

    init() {
        shared.initialize(repeating: 0, count: 9)
        shared[0] = 1
        shared[3] = 1
        shared[4] = 1
        shared[6] = 1
    }

    /// The playback tap follows the speaker's format, so a speaker change needs a restart.
    var outputChanged: Bool { defaultOutput() != output }

    /// Taps everything the computer plays, except MicBoost itself. Returns the tap's UID.
    private func createTap() -> String? {
        var a = address(kAudioHardwarePropertyTranslatePIDToProcessObject), pid = getpid(), me = AudioObjectID(0), n: UInt32 = 4
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 4, &pid, &n, &me)
        let d = CATapDescription(monoGlobalTapButExcludeProcesses: me == 0 ? [] : [me])
        d.name = "MicBoost Playback"
        d.isPrivate = true
        d.muteBehavior = .unmuted
        guard AudioHardwareCreateProcessTap(d, &tap) == noErr else { tap = 0; return nil }
        return d.uuid.uuidString
    }

    /// All processing assumes 48 kHz; at another rate the voice would sound wrong.
    private func runAt48k() -> Bool {
        var a = address(kAudioDevicePropertyNominalSampleRate), rate: Float64 = 48000, n: UInt32 = 8
        AudioObjectSetPropertyData(aggregate, &a, 0, nil, n, &rate)
        for _ in 0..<20 { // the change takes effect a moment later
            AudioObjectGetPropertyData(aggregate, &a, 0, nil, &n, &rate)
            if rate == 48000 { return true }
            usleep(50_000)
        }
        return false
    }

    /// Returns nil on success, or a readable error.
    func start(_ micName: String) -> String? {
        stop()
        guard let cable = findDevice(cableName, kAudioObjectPropertyScopeOutput) else { return "Install VB-Cable first" }
        guard let mic = findDevice(micName, kAudioObjectPropertyScopeInput) else { return "Microphone not connected" }
        // The aggregate keeps both device clocks in sync (drift compensation).
        let micUID = stringProperty(mic, kAudioDevicePropertyDeviceUID)
        let cableUID = stringProperty(cable, kAudioDevicePropertyDeviceUID)
        if outputChanged || micName != self.micName { dsp.relearnEcho() }
        self.micName = micName
        output = defaultOutput()
        var desc: [String: Any] = [
            kAudioAggregateDeviceNameKey: aggregateName,
            kAudioAggregateDeviceUIDKey: "local.micboost.\(getpid())",
            kAudioAggregateDeviceIsPrivateKey: 1,
            kAudioAggregateDeviceMainSubDeviceKey: micUID,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: micUID],
                [kAudioSubDeviceUIDKey: cableUID, kAudioSubDeviceDriftCompensationKey: 1],
            ],
        ]
        if let uid = createTap() {
            desc[kAudioAggregateDeviceTapListKey] = [[kAudioSubTapUIDKey: uid, kAudioSubTapDriftCompensationKey: 1]]
        }
        var err = AudioHardwareCreateAggregateDevice(desc as CFDictionary, &aggregate)
        guard err == noErr else { stop(); return "Cannot link devices (\(err))" }
        guard runAt48k() else { stop(); return "This microphone cannot run at 48 kHz" }
        let dsp = self.dsp, shared = self.shared, hasTap = tap != 0
        err = AudioDeviceCreateIOProcIDWithBlock(&proc, aggregate, nil) { _, input, _, output, _ in
            let ins = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outs = UnsafeMutableAudioBufferListPointer(output)
            for b in outs { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
            // Sub-device order: the mic is the first input, the cable is the last output.
            guard ins.count > 0, outs.count > 0, let src = ins[0].mData?.assumingMemoryBound(to: Float.self),
                  let dst = outs[outs.count - 1].mData?.assumingMemoryBound(to: Float.self) else { return }
            let ic = Int(ins[0].mNumberChannels), oc = Int(outs[outs.count - 1].mNumberChannels)
            let frames = min(Int(ins[0].mDataByteSize) / 4 / ic, Int(outs[outs.count - 1].mDataByteSize) / 4 / oc)
            // The playback tap, when present, is the last input.
            let tapBuffer = ins[ins.count - 1], rc = Int(tapBuffer.mNumberChannels)
            let ref = hasTap && ins.count > 1 && Int(tapBuffer.mDataByteSize) >= frames * 4 * rc
                ? tapBuffer.mData?.assumingMemoryBound(to: Float.self) : nil
            dsp.gain = shared[0]
            dsp.denoise = shared[3] != 0
            dsp.cancelEcho = shared[4] != 0
            dsp.autoLevel = shared[6] != 0
            shared[7] = dsp.leveler.gainDB
            shared[8] += 1
            for i in 0..<frames {
                let x = src[i * ic], r = ref?[i * rc] ?? 0, y = dsp.process(x, ref: r)
                shared[1] = max(shared[1], abs(x))
                shared[2] = max(shared[2], abs(y))
                shared[5] = max(shared[5], abs(r))
                for c in 0..<oc { dst[i * oc + c] = y }
            }
        }
        if err == noErr { err = AudioDeviceStart(aggregate, proc) }
        if err != noErr { stop(); return "Cannot start audio (\(err))" }
        return nil
    }

    func stop() {
        if let p = proc { AudioDeviceStop(aggregate, p); AudioDeviceDestroyIOProcID(aggregate, p); proc = nil }
        if aggregate != 0 { AudioHardwareDestroyAggregateDevice(aggregate); aggregate = 0 }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap); tap = 0 }
    }

    /// False when the audio system stopped calling us, for example after sleep.
    func takeAlive() -> Bool {
        defer { shared[8] = 0 }
        return shared[8] > 0
    }

    func takePeaks() -> (Float, Float, Float) {
        defer { shared[1] = 0; shared[2] = 0; shared[5] = 0 }
        return (shared[1], shared[2], shared[5])
    }
}
