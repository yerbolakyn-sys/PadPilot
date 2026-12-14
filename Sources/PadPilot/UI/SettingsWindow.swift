import AppKit
import SwiftUI

enum Pane: String, CaseIterable, Identifiable {
    case general, grok, corners, edges, drawing, help
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: L("Основные", "General")
        case .grok: "Grok"
        case .corners: L("Углы", "Corners")
        case .edges: L("Края", "Edges")
        case .drawing: L("Рисование", "Drawing")
        case .help: L("Как пользоваться", "How to use")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .grok: "sparkles"
        case .corners: "square.dashed.inset.filled"
        case .edges: "arrow.up.and.down"
        case .drawing: "scribble.variable"
        case .help: "questionmark"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .grok: Color(white: 0.15)
        case .corners: .blue
        case .edges: .orange
        case .drawing: .purple
        case .help: .teal
        }
    }
}

final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var selection: Pane? = .corners
}

struct SettingsRootView: View {
    @ObservedObject private var nav = SettingsNavigation.shared
    @ObservedObject private var lang = Lang.shared
    private var selection: Pane? { nav.selection }

    var body: some View {
        content.id(lang.choice) // смена языка — перестраиваем окно целиком
    }

    private var content: some View {
        NavigationSplitView {
            List(selection: $nav.selection) {
                Section {
                    SidebarHeader()
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 10, trailing: 4))
                        .selectionDisabled()
                }
                Section {
                    ForEach(Pane.allCases) { pane in
                        Label {
                            Text(pane.title)
                        } icon: {
                            SettingsIcon(symbol: pane.symbol, color: pane.color)
                        }
                        .tag(pane)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 220, max: 260)
        } detail: {
            Group {
                switch selection ?? .corners {
                case .general: GeneralPane()
                case .grok: GrokPane()
                case .corners: CornersPane()
                case .edges: EdgesPane()
                case .drawing: DrawingPane()
                case .help: HelpPane()
                }
            }
            .navigationTitle((selection ?? .corners).title)
        }
    }
}

struct SidebarHeader: View {
    @EnvironmentObject var store: ConfigStore
    @EnvironmentObject var permissions: Permissions

    var body: some View {
        HStack(spacing: 10) {
            AppIconView(size: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("PadPilot").font(.system(size: 13, weight: .semibold))
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(statusText).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var statusColor: Color {
        if !permissions.accessibility { return .orange }
        return store.settings.enabled ? .green : .secondary
    }

    private var statusText: String {
        if !permissions.accessibility { return L("Нужен доступ", "Access needed") }
        return store.settings.enabled ? L("Жесты работают", "Gestures active") : L("Выключено", "Off")
    }
}

// MARK: - Окно

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private convenience init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 820, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "PadPilot"
        window.titlebarAppearsTransparent = true
        window.toolbarStyle = .unified
        window.minSize = NSSize(width: 720, height: 520)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Self.rootView())
        window.setFrameAutosaveName("PadPilotSettings")
        if !window.setFrameUsingName("PadPilotSettings") { window.center() }
        self.init(window: window)
        window.delegate = self
    }

    static func rootView(pane: Pane = .corners) -> some View {
        SettingsNavigation.shared.selection = pane
        return SettingsRootView()
            .environmentObject(ConfigStore.shared)
            .environmentObject(GestureEngine.shared)
            .environmentObject(Permissions.shared)
    }

    func show(pane: Pane) {
        SettingsNavigation.shared.selection = pane
        show()
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        ConfigStore.shared.save()
        DispatchQueue.main.async { NSApp.setActivationPolicy(.accessory) }
    }
}

// MARK: - Снимки интерфейса (для проверки вёрстки: PadPilot --snapshot <папка>)

enum Snapshot {
    static func renderAll(to dir: String) {
        let url = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        for pane in Pane.allCases {
            render(SettingsWindowController.rootView(pane: pane), size: NSSize(width: 820, height: 620),
                   to: url.appendingPathComponent("pane-\(pane.rawValue).png"))
        }
        var g = ConfigStore.shared.settings.gestures.first ?? DrawGesture(name: L("Новый", "New"))
        render(GestureEditor(draft: g, isNew: false, onSave: { _ in }, onDelete: {})
                .environmentObject(ConfigStore.shared).environmentObject(GestureEngine.shared),
               size: NSSize(width: 540, height: 640), to: url.appendingPathComponent("gesture-editor.png"))

        let convo = GrokConversation()
        convo.title = L("Объяснение", "Explanation"); convo.symbol = "questionmark.bubble"; convo.model = "grok-4.20-0309-non-reasoning"
        convo.contextLabel = L("Выделенный текст", "Selected text"); convo.contextText = "Segmentation fault (core dumped)"
        convo.turns = [.init(question: nil, answer: L("**Segmentation fault** — программа обратилась к памяти, к которой у неё нет доступа.\n\nЧастые причины:\n• разыменование `nil`/нулевого указателя\n• выход за границы массива\n• использование уже освобождённой памяти\n\nЗапустите программу под отладчиком (`lldb`) — он покажет строку, где произошёл сбой.",
                                                           "**Segmentation fault** means the program touched memory it isn’t allowed to access.\n\nCommon causes:\n• dereferencing a `nil` / null pointer\n• reading past the end of an array\n• using memory that was already freed\n\nRun it under a debugger (`lldb`) to see the exact line where it crashed.")
        )]
        convo.canReplace = true
        render(GrokPanelView(model: convo), size: NSSize(width: 460, height: 420),
               to: url.appendingPathComponent("grok-panel.png"))

        let hud = HUDModel()
        hud.symbol = "xmark.square"; hud.title = L("Закрыть окно", "Close window"); hud.visible = true
        render(HUDView(model: hud).padding(30), size: NSSize(width: 320, height: 200),
               to: url.appendingPathComponent("hud.png"))

        let demo = DemoModel()
        let now = CACurrentMediaTime()
        let c: [CGPoint] = (0...40).map { i in
            let a = (60 + Double(i) * 6) * .pi / 180
            return CGPoint(x: 0.5 + 0.2 * cos(a), y: 0.5 + 0.3 * sin(a))
        }
        demo.trail = c.map { .init(point: $0, time: now) }
        demo.fingers = [c.last!]
        demo.zone = .drawing
        demo.modifierHeld = true
        demo.caption = .init(trigger: L("Рисунок «C»", "Drawing “C”"), title: L("Открыть Claude", "Open Claude"), symbol: "macwindow", icon: nil, failed: false)
        render(DemoView(model: demo).background(Color.gray), size: NSSize(width: 380, height: 330),
               to: url.appendingPathComponent("demo.png"))
    }

    private static func render<V: View>(_ view: V, size: NSSize, to file: URL) {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        window.orderFrontRegardless()
        for _ in 0..<6 { RunLoop.main.run(until: Date().addingTimeInterval(0.15)) }
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
        window.orderOut(nil)
    }
}
