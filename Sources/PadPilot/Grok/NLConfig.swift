import AppKit
import Foundation

/// Одно предложенное Grok изменение настроек.
struct ConfigProposal: Identifiable {
    let id = UUID()
    let target: String
    let detail: String
    let symbol: String
    let icon: NSImage?
    let problem: String?
    let apply: (inout AppSettings) -> Void
}

/// «Настроить словами»: Grok превращает фразу в список изменений, пользователь подтверждает.
final class NLConfigurator: ObservableObject {
    @Published var request = ""
    @Published private(set) var isWorking = false
    @Published private(set) var summary = ""
    @Published private(set) var proposals: [ConfigProposal] = []
    @Published private(set) var error: String?
    @Published private(set) var applied = false

    private var task: Task<Void, Never>?

    var applicable: [ConfigProposal] { proposals.filter { $0.problem == nil } }

    func propose() {
        let text = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isWorking else { return }
        task?.cancel()
        isWorking = true
        error = nil
        proposals = []
        summary = ""
        applied = false

        let settings = ConfigStore.shared.settings
        let apps = Self.installedApps()
        let instructions = Self.instructions(settings: settings, appNames: apps.keys.sorted())
        task = Task { @MainActor in
            do {
                let json = try await GrokClient.shared.respond(
                    model: settings.grokModel, instructions: instructions,
                    messages: [GrokMessage(role: .user, text: text)],
                    jsonSchema: (name: "padpilot_changes", schema: Self.schema))
                let parsed = try Self.parse(json, apps: apps)
                summary = parsed.summary
                proposals = parsed.proposals
                if proposals.isEmpty { error = "Grok не нашёл, что изменить. Попробуйте сформулировать иначе." }
            } catch {
                self.error = error.localizedDescription
            }
            isWorking = false
        }
    }

    func applyAll() {
        var s = ConfigStore.shared.settings
        for p in applicable { p.apply(&s) }
        ConfigStore.shared.settings = s
        applied = true
        proposals = []
        request = ""
        HUD.shared.show(symbol: "checkmark.circle.fill", title: "Настройки обновлены")
    }

    func discard() {
        task?.cancel()
        proposals = []
        summary = ""
        error = nil
        isWorking = false
    }

    // MARK: Запрос к Grok

    private static let allowedKinds: [ActionKind] = ActionKind.allCases.filter { $0 != .keyboardShortcut }
    private static let edgeModes: [EdgeMode] = EdgeMode.allCases.filter { $0 != .custom }

    static var schema: [String: Any] {
        let change: [String: Any] = [
            "type": "object",
            "properties": [
                "target": ["type": "string", "enum": ["corner", "edge", "gesture"]],
                "corner": ["type": "string", "enum": Corner.allCases.map(\.rawValue) + ["none"]],
                "trigger": ["type": "string", "enum": ["tap", "hold", "none"]],
                "edge": ["type": "string", "enum": Edge.allCases.map(\.rawValue) + ["none"]],
                "edge_mode": ["type": "string", "enum": edgeModes.map(\.rawValue)],
                "shape": ["type": "string", "enum": ShapeLibrary.all.map(\.id) + ["none"]],
                "gesture_name": ["type": "string"],
                "action": ["type": "string", "enum": allowedKinds.map(\.rawValue)],
                "value": ["type": "string"],
            ],
            "required": ["target", "corner", "trigger", "edge", "edge_mode", "shape", "gesture_name", "action", "value"],
            "additionalProperties": false,
        ]
        return [
            "type": "object",
            "properties": [
                "summary": ["type": "string"],
                "changes": ["type": "array", "items": change],
            ],
            "required": ["summary", "changes"],
            "additionalProperties": false,
        ]
    }

    static func instructions(settings: AppSettings, appNames: [String]) -> String {
        let kinds = allowedKinds.map { "\($0.rawValue) — \($0.title)" }.joined(separator: "\n")
        let modes = edgeModes.map { "\($0.rawValue) — \($0.title)" }.joined(separator: "\n")
        let shapes = ShapeLibrary.all.map { "\($0.id) (\($0.name))" }.joined(separator: ", ")
        let panes = SystemPane.all.map { "\($0.id.isEmpty ? "\"\"" : $0.id) — \($0.title)" }.joined(separator: "\n")
        return """
        Ты настраиваешь PadPilot — программу жестов тачпада macOS. Преобразуй просьбу пользователя в список изменений по JSON‑схеме.

        Цели:
        - corner: угол тачпада (corner: topLeft/topRight/bottomLeft/bottomRight), trigger: tap (касание) или hold (удержание). Поле action — что делать.
        - edge: край тачпада (edge: left/right/top/bottom), edge_mode — режим скольжения вдоль края.
        - gesture: нарисованная фигура (shape — id из библиотеки), gesture_name — короткое название, action — действие. action "none" для gesture означает удалить жест.
        Неиспользуемые поля заполняй значением "none" (для строк — пустой строкой, edge_mode — "none").

        Действия (action):
        \(kinds)

        Поле value:
        - openApp — точное имя программы из списка установленных.
        - openSettings — id раздела из списка ниже.
        - openURL — ссылка; runShortcut — имя быстрой команды; shellCommand — команда zsh.
        - grokPrompt — инструкция для Grok (например «сделай текст вежливее»).
        - для остальных — пустая строка.

        Режимы краёв (edge_mode):
        \(modes)

        Фигуры: \(shapes)

        Разделы настроек:
        \(panes)

        Установленные программы: \(appNames.joined(separator: ", "))

        Текущие настройки:
        \(describe(settings))

        Меняй только то, о чём просят. Если фигура уже занята другим жестом и пользователь не просил её заменить — выбери свободную. summary — одно предложение по‑русски о том, что будет сделано.
        """
    }

