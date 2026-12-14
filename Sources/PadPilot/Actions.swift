import AppKit
import AudioToolbox
import CoreAudio

/// Выполнение действий.
enum ActionRunner {
    enum Origin { case corner, edge, drawing, test }

    static func run(_ action: Action, origin: Origin, stroke: [CGPoint]? = nil) {
        if action.kind.isGrok {
            GrokActions.run(action, stroke: stroke)
            return
        }
        let hud = ConfigStore.shared.settings.showHUD && origin != .drawing
        let cmd = CGEventFlags.maskCommand
        let ctrl = CGEventFlags.maskControl
        let shift = CGEventFlags.maskShift

        func show(_ symbol: String? = nil, _ title: String? = nil, icon: NSImage? = nil) {
            guard hud, origin != .edge else { return }
            HUD.shared.show(symbol: symbol ?? action.symbol, title: title ?? action.title, icon: icon)
        }

        switch action.kind {
        case .none:
            return

        // Окна
        case .closeWindow:
            Keys.press(13, cmd); show()
        case .quitApp:
            quitFrontmostApp(hud: hud)
        case .minimize:
            Keys.press(46, cmd); show()
        case .fullscreen:
            Keys.press(3, [cmd, ctrl]); show()
        case .hideApp:
            Keys.press(4, cmd); show()
        case .nextTab:
            Keys.press(48, ctrl)
        case .previousTab:
            Keys.press(48, [ctrl, shift])

        // Система
        case .missionControl:
            missionControl(nil)
        case .appWindows:
            missionControl("2")
        case .showDesktop:
            missionControl("1")
        case .spotlight:
            Keys.press(49, cmd)
        case .screenshot:
            Keys.press(21, [cmd, shift])
        case .screenshotTool:
            Keys.press(23, [cmd, shift])
        case .lockScreen:
            Keys.press(12, [cmd, ctrl])
        case .spaceLeft:
            Keys.press(123, ctrl)
        case .spaceRight:
            Keys.press(124, ctrl)

        // Медиа
        case .playPause: Keys.media(16)
        case .nextTrack: Keys.media(17)
        case .previousTrack: Keys.media(18)
        case .volumeUp: Keys.media(0)
        case .volumeDown: Keys.media(1)
        case .mute: Keys.media(7)
        case .brightnessUp: Brightness.step(up: true, hud: ConfigStore.shared.settings.showHUD)
        case .brightnessDown: Brightness.step(up: false, hud: ConfigStore.shared.settings.showHUD)

        // Открыть
        case .openApp:
            guard !action.value.isEmpty else { return }
            let url = URL(fileURLWithPath: action.value)
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config)
            show(nil, action.appName, icon: action.appIcon)
        case .openSettings:
            if action.value.isEmpty {
                NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
            } else if let url = URL(string: "x-apple.systempreferences:\(action.value)") {
                NSWorkspace.shared.open(url)
            }
            show()
        case .openURL:
            var text = action.value.trimmingCharacters(in: .whitespaces)
            if !text.contains("://") { text = "https://" + text }
            if let url = URL(string: text) { NSWorkspace.shared.open(url); show() }

        // Дополнительно
        case .runShortcut:
            guard !action.value.isEmpty else { return }
            launch("/usr/bin/shortcuts", ["run", action.value])
            show()
        case .keyboardShortcut:
            guard action.keyCode >= 0 else { return }
            Keys.press(CGKeyCode(action.keyCode), Keys.cgFlags(action.modifiers))
        case .shellCommand:
            guard !action.value.isEmpty else { return }
            launch("/bin/zsh", ["-lc", action.value])
            show()

        case .grokExplain, .grokTranslate, .grokFix, .grokSummarize, .grokPrompt, .grokAsk, .grokScreen:
            break // обрабатываются выше
        }
    }

    private static func quitFrontmostApp(hud: Bool) {
        guard let app = NSWorkspace.shared.frontmostApplication else { return }
        let name = app.localizedName ?? L("программу", "the app")
        if app.bundleIdentifier == "com.apple.finder" {
            if hud { HUD.shared.show(symbol: "exclamationmark.circle", title: L("Finder нельзя завершить", "Finder can’t be quit")) }
            return
        }
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            NSApp.keyWindow?.performClose(nil)
            return
        }
        app.terminate()
        if hud { HUD.shared.show(symbol: "power", title: L("Завершить «\(name)»", "Quit “\(name)”"), icon: app.icon) }
    }

    /// Mission Control: без аргумента — обзор, "1" — рабочий стол, "2" — окна программы.
    private static func missionControl(_ arg: String?) {
        let bin = "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control"
        if let arg, FileManager.default.isExecutableFile(atPath: bin) {
            launch(bin, [arg])
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
        }
    }

    private static func launch(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}

