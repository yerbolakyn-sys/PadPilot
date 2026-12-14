import AppKit
import Combine
import Foundation

// MARK: - Действия

enum ActionKind: String, Codable, CaseIterable, Identifiable {
    case none
    case closeWindow, quitApp, minimize, fullscreen, hideApp
    case missionControl, appWindows, showDesktop, spotlight
    case screenshot, screenshotTool, lockScreen, spaceLeft, spaceRight
    case nextTab, previousTab
    case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute, brightnessUp, brightnessDown
    case openApp, openSettings, openURL, runShortcut, keyboardShortcut, shellCommand
    case grokExplain, grokTranslate, grokFix, grokSummarize, grokPrompt, grokAsk, grokScreen

    var isGrok: Bool { rawValue.hasPrefix("grok") }

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ActionKind(rawValue: raw) ?? .none
    }

    var title: String {
        switch self {
        case .none: "Нет действия"
        case .closeWindow: "Закрыть окно"
        case .quitApp: "Завершить программу"
        case .minimize: "Свернуть окно"
        case .fullscreen: "Полный экран"
        case .hideApp: "Скрыть программу"
        case .missionControl: "Mission Control"
        case .appWindows: "Окна программы"
        case .showDesktop: "Показать рабочий стол"
        case .spotlight: "Spotlight"
        case .screenshot: "Снимок области экрана"
        case .screenshotTool: "Панель снимков экрана"
        case .lockScreen: "Заблокировать экран"
        case .spaceLeft: "Рабочий стол слева"
        case .spaceRight: "Рабочий стол справа"
        case .nextTab: "Следующая вкладка"
        case .previousTab: "Предыдущая вкладка"
        case .playPause: "Пауза / воспроизведение"
        case .nextTrack: "Следующий трек"
        case .previousTrack: "Предыдущий трек"
        case .volumeUp: "Громче"
        case .volumeDown: "Тише"
        case .mute: "Выключить звук"
        case .brightnessUp: "Ярче"
        case .brightnessDown: "Темнее"
        case .openApp: "Открыть программу…"
        case .openSettings: "Открыть настройки…"
        case .openURL: "Открыть ссылку…"
        case .runShortcut: "Быстрая команда…"
        case .keyboardShortcut: "Сочетание клавиш…"
        case .shellCommand: "Команда терминала…"
        case .grokExplain: "Grok: объяснить"
        case .grokTranslate: "Grok: перевести"
        case .grokFix: "Grok: исправить текст"
        case .grokSummarize: "Grok: кратко пересказать"
        case .grokPrompt: "Grok: свой запрос…"
        case .grokAsk: "Grok: задать вопрос"
        case .grokScreen: "Grok: обвести и спросить"
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.dashed"
        case .closeWindow: "xmark.square"
        case .quitApp: "power"
        case .minimize: "minus.square"
        case .fullscreen: "arrow.up.left.and.arrow.down.right"
        case .hideApp: "eye.slash"
        case .missionControl: "rectangle.3.group"
        case .appWindows: "rectangle.stack"
        case .showDesktop: "menubar.dock.rectangle"
        case .spotlight: "magnifyingglass"
        case .screenshot: "camera.viewfinder"
        case .screenshotTool: "camera.on.rectangle"
        case .lockScreen: "lock"
        case .spaceLeft: "arrow.left.square"
        case .spaceRight: "arrow.right.square"
        case .nextTab: "arrow.right.to.line"
        case .previousTab: "arrow.left.to.line"
        case .playPause: "playpause"
        case .nextTrack: "forward"
        case .previousTrack: "backward"
        case .volumeUp: "speaker.wave.3"
        case .volumeDown: "speaker.wave.1"
        case .mute: "speaker.slash"
        case .brightnessUp: "sun.max"
        case .brightnessDown: "sun.min"
        case .openApp: "macwindow"
        case .openSettings: "gearshape"
        case .openURL: "link"
        case .runShortcut: "square.2.layers.3d"
        case .keyboardShortcut: "command"
        case .shellCommand: "terminal"
        case .grokExplain: "questionmark.bubble"
        case .grokTranslate: "character.bubble"
        case .grokFix: "text.badge.checkmark"
        case .grokSummarize: "list.bullet"
        case .grokPrompt: "sparkles"
        case .grokAsk: "bubble.left.and.bubble.right"
        case .grokScreen: "viewfinder"
        }
    }
}