    static func describe(_ s: AppSettings) -> String {
        var lines: [String] = []
        for c in Corner.allCases {
            let cfg = s.corners[c]
            lines.append("corner \(c.rawValue): tap=\(cfg.tap.kind.rawValue)\(cfg.tap.value.isEmpty ? "" : "(\(cfg.tap.title))"), hold=\(cfg.hold.kind.rawValue)\(cfg.hold.value.isEmpty ? "" : "(\(cfg.hold.title))")")
        }
        for e in Edge.allCases { lines.append("edge \(e.rawValue): \(s.edges[e].mode.rawValue)") }
        for g in s.gestures {
            lines.append("gesture \(g.builtin ?? "custom") «\(g.name)»: \(g.action.kind.rawValue) \(g.action.title)")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Разбор ответа

    static func parse(_ json: String, apps: [String: String]) throws -> (summary: String, proposals: [ConfigProposal]) {
        guard let data = json.data(using: .utf8),
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GrokError.badResponse
        }
        let summary = root["summary"] as? String ?? ""
        let changes = root["changes"] as? [[String: Any]] ?? []
        return (summary, changes.compactMap { proposal(from: $0, apps: apps) })
    }

    private static func proposal(from c: [String: Any], apps: [String: String]) -> ConfigProposal? {
        func str(_ k: String) -> String { (c[k] as? String) ?? "" }
        let kind = ActionKind(rawValue: str("action")) ?? .none
        var action = Action(kind)
        var problem: String?

        switch kind {
        case .openApp:
            if let path = resolveApp(str("value"), apps: apps) {
                action.value = path
            } else {
                problem = "Программа «\(str("value"))» не найдена"
            }
        case .openSettings:
            action.value = SystemPane.find(str("value"))?.id ?? ""
        case .openURL, .runShortcut, .shellCommand, .grokPrompt:
            action.value = str("value")
            if action.value.isEmpty { problem = "Не указан параметр" }
        default:
            break
        }
        let icon = action.appIcon

        switch str("target") {
        case "corner":
            guard let corner = Corner(rawValue: str("corner")) else { return nil }
            let hold = str("trigger") == "hold"
            return ConfigProposal(
                target: "\(corner.title) · \(hold ? "удержание" : "касание")",
                detail: action.title, symbol: action.symbol, icon: icon, problem: problem
            ) { s in
                if hold { s.corners[corner].hold = action } else { s.corners[corner].tap = action }
            }

        case "edge":
            guard let edge = Edge(rawValue: str("edge")), let mode = EdgeMode(rawValue: str("edge_mode")) else { return nil }
            return ConfigProposal(target: edge.title, detail: mode.title, symbol: mode.symbol, icon: nil, problem: nil) { s in
                s.edges[edge].mode = mode
            }

        case "gesture":
            guard let shape = ShapeLibrary.shape(str("shape")) else { return nil }
            let name = str("gesture_name").isEmpty ? shape.name : str("gesture_name")
            if kind == .none {
                return ConfigProposal(target: "Жест «\(shape.name)»", detail: "Удалить", symbol: "trash", icon: nil,
                                      problem: nil) { s in
                    s.gestures.removeAll { $0.builtin == shape.id }
                }
            }
            return ConfigProposal(target: "Рисунок «\(shape.name)» · \(name)", detail: action.title,
                                  symbol: action.symbol, icon: icon, problem: problem) { s in
                if let i = s.gestures.firstIndex(where: { $0.builtin == shape.id }) {
                    s.gestures[i].action = action
                    s.gestures[i].name = name
                    s.gestures[i].enabled = true
                } else {
                    s.gestures.append(DrawGesture(name: name, builtin: shape.id, action: action))
                }
            }

        default:
            return nil
        }
    }

    // MARK: Программы

    static func installedApps() -> [String: String] {
        var result: [String: String] = [:]
        let fm = FileManager.default
        let dirs = ["/Applications", "/Applications/Utilities", "/System/Applications",
                    "/System/Applications/Utilities", NSHomeDirectory() + "/Applications"]
        for dir in dirs {
            guard let items = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for item in items where item.hasSuffix(".app") {
                let path = dir + "/" + item
                let name = fm.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")
                if result[name] == nil { result[name] = path }
            }
        }
        return result
    }

    static func resolveApp(_ name: String, apps: [String: String]) -> String? {
        let n = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !n.isEmpty else { return nil }
        if let exact = apps.first(where: { $0.key.lowercased() == n }) { return exact.value }
        return apps.filter { $0.key.lowercased().contains(n) || n.contains($0.key.lowercased()) }
            .min { $0.key.count < $1.key.count }?.value
    }
}
