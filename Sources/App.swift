import AppKit
import AVFoundation
import CoreAudio
import ServiceManagement

/// The app icon in one color, so macOS can tint it to match the menu bar.
func menuBarIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        NSColor.black.set()
        for (x, height) in [(1.5, 3.0), (4.7, 6.0)] {
            NSBezierPath(roundedRect: NSRect(x: x, y: 9.5 - height / 2, width: 1.7, height: height), xRadius: 0.85, yRadius: 0.85).fill()
        }
        NSBezierPath(roundedRect: NSRect(x: 9.7, y: 7, width: 4.6, height: 9.5), xRadius: 2.3, yRadius: 2.3).fill()
        let stand = NSBezierPath()
        stand.appendArc(withCenter: NSPoint(x: 12, y: 8.8), radius: 4.3, startAngle: 180, endAngle: 0)
        stand.move(to: NSPoint(x: 12, y: 4.5))
        stand.line(to: NSPoint(x: 12, y: 2))
        stand.move(to: NSPoint(x: 9.6, y: 2))
        stand.line(to: NSPoint(x: 14.4, y: 2))
        stand.lineWidth = 1.4
        stand.lineCapStyle = .round
        stand.stroke()
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "MicBoost"
    return image
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let engine = Engine()
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let microphoneMenu = NSMenu()
    var microphone = UserDefaults.standard.string(forKey: "microphone") ?? "", restart = false
    var starting = false
    let label = NSTextField(labelWithString: ""), status = NSTextField(labelWithString: "Starting…")
    let slider = NSSlider(value: 18, minValue: 0, maxValue: 40, target: nil, action: nil)

    func applicationDidFinishLaunching(_ n: Notification) {
        item.button?.image = menuBarIcon()
        if let saved = UserDefaults.standard.object(forKey: "gainDB") as? Double { slider.doubleValue = saved }
        slider.target = self
        slider.action = #selector(changed)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 82))
        label.frame = NSRect(x: 14, y: 58, width: 252, height: 18)
        slider.frame = NSRect(x: 14, y: 30, width: 252, height: 24)
        status.frame = NSRect(x: 14, y: 8, width: 252, height: 18)
        status.textColor = .secondaryLabelColor
        [label, slider, status].forEach(view.addSubview)
        let menu = NSMenu(), row = NSMenuItem()
        row.view = view
        menu.addItem(row)
        if microphone.isEmpty, let first = defaultMicrophone() { choose(first) }
        microphoneMenu.delegate = self
        menu.addItem(withTitle: "Microphone", action: nil, keyEquivalent: "").submenu = microphoneMenu
        menu.addItem(.separator())
        for (title, key, slot) in [("Automatic Volume", "autoLevel", 6), ("Echo Cancellation", "cancelEcho", 4), ("Noise Reduction", "denoise", 3)] {
            let toggle = menu.addItem(withTitle: title, action: #selector(toggled), keyEquivalent: "")
            toggle.target = self
            toggle.tag = slot
            toggle.representedObject = key
            let on = UserDefaults.standard.object(forKey: key) as? Bool ?? true
            toggle.state = on ? .on : .off
            engine.shared[slot] = on ? 1 : 0
        }
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(withTitle: "Quit MicBoost", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        changed()
        AVCaptureDevice.requestAccess(for: .audio) { ok in
            DispatchQueue.main.async { ok ? self.run() : (self.status.stringValue = "Microphone permission denied") }
        }
    }

    func run() {
        var error: String?, wait = 0, busy = false
        // Starting blocks while macOS shows a permission dialog, so keep it off the main thread.
        let audio = DispatchQueue(label: "MicBoost.audio")
        func start() {
            busy = true
            wait = 4
            restart = false
            let microphone = self.microphone
            audio.async {
                let result = self.engine.start(microphone)
                DispatchQueue.main.async { error = result; busy = false; self.starting = false }
            }
            starting = true
        }
        start()
        let timer = Timer(timeInterval: 0.5, repeats: true) { _ in
            if busy {
                if wait == 0 { self.status.stringValue = "Waiting: click Allow in the macOS dialog" }
                wait = max(0, wait - 1)
                return
            }
            let present = findDevice(self.microphone, kAudioObjectPropertyScopeInput) != nil
            wait = max(0, wait - 1)
            if self.engine.running && !present { self.engine.stop(); error = "Microphone not connected" }
            // Recover from sleep, replugging and speaker changes; at most every 2 s.
            if present && wait == 0 && (self.restart || !self.engine.running || self.engine.outputChanged || !self.engine.takeAlive()) {
                start()
                return
            }
            let (i, o, _) = self.engine.takePeaks()
            self.status.stringValue = error ?? String(format: "In %.0f dB  →  Out %.0f dB", dB(i), dB(o))
            self.showGain()
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Lists the microphones each time the submenu opens, since they come and go.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for title in microphones() {
            let entry = menu.addItem(withTitle: title, action: #selector(pick), keyEquivalent: "")
            entry.target = self
            entry.state = title == microphone ? .on : .off
        }
    }

    @objc func pick(_ sender: NSMenuItem) { if sender.title != microphone { choose(sender.title) } }

    func choose(_ title: String) {
        microphone = title
        restart = true
        UserDefaults.standard.set(title, forKey: "microphone")
    }

    func showGain() {
        let auto = engine.shared[6] != 0
        slider.isEnabled = !auto
        label.stringValue = auto ? String(format: "Boost: automatic (%+.0f dB)", engine.shared[7])
            : String(format: "Boost: %+.0f dB", slider.doubleValue)
    }

    @objc func changed() {
        engine.shared[0] = Float(pow(10, slider.doubleValue / 20))
        showGain()
        UserDefaults.standard.set(slider.doubleValue, forKey: "gainDB")
    }

    @objc func toggled(_ sender: NSMenuItem) {
        sender.state = sender.state == .on ? .off : .on
        engine.shared[sender.tag] = sender.state == .on ? 1 : 0
        UserDefaults.standard.set(sender.state == .on, forKey: sender.representedObject as! String)
        showGain()
    }

    @objc func toggleLogin(_ sender: NSMenuItem) {
        let service = SMAppService.mainApp
        do { try service.status == .enabled ? service.unregister() : service.register() } catch { NSAlert(error: error).runModal() }
        sender.state = service.status == .enabled ? .on : .off
    }

    func applicationWillTerminate(_ n: Notification) { if !starting { engine.stop() } }
}
