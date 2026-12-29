import AppKit

func selfTest() {
    func peak(_ amp: Float, _ gainDB: Float) -> Float {
        let b = Booster()
        var p: Float = 0
        b.denoise = false
        b.gain = pow(10, gainDB / 20)
        for i in 0..<48000 {
            let y = b.process(amp * sin(2 * .pi * 1000 * Float(i) / 48000))
            if i > 4800 { p = max(p, abs(y)) }
        }
        return p
    }
    let far = dB(peak(0.005, 24)) - dB(0.005)
    precondition(abs(far - 24) < 0.5, "distant speech must receive the full boost, got \(far)")
    let near = peak(0.9, 24)
    precondition(near <= Booster.ceiling + 0.001, "close speech must not clip, got \(near)")
    let on = Booster(), off = Booster()
    var eOn: Float = 0, eOff: Float = 0
    off.denoise = false
    for i in 0..<144000 {
        let x = Float.random(in: -0.02...0.02), a = on.process(x), b = off.process(x)
        if i > 72000 { eOn += a * a; eOff += b * b }
    }
    let cut = 10 * log10(eOff / max(eOn, 1e-12))
    precondition(cut > 15 && cut < 35, "background must drop clearly but not to dead silence, got \(cut) dB")
    print("noise reduction: \(cut) dB")
    // Callers must not hear themselves: playback that leaks into the mic has to vanish.
    let aec = Booster(), delay = 9600 // 200 ms, typical for a Bluetooth speaker
    aec.denoise = false
    var line = [Float](repeating: 0, count: delay), eEcho: Float = 0, eLeft: Float = 0
    for i in 0..<480000 {
        let burst: Float = (i / 12000) % 3 == 0 ? 0 : 1
        let far = Float.random(in: -0.2...0.2) * burst, leaked = line[i % delay] * 0.3
        line[i % delay] = far
        let y = aec.process(leaked, ref: far)
        if i > 336000 { eEcho += leaked * leaked; eLeft += y * y }
    }
    let erle = 10 * log10(eEcho / max(eLeft, 1e-12))
    precondition(erle > 25, "leaked playback must be removed, got \(erle) dB")
    print("echo reduction: \(erle) dB")
    // After a pause the speaker may resume with another delay; echo must not come back.
    let resumed = Booster()
    resumed.denoise = false
    var history = [Float](repeating: 0, count: 24000), eBack: Float = 0, eBackLeft: Float = 0
    for i in 0..<1_056_000 {
        let second = i / 48000, silent = second >= 10 && second < 18
        let far = silent || (i / 12000) % 3 == 0 ? 0 : Float.random(in: -0.2...0.2)
        let lag = second < 14 ? 12000 : 16800 // 250 ms, then 350 ms
        let leaked = history[(i + 24000 - lag) % 24000] * 0.3
        history[i % 24000] = far
        let y = resumed.process(leaked, ref: far)
        if second >= 18 { eBack += leaked * leaked; eBackLeft += y * y }
    }
    let back = 10 * log10(eBack / max(eBackLeft, 1e-12))
    precondition(back > 25, "echo must stay away after a pause, got \(back) dB")
    print("echo reduction right after a pause: \(back) dB")
    // The same voice from arm's length and across the desk must reach callers equally loud.
    var lv = Leveler()
    func settle(_ level: Float, playing: Bool = false) -> Float {
        var g: Float = 0
        for i in 0..<500 { g = lv.update(levelDB: i % 100 < 70 ? level : -80, snr: i % 100 < 70 ? 10 : -15, playing: playing) }
        return level + g
    }
    let close = settle(-20), away = settle(-42), awayGain = lv.gainDB
    precondition(abs(close - away) < 2, "near \(close) dB and far \(away) dB must match")
    for i in 0..<3000 { _ = lv.update(levelDB: i % 25 < 4 ? -45 : -80, snr: i % 25 < 4 ? 5 : -15, playing: false) }
    precondition(awayGain > 25 && lv.gainDB <= Leveler.maxIdleGainDB + 0.1, "typing must not hold the gain up, got \(lv.gainDB) dB")
    _ = settle(-42)
    _ = lv.update(levelDB: -80, snr: -15, playing: true)
    for _ in 0..<50 { _ = lv.update(levelDB: -80, snr: -15, playing: true) }
    precondition(lv.gainDB <= Leveler.maxIdleGainDB + 0.1, "leftover echo must not be turned up, got \(lv.gainDB) dB")
    print("automatic volume: near \(close) dB, far \(away) dB")
    print("selftest ok: quiet +\(far) dB, loud peak \(near)")
}

switch CommandLine.arguments.dropFirst().first {
case "--selftest": selfTest()
case "--process":
    // Raw mono 48 kHz float32 file in, file out; args: in out gainDB|auto denoise(0/1) [playback]
    let args = CommandLine.arguments
    let data = FileHandle(forReadingAtPath: args[2])!.readDataToEndOfFile() // also accepts pipes
    let b = Booster()
    if let g = Float(args[4]) { b.gain = pow(10, g / 20) } else { b.autoLevel = true }
    b.denoise = args[5] == "1"
    var ref = [Float]()
    if args.count > 6 { ref = try! Data(contentsOf: URL(fileURLWithPath: args[6])).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } }
    b.cancelEcho = !ref.isEmpty
    let began = Date()
    var worst = 0.0
    let samples = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    var out = [Float]()
    for start in stride(from: 0, to: samples.count, by: 480) {
        let t = Date()
        for i in start..<min(start + 480, samples.count) { out.append(b.process(samples[i], ref: i < ref.count ? ref[i] : 0)) }
        worst = max(worst, Date().timeIntervalSince(t))
    }
    print(String(format: "CPU load %.2f%%, slowest 10 ms frame took %.2f ms", Date().timeIntervalSince(began) / (Double(out.count) / 48000) * 100, worst * 1000))
    try! out.withUnsafeBytes { Data($0) }.write(to: URL(fileURLWithPath: args[3]))
case "--measure":
    // Prints levels only; no audio is stored.
    let e = Engine()
    e.shared[3] = CommandLine.arguments.last == "raw" ? 0 : 1
    e.shared[4] = CommandLine.arguments.last == "noecho" ? 0 : 1
    if let g = Float(CommandLine.arguments.dropFirst(2).first ?? "") { e.shared[0] = pow(10, g / 20); e.shared[6] = 0 }
    if let err = e.start(UserDefaults.standard.string(forKey: "microphone") ?? defaultMicrophone() ?? "") { print(err); exit(1) }
    for _ in 0..<6 { sleep(1); let (i, o, p) = e.takePeaks(); print(String(format: "in %.1f dB  out %.1f dB  playback %.1f dB", dB(i), dB(o), dB(p))) }
    e.stop()
default:
    let app = NSApplication.shared, delegate = App()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