enum ActionGroup: String, CaseIterable, Identifiable {
    case grok, windows, system, media, open, advanced
    var id: String { rawValue }

    var title: String {
        switch self {
        case .grok: "Grok"
        case .windows: "Окна"
        case .system: "Система"
        case .media: "Звук, яркость, музыка"
        case .open: "Открыть"
        case .advanced: "Дополнительно"
        }
    }

    var kinds: [ActionKind] {
        switch self {
        case .windows: [.closeWindow, .quitApp, .minimize, .fullscreen, .hideApp, .nextTab, .previousTab]
        case .system: [.missionControl, .appWindows, .showDesktop, .spotlight, .screenshot, .screenshotTool,
                       .lockScreen, .spaceLeft, .spaceRight]
        case .media: [.playPause, .nextTrack, .previousTrack, .volumeUp, .volumeDown, .mute,
                      .brightnessUp, .brightnessDown]
        case .open: [.openApp, .openSettings, .openURL]
        case .advanced: [.runShortcut, .keyboardShortcut, .shellCommand]
        case .grok: [.grokExplain, .grokTranslate, .grokFix, .grokSummarize, .grokAsk, .grokScreen, .grokPrompt]
        }
    }
}

struct Action: Codable, Equatable {
    var kind: ActionKind = .none
    /// Путь к программе, id раздела настроек, ссылка, имя быстрой команды или текст команды.
    var value: String = ""
    var keyCode: Int = -1
    var modifiers: UInt = 0
    /// Для «Grok: свой запрос»: заменить выделенный текст ответом вместо показа панели.
    var replace = false

    static let none = Action()

    init(_ kind: ActionKind = .none, value: String = "", keyCode: Int = -1, modifiers: UInt = 0) {
        self.kind = kind
        self.value = value
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decodeIfPresent(ActionKind.self, forKey: .kind)) ?? .none
        value = (try? c.decodeIfPresent(String.self, forKey: .value)) ?? ""
        keyCode = (try? c.decodeIfPresent(Int.self, forKey: .keyCode)) ?? -1
        modifiers = (try? c.decodeIfPresent(UInt.self, forKey: .modifiers)) ?? 0
        replace = (try? c.decodeIfPresent(Bool.self, forKey: .replace)) ?? false
    }

    var isNone: Bool { kind == .none }

    var appName: String {
        let name = FileManager.default.displayName(atPath: value)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Человекочитаемое описание для интерфейса и подсказок.
    var title: String {
        switch kind {
        case .openApp: value.isEmpty ? "Открыть программу" : "Открыть \(appName)"
        case .openSettings: SystemPane.find(value)?.title ?? "Системные настройки"
        case .openURL: value.isEmpty ? "Открыть ссылку" : (URL(string: value)?.host ?? value)
        case .runShortcut: value.isEmpty ? "Быстрая команда" : "«\(value)»"
        case .keyboardShortcut: keyCode < 0 ? "Сочетание клавиш" : KeyNames.display(keyCode: keyCode, modifiers: modifiers)
        case .shellCommand: "Команда терминала"
        case .grokPrompt:
            value.isEmpty ? "Grok: свой запрос" : "Grok: «\(value.count > 28 ? String(value.prefix(28)) + "…" : value)»"
        default: kind.title.replacingOccurrences(of: "…", with: "")
        }
    }

    var symbol: String {
        if kind == .openSettings, let pane = SystemPane.find(value) { return pane.symbol }
        return kind.symbol
    }

    /// Иконка программы для действия «Открыть программу».
    var appIcon: NSImage? {
        guard kind == .openApp, !value.isEmpty, FileManager.default.fileExists(atPath: value) else { return nil }
        return NSWorkspace.shared.icon(forFile: value)
    }
}

// MARK: - Разделы Системных настроек

