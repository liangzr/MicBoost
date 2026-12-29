import Foundation

/// Keeps speech equally loud near and far. It only learns from speech: pauses hold the
/// gain, and playback never raises it, so leftover echo is not turned up.
struct Leveler {
    static let maxGainDB: Float = 30
    /// The highest gain while nobody speaks or the computer plays sound. More would make
    /// room sounds and the faint echo that remains audible to callers.
    static let maxIdleGainDB: Float = 20
    private static let targetDB: Float = -16
    private(set) var gainDB: Float = 0
    private var speechDB: Float = -30
    private var run = 0, silence = 0 // in 10 ms frames

    mutating func update(levelDB: Float, snr: Float, playing: Bool) -> Float {
        // Speech lasts; key clicks and knocks do not.
        let voiced = snr > -5 && levelDB > -50
        run = voiced ? min(run + 1, 32) : max(run - 1, 0)
        silence = voiced && run >= 12 ? 0 : silence + 1
        if silence > 300, speechDB < Leveler.targetDB - Leveler.maxIdleGainDB { speechDB += 0.03 }
        if silence == 0 {
            if levelDB > speechDB {
                speechDB += (levelDB - speechDB) * 0.12 // louder: turn down at once
            } else if !playing {
                // quieter: up to 20 dB/s, but do not chase the gaps between words
                speechDB -= levelDB > speechDB - 22 ? min((speechDB - levelDB) * 0.012, 0.2) : 0.1
            }
        }
        let want = min(max(Leveler.targetDB - speechDB, -6), playing ? Leveler.maxIdleGainDB : Leveler.maxGainDB)
        gainDB += (want - gainDB) * (want < gainDB ? 0.25 : 0.06)
        return gainDB
    }
}

/// Echo cancellation, high-pass, noise reduction, gain, then a peak limiter
/// so close speech never clips. Works on 480-sample (10 ms) frames.
final class Booster {
    /// Pauses keep a faint, even background instead of dead silence; otherwise the
    /// noise left under speech sounds like a door opening and closing.
    static let maxReductionDB: Float = 30
    static let ceiling: Float = 0.7 // -3 dBFS
    static let frame = 480
    private static let modelDelay = 1440 // STFT overlap plus two look-ahead frames

    /// DeepFilterNet mistakes quiet speech for noise, so distant speech is raised for it.
    /// Not during playback: there it would mistake leftover echo for speech.
    private static let quietBoost: Float = 3.98 // 12 dB
    // One boost per frame boundary; the oldest matches the frame leaving the model.
    private var boosts: [Float] = [quietBoost, quietBoost, quietBoost, quietBoost, quietBoost]

    var gain: Float = 1, denoise = true, cancelEcho = true, autoLevel = false
    private(set) var leveler = Leveler()
    private var lastGain: Float = 1
    /// The echo canceller needs about 3 s of playback to learn a room; stay quieter until then.
    private static let learningFrames = 300
    private var learned = 0, playHold = 0
    /// A Bluetooth speaker often resumes with another delay after a pause. A canceller that
    /// still expects the old one leaks echo for seconds; a fresh one works at once.
    private static let forgetFrames = 500
    private var quietFrames = 0
    private let noise: OpaquePointer, echo: OpaquePointer
    private let mic = Booster.buffer(frame), playback = Booster.buffer(frame)
    private let wet = Booster.buffer(frame), out = Booster.buffer(frame)
    // The dry path gets the model's delay, so toggling mid-call does not jump.
    private let dry = Booster.buffer(modelDelay)
    private var pos = 0, dryPos = 0
    private var lastIn: Float = 0, lastHP: Float = 0, env: Float = 0
    private let hp: Float = 0.98960 // 80 Hz one-pole at 48 kHz
    private let release: Float = 0.99986 // about 150 ms

    private static func buffer(_ n: Int) -> UnsafeMutablePointer<Float> {
        let b = UnsafeMutablePointer<Float>.allocate(capacity: n)
        b.initialize(repeating: 0, count: n)
        return b
    }

    init() {
        let model = Bundle.main.path(forResource: "DeepFilterNet3_onnx.tar", ofType: "gz")!
        noise = df_create(model, Booster.maxReductionDB, nil)
        precondition(df_get_frame_length(noise) == Booster.frame)
        df_set_post_filter_beta(noise, 0.02)
        echo = echo_create()
    }

    deinit {
        df_free(noise)
        echo_destroy(echo)
        for b in [mic, playback, wet, out, dry] { b.deallocate() }
    }

    /// Call when the speaker changes, because the echo path is new.
    func relearnEcho() { echo_reset(echo); learned = 0 }

    /// `ref` is what the computer is playing at this moment.
    func process(_ x: Float, ref: Float = 0) -> Float {
        let y = out[pos]
        mic[pos] = x
        playback[pos] = ref
        pos += 1
        if pos == Booster.frame { processFrame(); pos = 0 }
        return y
    }

    private func processFrame() {
        var played: Float = 0
        for i in 0..<Booster.frame { played = max(played, abs(playback[i])) }
        quietFrames = played > 0.003 ? 0 : quietFrames + 1
        if quietFrames == Booster.forgetFrames { relearnEcho() }
        if cancelEcho { echo_process(echo, playback, mic) }
        // Echo arrives late and lingers, so stay in playback mode for another second.
        playHold = played > 0.003 ? 100 : max(0, playHold - 1)
        for i in 0..<4 { boosts[i] = boosts[i + 1] }
        boosts[4] += ((playHold > 0 ? 1 : Booster.quietBoost) - boosts[4]) * 0.3
        for i in 0..<Booster.frame {
            lastHP = hp * (lastHP + mic[i] - lastIn)
            lastIn = mic[i]
            out[i] = lastHP
            mic[i] = lastHP * (boosts[3] + (boosts[4] - boosts[3]) * Float(i) / Float(Booster.frame))
        }
        let snr = df_process_frame(noise, mic, wet)
        var power: Float = 1e-12
        for i in 0..<Booster.frame {
            let delayed = dry[dryPos]
            dry[dryPos] = out[i]
            dryPos = (dryPos + 1) % Booster.modelDelay
            let y = denoise ? wet[i] / (boosts[0] + (boosts[1] - boosts[0]) * Float(i) / Float(Booster.frame)) : delayed
            out[i] = y
            power += y * y
        }
        let auto = leveler.update(levelDB: 10 * log10(power / Float(Booster.frame)), snr: snr, playing: playHold > 0)
        var target = autoLevel ? pow(10, auto / 20) : gain
        if cancelEcho, playHold > 0, learned < Booster.learningFrames {
            if played > 0.003 { learned += 1 }
            target *= 0.25 // -12 dB
        }
        for i in 0..<Booster.frame {
            let y = out[i] * (lastGain + (target - lastGain) * Float(i + 1) / Float(Booster.frame))
            env = max(abs(y), env * release)
            out[i] = env > Booster.ceiling ? y * Booster.ceiling / env : y
        }
        lastGain = target
    }
}
