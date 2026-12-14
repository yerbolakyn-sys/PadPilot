import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Выбор действия + его параметры. Используется внутри Form/Section.
struct ActionEditor: View {
    let title: String
    @Binding var action: Action

    var body: some View {
        Picker(selection: kindBinding) {
            Label(ActionKind.none.title, systemImage: ActionKind.none.symbol).tag(ActionKind.none)
            ForEach(ActionGroup.allCases) { group in
                Section(group.title) {
                    ForEach(group.kinds) { kind in
                        Label(kind.title, systemImage: kind.symbol).tag(kind)
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                ActionIcon(action: action)
                Text(title)
            }
        }

        switch action.kind {
        case .openApp:
            LabeledContent(L("Программа", "App")) {
                HStack(spacing: 8) {
                    if let icon = action.appIcon {
                        Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                        Text(action.appName)
                    } else {
                        Text(L("Не выбрана", "None")).foregroundStyle(.secondary)
                    }
                    Button(L("Выбрать…", "Choose…")) { chooseApp() }
                }
            }
        case .openSettings:
            Picker(L("Раздел", "Pane"), selection: $action.value) {
                ForEach(SystemPane.all) { pane in
                    Label(pane.title, systemImage: pane.symbol).tag(pane.id)
                }
            }
        case .openURL:
            TextField(L("Ссылка", "URL"), text: $action.value, prompt: Text("https://example.com"))
        case .runShortcut:
            ShortcutPicker(name: $action.value)
        case .keyboardShortcut:
            LabeledContent(L("Сочетание", "Keys")) {
                KeyRecorder(keyCode: $action.keyCode, modifiers: $action.modifiers)
            }
        case .shellCommand:
            TextField(L("Команда", "Command"), text: $action.value, prompt: Text("open ~/Downloads"))
                .font(.system(.body, design: .monospaced))
        case .grokPrompt:
            TextField(L("Запрос для Grok", "Prompt for Grok"), text: $action.value, prompt: Text(L("Например: сделай текст вежливее", "For example: make it more polite")),
                      axis: .vertical)
                .lineLimit(1...4)
            Toggle(L("Заменить выделенный текст ответом", "Replace the selected text with the answer"), isOn: $action.replace)
            grokKeyHint
        case .grokExplain, .grokTranslate, .grokFix, .grokSummarize, .grokAsk, .grokScreen:
            grokKeyHint
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var grokKeyHint: some View {
        if !GrokKeyState.shared.hasKey {
            HStack {
                Label(L("Нужен ключ xAI API", "xAI API key needed"), systemImage: "key").foregroundStyle(.orange)
                Spacer()
                Button(L("Добавить…", "Add…")) { SettingsNavigation.shared.selection = .grok }
            }
            .font(.callout)
        }
    }

    private var kindBinding: Binding<ActionKind> {
        Binding(
            get: { action.kind },
            set: { newKind in
                guard newKind != action.kind else { return }
                action = Action(newKind)
                if newKind == .openApp { DispatchQueue.main.async { chooseApp() } }
            })
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.title = L("Выберите программу", "Choose an app")
        panel.prompt = L("Выбрать", "Choose")
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            action.value = url.path
        }
    }
}

// MARK: - Быстрые команды

final class ShortcutsList: ObservableObject {
    static let shared = ShortcutsList()
    @Published private(set) var names: [String] = []
    private var loaded = false

    func load() {
        guard !loaded else { return }
        loaded = true
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            p.arguments = ["list"]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let names = String(decoding: data, as: UTF8.self)
                .split(separator: "\n").map(String.init).filter { !$0.isEmpty }.sorted()
            DispatchQueue.main.async { self.names = names }
        }
    }
}

struct ShortcutPicker: View {
    @Binding var name: String
    @ObservedObject private var list = ShortcutsList.shared

    var body: some View {
        Group {
            if list.names.isEmpty {
                TextField(L("Быстрая команда", "Shortcut"), text: $name, prompt: Text(L("Название команды", "Shortcut name")))
            } else {
                Picker(L("Быстрая команда", "Shortcut"), selection: $name) {
                    if name.isEmpty { Text(L("Выберите…", "Choose…")).tag("") }
                    if !name.isEmpty, !list.names.contains(name) { Text(name).tag(name) }
                    ForEach(list.names, id: \.self) { Text($0).tag($0) }
                }
            }
        }
        .onAppear { list.load() }
    }
}

// MARK: - Запись сочетания клавиш

struct KeyRecorder: View {
    @Binding var keyCode: Int
    @Binding var modifiers: UInt
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            recording ? stop() : start()
        } label: {
            Text(label)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .frame(minWidth: 150)
                .foregroundStyle(recording ? Color.accentColor : .primary)
        }
        .onDisappear { stop() }
    }

    private var label: String {
        if recording { return L("Нажмите сочетание…", "Press keys…") }
        if keyCode < 0 { return L("Записать сочетание", "Record shortcut") }
        return KeyNames.display(keyCode: keyCode, modifiers: modifiers)
    }

    private func start() {
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift, .function])
            if event.keyCode == 53 && mods.isEmpty { // Esc — отмена
                stop()
                return nil
            }
            keyCode = Int(event.keyCode)
            modifiers = mods.subtracting(isFunctionKey(event.keyCode) ? .function : []).rawValue
            stop()
            return nil
        }
    }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func isFunctionKey(_ code: UInt16) -> Bool {
        [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113,
         123, 124, 125, 126, 115, 119, 116, 121, 117].contains(Int(code))
    }
}