struct SystemPane: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String

    static let all: [SystemPane] = [
        SystemPane(id: "", title: "Системные настройки", symbol: "gearshape"),
        SystemPane(id: "com.apple.wifi-settings-extension", title: "Wi‑Fi", symbol: "wifi"),
        SystemPane(id: "com.apple.BluetoothSettings", title: "Bluetooth", symbol: "dot.radiowaves.left.and.right"),
        SystemPane(id: "com.apple.Network-Settings.extension", title: "Сеть", symbol: "network"),
        SystemPane(id: "com.apple.Sound-Settings.extension", title: "Звук", symbol: "speaker.wave.2"),
        SystemPane(id: "com.apple.Displays-Settings.extension", title: "Дисплеи", symbol: "display"),
        SystemPane(id: "com.apple.Battery-Settings.extension", title: "Аккумулятор", symbol: "battery.75percent"),
        SystemPane(id: "com.apple.Trackpad-Settings.extension", title: "Трекпад", symbol: "rectangle.and.hand.point.up.left"),
        SystemPane(id: "com.apple.Keyboard-Settings.extension", title: "Клавиатура", symbol: "keyboard"),
        SystemPane(id: "com.apple.Notifications-Settings.extension", title: "Уведомления", symbol: "bell.badge"),
        SystemPane(id: "com.apple.Focus-Settings.extension", title: "Фокусирование", symbol: "moon"),
        SystemPane(id: "com.apple.Appearance-Settings.extension", title: "Оформление", symbol: "circle.lefthalf.filled"),
        SystemPane(id: "com.apple.Wallpaper-Settings.extension", title: "Обои", symbol: "photo"),
        SystemPane(id: "com.apple.Desktop-Settings.extension", title: "Рабочий стол и Dock", symbol: "dock.rectangle"),
        SystemPane(id: "com.apple.ControlCenter-Settings.extension", title: "Пункт управления", symbol: "switch.2"),
        SystemPane(id: "com.apple.settings.PrivacySecurity.extension", title: "Конфиденциальность и безопасность", symbol: "hand.raised"),
        SystemPane(id: "com.apple.Accessibility-Settings.extension", title: "Универсальный доступ", symbol: "accessibility"),
        SystemPane(id: "com.apple.Users-Groups-Settings.extension", title: "Пользователи и группы", symbol: "person.2"),
        SystemPane(id: "com.apple.systempreferences.GeneralSettings", title: "Основные", symbol: "gear"),
        SystemPane(id: "com.apple.Software-Update-Settings.extension", title: "Обновление ПО", symbol: "arrow.triangle.2.circlepath"),
        SystemPane(id: "com.apple.settings.Storage", title: "Хранилище", symbol: "internaldrive"),
        SystemPane(id: "com.apple.Print-Scan-Settings.extension", title: "Принтеры и сканеры", symbol: "printer"),
    ]

    static func find(_ id: String) -> SystemPane? { all.first { $0.id == id } }
}

// MARK: - Углы и края

enum Corner: String, Codable, CaseIterable, Identifiable {
    case topLeft, topRight, bottomLeft, bottomRight
    var id: String { rawValue }
    var isTop: Bool { self == .topLeft || self == .topRight }
    var isLeft: Bool { self == .topLeft || self == .bottomLeft }

    var title: String {
        switch self {
        case .topLeft: "Левый верхний угол"
        case .topRight: "Правый верхний угол"
        case .bottomLeft: "Левый нижний угол"
        case .bottomRight: "Правый нижний угол"
        }
    }
}

struct CornerConfig: Codable, Equatable {
    var tap: Action = .none
    var hold: Action = .none
    var isEmpty: Bool { tap.isNone && hold.isNone }
}

struct CornerSet: Codable, Equatable {
    var topLeft = CornerConfig()
    var topRight = CornerConfig()
    var bottomLeft = CornerConfig()
    var bottomRight = CornerConfig()

    subscript(_ c: Corner) -> CornerConfig {
        get {
            switch c {
            case .topLeft: topLeft
            case .topRight: topRight
            case .bottomLeft: bottomLeft
            case .bottomRight: bottomRight
            }
        }
        set {
            switch c {
            case .topLeft: topLeft = newValue
            case .topRight: topRight = newValue
            case .bottomLeft: bottomLeft = newValue
            case .bottomRight: bottomRight = newValue
            }
        }
    }
}

enum Edge: String, Codable, CaseIterable, Identifiable {
    case left, right, top, bottom
    var id: String { rawValue }
    var isVertical: Bool { self == .left || self == .right }

    var title: String {
        switch self {
        case .left: "Левый край"
        case .right: "Правый край"
        case .top: "Верхний край"
        case .bottom: "Нижний край"
        }
    }

    var positiveTitle: String { isVertical ? "Вверх" : "Вправо" }
    var negativeTitle: String { isVertical ? "Вниз" : "Влево" }
}

