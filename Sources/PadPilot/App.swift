import AppKit
import Combine
import ServiceManagement
import SwiftUI

@main
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            // --lang en|ru — язык снимков, --defaults — исходные настройки (файл настроек не трогаем)
            if let l = args.firstIndex(of: "--lang"), l + 1 < args.count, let lang = AppLanguage(rawValue: args[l + 1]) {
                Lang.overrideForSession(lang)
            }
            ConfigStore.shared.readOnly = true
            MultitouchManager.shared.start() // чтобы на снимках был виден подключённый тачпад
            // Процесс, запущенный из терминала, не наследует разрешение программы, — на снимках показываем обычное состояние.
            Permissions.shared.showAsGranted()
            if args.contains("--defaults") { ConfigStore.shared.settings = .defaults }
            Snapshot.renderAll(to: args[i + 1])
            NSApp.terminate(nil)
            return
        }
        if args.contains("--grok-selftest") {
            Task { @MainActor in
                await GrokSelfTest.run()
                exit(0)
            }
            return
        }

        MultitouchManager.shared.onFrame = { touches, _, device in
            GestureEngine.shared.handle(touches, device: device)
            DemoOverlay.shared.feed(touches, device: device)
        }
        MultitouchManager.shared.start()

        let permissions = Permissions.shared
        permissions.onChange = { granted in
            if granted { EventSuppressor.shared.start() }
        }
        if permissions.accessibility {
            EventSuppressor.shared.start()
        } else if !ConfigStore.shared.isFirstLaunch {
            permissions.requestAccessibility()
        }
        permissions.startMonitoring()

        setUpStatusItem()
        DemoOverlay.shared.restoreIfNeeded()

        // После сна тачпады нужно подключить заново.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { MultitouchManager.shared.start() }
        }

        ConfigStore.shared.$settings.map(\.enabled).removeDuplicates()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.updateStatusIcon() } }
            .store(in: &cancellables)

        if ConfigStore.shared.isFirstLaunch || !permissions.accessibility {
            ConfigStore.shared.save()
            SettingsWindowController.shared.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindowController.shared.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        CGAssociateMouseAndMouseCursorPosition(1)
        ConfigStore.shared.save()
        MultitouchManager.shared.stop()
    }

    // MARK: Строка меню

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        updateStatusIcon()
    }

    private func updateStatusIcon() {
        let enabled = ConfigStore.shared.settings.enabled
        let image = NSImage(systemSymbolName: "rectangle.and.hand.point.up.left.fill",
                            accessibilityDescription: "PadPilot")
        image?.isTemplate = true
        statusItem?.button?.image = image
        statusItem?.button?.appearsDisabled = !enabled
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let store = ConfigStore.shared

        let header = NSMenuItem(title: "PadPilot", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let toggle = NSMenuItem(title: L("Жесты включены", "Gestures enabled"), action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.state = store.settings.enabled ? .on : .off
        toggle.target = self
        menu.addItem(toggle)

        if !Permissions.shared.accessibility {
            let warn = NSMenuItem(title: L("⚠︎ Нужен доступ «Универсальный доступ»…", "⚠︎ Accessibility access needed…"),
                                  action: #selector(openAccessibility), keyEquivalent: "")
            warn.target = self
            menu.addItem(warn)
        }
        if !MultitouchManager.shared.isRunning {
            let warn = NSMenuItem(title: L("⚠︎ Тачпад не найден — перезапустить", "⚠︎ Trackpad not found — restart"), action: #selector(restartTracking),
                                  keyEquivalent: "")
            warn.target = self
            menu.addItem(warn)
        }

        let last = NSMenuItem(title: L("Последний рисунок: \(GestureEngine.shared.lastRecognition)", "Last drawing: \(GestureEngine.shared.lastRecognition)"),
                              action: nil, keyEquivalent: "")
        last.isEnabled = false
        menu.addItem(last)

        menu.addItem(.separator())
        let ask = NSMenuItem(title: L("Спросить Grok…", "Ask Grok…"), action: #selector(askGrok), keyEquivalent: "")
        ask.target = self
        ask.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
        menu.addItem(ask)
        let demo = NSMenuItem(title: L("Демо-режим для записи видео", "Demo mode for video recording"), action: #selector(toggleDemo), keyEquivalent: "")
        demo.state = DemoOverlay.shared.isOn ? .on : .off
        demo.target = self
        menu.addItem(demo)
        let settings = NSMenuItem(title: L("Настройки…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L("Выйти из PadPilot", "Quit PadPilot"), action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
    }

    @objc private func toggleEnabled() { ConfigStore.shared.settings.enabled.toggle() }
    @objc private func toggleDemo() { DemoOverlay.shared.setOn(!DemoOverlay.shared.isOn) }
    @objc private func openSettings() { SettingsWindowController.shared.show() }
    @objc private func askGrok() { ActionRunner.run(Action(.grokAsk), origin: .test) }
    @objc private func openAccessibility() { Permissions.shared.requestAccessibility() }
    @objc private func restartTracking() { MultitouchManager.shared.start() }
}

// MARK: - Разрешения

final class Permissions: ObservableObject {
    static let shared = Permissions()

    @Published private(set) var accessibility = AXIsProcessTrusted()
    var onChange: ((Bool) -> Void)?
    private var timer: Timer?

    func startMonitoring() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        let value = AXIsProcessTrusted()
        if value != accessibility {
            accessibility = value
            onChange?(value)
        }
    }

    func showAsGranted() { accessibility = true }

    func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            openAccessibilitySettings()
        }
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("PadPilot: автозапуск: \(error.localizedDescription)")
        }
    }
}