// MARK: - Клавиши

enum Keys {
    static func press(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: down) else { continue }
            e.flags = flags
            e.post(tap: .cghidEventTap)
        }
    }

    /// Медиаклавиши (NX_KEYTYPE_*): громкость, музыка. Показывают системный индикатор.
    static func media(_ key: Int32) {
        for down in [true, false] {
            let state: Int32 = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(
                with: .systemDefined,
                location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
                timestamp: 0,
                windowNumber: 0,
                context: nil,
                subtype: 8,
                data1: Int((key << 16) | (state << 8)),
                data2: -1
            )
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    static func cgFlags(_ raw: UInt) -> CGEventFlags {
        let ns = NSEvent.ModifierFlags(rawValue: raw)
        var f: CGEventFlags = []
        if ns.contains(.command) { f.insert(.maskCommand) }
        if ns.contains(.option) { f.insert(.maskAlternate) }
        if ns.contains(.control) { f.insert(.maskControl) }
        if ns.contains(.shift) { f.insert(.maskShift) }
        if ns.contains(.function) { f.insert(.maskSecondaryFn) }
        return f
    }
}

enum KeyNames {
    private static let names: [Int: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q",
        13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
        24: "=", 25: "9", 26: "7", 27: "−", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I",
        35: "P", 36: "↩", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N",
        46: "M", 47: ".", 48: "⇥", 49: L("Пробел", "Space"), 50: "`", 51: "⌫", 53: "⎋", 117: "⌦",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
        109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15",
        123: "←", 124: "→", 125: "↓", 126: "↑", 115: "↖", 119: "↘", 116: "⇞", 121: "⇟",
    ]

    static func display(keyCode: Int, modifiers: UInt) -> String {
        let m = NSEvent.ModifierFlags(rawValue: modifiers)
        var s = ""
        if m.contains(.function) { s += "fn " }
        if m.contains(.control) { s += "⌃" }
        if m.contains(.option) { s += "⌥" }
        if m.contains(.shift) { s += "⇧" }
        if m.contains(.command) { s += "⌘" }
        return s + (names[keyCode] ?? "#\(keyCode)")
    }
}

// MARK: - Яркость

/// Яркость встроенного экрана через закрытый фреймворк DisplayServices.
enum Brightness {
    private typealias GetFn = @convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (UInt32, Float) -> Int32

    private static let handle = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
    private static let getter: GetFn? = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }
        .map { unsafeBitCast($0, to: GetFn.self) }
    private static let setter: SetFn? = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }
        .map { unsafeBitCast($0, to: SetFn.self) }

    private static var display: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }

    /// Задать яркость встроенного экрана (0…1). false — если не получилось.
    static func set(_ level: Float) -> Bool {
        guard let setter else { return false }
        return setter(display, min(1, max(0, level))) == 0
    }

    static func step(up: Bool, hud: Bool) {
        let id = display
        var value: Float = 0
        guard let getter, let setter, getter(id, &value) == 0 else {
            Keys.media(up ? 2 : 3) // запасной путь — медиаклавиша яркости
            return
        }
        let steps: Float = 16
        let next = min(1, max(0, (value * steps).rounded() / steps + (up ? 1 : -1) / steps))
        _ = setter(id, next)
        if hud {
            HUD.shared.show(symbol: next < 0.01 ? "sun.min" : "sun.max.fill", title: L("Яркость", "Brightness"), level: Double(next))
        }
    }
}

// MARK: - Громкость

/// Громкость устройства вывода по умолчанию через CoreAudio.
enum SystemVolume {
    private static var outputDevice: AudioObjectID? {
        var id = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id)
        return status == noErr && id != 0 ? id : nil
    }

    /// Задать громкость (0…1). false — если у устройства нет регулировки громкости.
    static func set(_ level: Float) -> Bool {
        guard let device = outputDevice else { return false }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(device, &addr) else { return false }
        var value = Float32(min(1, max(0, level)))
        let status = AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        guard status == noErr else { return false }

        // Внизу — выключаем звук, выше — включаем обратно.
        var muteAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(device, &muteAddr) {
            var mute: UInt32 = value < 0.001 ? 1 : 0
            AudioObjectSetPropertyData(device, &muteAddr, 0, nil, UInt32(MemoryLayout<UInt32>.size), &mute)
        }
        return true
    }
}