enum EdgeMode: String, Codable, CaseIterable, Identifiable {
    case none, volume, brightness, tabs, tracks, spaces, zoom, custom
    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = EdgeMode(rawValue: raw) ?? .none
    }

    var title: String {
        switch self {
        case .none: "Нет действия"
        case .volume: "Громкость"
        case .brightness: "Яркость экрана"
        case .tabs: "Переключение вкладок"
        case .tracks: "Треки"
        case .spaces: "Рабочие столы"
        case .zoom: "Масштаб (⌘+ / ⌘−)"
        case .custom: "Свои действия"
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.dashed"
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .tabs: "square.on.square"
        case .tracks: "music.note"
        case .spaces: "rectangle.split.3x1"
        case .zoom: "plus.magnifyingglass"
        case .custom: "slider.horizontal.3"
        }
    }

    /// Плавные режимы срабатывают часто, дискретные — реже.
    var isContinuous: Bool { self == .volume || self == .brightness || self == .zoom }

    /// Уровень задаётся положением пальца, а не шагами.
    var isAbsolute: Bool { self == .volume || self == .brightness }
}

struct EdgeConfig: Codable, Equatable {
    var mode: EdgeMode = .none
    var positive: Action = .none
    var negative: Action = .none

    /// Действия для движения вверх/вправо и вниз/влево.
    var actions: (positive: Action, negative: Action) {
        switch mode {
        case .none: (.none, .none)
        case .volume: (Action(.volumeUp), Action(.volumeDown))
        case .brightness: (Action(.brightnessUp), Action(.brightnessDown))
        case .tabs: (Action(.nextTab), Action(.previousTab))
        case .tracks: (Action(.nextTrack), Action(.previousTrack))
        case .spaces: (Action(.spaceRight), Action(.spaceLeft))
        case .zoom: (Action(.keyboardShortcut, keyCode: 24, modifiers: NSEvent.ModifierFlags.command.rawValue),
                     Action(.keyboardShortcut, keyCode: 27, modifiers: NSEvent.ModifierFlags.command.rawValue))
        case .custom: (positive, negative)
        }
    }
}

struct EdgeSet: Codable, Equatable {
    var left = EdgeConfig()
    var right = EdgeConfig()
    var top = EdgeConfig()
    var bottom = EdgeConfig()

    subscript(_ e: Edge) -> EdgeConfig {
        get {
            switch e {
            case .left: left
            case .right: right
            case .top: top
            case .bottom: bottom
            }
        }
        set {
            switch e {
            case .left: left = newValue
            case .right: right = newValue
            case .top: top = newValue
            case .bottom: bottom = newValue
            }
        }
    }
}

// MARK: - Рисование

enum DrawModifier: String, Codable, CaseIterable, Identifiable {
    case option, control, fn, controlOption, commandOption
    var id: String { rawValue }

    var title: String {
        switch self {
        case .option: "⌥ Option"
        case .control: "⌃ Control"
        case .fn: "fn / 🌐"
        case .controlOption: "⌃⌥ Control + Option"
        case .commandOption: "⌘⌥ Command + Option"
        }
    }

    var short: String {
        switch self {
        case .option: "⌥"
        case .control: "⌃"
        case .fn: "fn"
        case .controlOption: "⌃⌥"
        case .commandOption: "⌘⌥"
        }
    }

    var flags: NSEvent.ModifierFlags {
        switch self {
        case .option: .option
        case .control: .control
        case .fn: .function
        case .controlOption: [.control, .option]
        case .commandOption: [.command, .option]
        }
    }

    var isHeld: Bool {
        NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(flags)
    }
}

struct DrawGesture: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    /// id фигуры из встроенной библиотеки или nil, если жест нарисован пользователем.
    var builtin: String?
    var samples: [[CGPoint]] = []
    var action: Action = .none
    var enabled = true

    var templates: [[CGPoint]] {
        if let builtin, let shape = ShapeLibrary.shape(builtin) { return [shape.points] }
        return samples
    }

    var previewPoints: [CGPoint] { templates.first ?? [] }
}

// MARK: - Все настройки

struct AppSettings: Codable, Equatable {
    var enabled = true
    var corners = CornerSet()
    var edges = EdgeSet()
    var drawingEnabled = true
    var drawingModifier: DrawModifier = .option
    var gestures: [DrawGesture] = []
    /// Доля ширины тачпада под угловую зону (зона квадратная).
    var cornerSize = 0.13
    /// Доля ширины тачпада под краевую полосу.
    var edgeWidth = 0.07
    var holdDuration = 0.5
    /// Шаг громкости/яркости в долях высоты тачпада.
    var slideStep = 0.06
    var recognitionThreshold = 0.72
    var haptics = true
    var showHUD = true

    // Grok
    var grokModel = "grok-4.7"
    var grokFastModel = "grok-4.20-0309-non-reasoning"
    var grokLanguage = "русский"
    var grokSecondLanguage = "английский"
    /// Версия схемы настроек — для добавления новых жестов существующим пользователям.
    var version = 2

    init() {}

    static var grokGestures: [DrawGesture] {
        [
            DrawGesture(name: "Объяснить", builtin: "question", action: Action(.grokExplain)),
            DrawGesture(name: "Перевести", builtin: "T", action: Action(.grokTranslate)),
            DrawGesture(name: "Исправить", builtin: "check", action: Action(.grokFix)),
            DrawGesture(name: "Обвести и спросить", builtin: "O", action: Action(.grokScreen)),
            DrawGesture(name: "Спросить Grok", builtin: "G", action: Action(.grokAsk)),
        ]
    }

    static var defaults: AppSettings {
        var s = AppSettings()
        s.corners.topRight = CornerConfig(tap: Action(.closeWindow), hold: Action(.quitApp))
        s.corners.topLeft = CornerConfig(tap: Action(.missionControl))
        s.corners.bottomLeft = CornerConfig(tap: Action(.showDesktop))
        s.corners.bottomRight = CornerConfig(tap: Action(.screenshot))
        s.edges.right = EdgeConfig(mode: .volume)
        s.edges.left = EdgeConfig(mode: .brightness)
        s.edges.top = EdgeConfig(mode: .tabs)
        s.edges.bottom = EdgeConfig(mode: .none)

        func app(_ path: String) -> Action { Action(.openApp, value: path) }
        s.gestures = [
            DrawGesture(name: "Claude", builtin: "C", action: app("/Applications/Claude.app")),
            DrawGesture(name: "Safari", builtin: "S", action: app("/Applications/Safari.app")),
            DrawGesture(name: "Заметки", builtin: "N", action: app("/System/Applications/Notes.app")),
            DrawGesture(name: "Музыка", builtin: "M", action: app("/System/Applications/Music.app")),
        ] + grokGestures
        s.corners.topLeft.hold = Action(.grokAsk)
        return s
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings.defaults
        func v<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        enabled = v(.enabled, d.enabled)
        corners = v(.corners, d.corners)
        edges = v(.edges, d.edges)
        drawingEnabled = v(.drawingEnabled, d.drawingEnabled)
        drawingModifier = v(.drawingModifier, d.drawingModifier)
        gestures = v(.gestures, d.gestures)
        cornerSize = v(.cornerSize, d.cornerSize)
        edgeWidth = v(.edgeWidth, d.edgeWidth)
        holdDuration = v(.holdDuration, d.holdDuration)
        slideStep = v(.slideStep, d.slideStep)
        recognitionThreshold = v(.recognitionThreshold, d.recognitionThreshold)
        haptics = v(.haptics, d.haptics)
        showHUD = v(.showHUD, d.showHUD)
        grokModel = v(.grokModel, d.grokModel)
        grokFastModel = v(.grokFastModel, d.grokFastModel)
        grokLanguage = v(.grokLanguage, d.grokLanguage)
        grokSecondLanguage = v(.grokSecondLanguage, d.grokSecondLanguage)
        version = v(.version, 1)

        // Миграция: добавить Grok-жесты тем, у кого настройки были созданы раньше.
        if version < 2 {
            let used = Set(gestures.compactMap(\.builtin))
            gestures += AppSettings.grokGestures.filter { !used.contains($0.builtin ?? "") }
            if corners.topLeft.hold.isNone { corners.topLeft.hold = Action(.grokAsk) }
            version = 2
        }
    }
}

// MARK: - Хранилище

final class ConfigStore: ObservableObject {
    static let shared = ConfigStore()

    @Published var settings: AppSettings {
        didSet { if settings != oldValue { scheduleSave() } }
    }

    let fileURL: URL
    let isFirstLaunch: Bool
    private var saveWork: DispatchWorkItem?

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PadPilot", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("settings.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) {
            settings = decoded
            isFirstLaunch = false
        } else {
            settings = .defaults
            isFirstLaunch = true
        }
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.save() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(settings) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func resetToDefaults() {
        settings = .defaults
    }
}
