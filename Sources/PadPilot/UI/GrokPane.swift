import SwiftUI

final class GrokKeyState: ObservableObject {
    static let shared = GrokKeyState()
    enum Status: Equatable { case none, checking, ok(Int), failed(String) }

    @Published var hasKey = GrokKeychain.hasKey
    @Published var status: Status = .none
    @Published var models: [String] = []

    func save(_ key: String) {
        GrokKeychain.save(key)
        hasKey = GrokKeychain.hasKey
        if hasKey { check() } else { status = .none; models = [] }
    }

    func check() {
        guard hasKey else { return }
        status = .checking
        Task { @MainActor in
            do {
                let list = try await GrokClient.shared.listModels()
                models = list
                status = .ok(list.count)
            } catch {
                status = .failed(error.localizedDescription)
            }
        }
    }
}

struct GrokPane: View {
    @EnvironmentObject var store: ConfigStore
    @ObservedObject private var key = GrokKeyState.shared
    @StateObject private var nl = NLConfigurator()
    @State private var keyDraft = ""

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    GrokBadge(size: 54)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Grok в PadPilot").font(.title2.weight(.semibold))
                        Text("Жест — и Grok объясняет, переводит, исправляет текст или смотрит на экран. Работает в любой программе.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }

            keySection
            if key.hasKey { modelSection }
            nlSection
            bindingsSection

            Section("Конфиденциальность") {
                TipView(symbol: "hand.raised", text: "Grok получает только то, что вы выделили или обвели, и только когда вы делаете жест. Запросы отправляются с параметром store: false — xAI не хранит историю ответов.")
                TipView(symbol: "key", text: "Ключ хранится в Связке ключей macOS и отправляется только на api.x.ai.")
            }
        }
        .formStyle(.grouped)
        .onAppear { if key.hasKey && key.models.isEmpty { key.check() } }
    }

    // MARK: Ключ

    private var keySection: some View {
        Section {
            HStack {
                SecureField("Ключ xAI API", text: $keyDraft, prompt: Text(key.hasKey ? "••••••••  (сохранён)" : "xai-…"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(saveKey)
                Button(key.hasKey && keyDraft.isEmpty ? "Проверить" : "Сохранить") {
                    if keyDraft.isEmpty { key.check() } else { saveKey() }
                }
                .disabled(!key.hasKey && keyDraft.isEmpty)
            }
            HStack(spacing: 6) {
                switch key.status {
                case .none:
                    Image(systemName: key.hasKey ? "key.fill" : "key").foregroundStyle(.secondary)
                    Text(key.hasKey ? "Ключ сохранён" : "Ключ не добавлен").foregroundStyle(.secondary)
                case .checking:
                    ProgressView().controlSize(.small)
                    Text("Проверяю…").foregroundStyle(.secondary)
                case .ok(let n):
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text("Ключ работает · доступно моделей: \(n)")
                case .failed(let text):
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(text).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if key.hasKey {
                    Button("Удалить ключ", role: .destructive) { keyDraft = ""; key.save("") }
                        .buttonStyle(.link)
                }
            }
            .font(.callout)
        } header: {
            Text("Ключ API")
        } footer: {
            HStack(spacing: 4) {
                Text("Ключ создаётся на")
                Link("console.x.ai", destination: URL(string: "https://console.x.ai")!)
                Text("· оплата по факту использования, подписка Grok не нужна.")
            }
            .font(.callout).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func saveKey() {
        guard !keyDraft.isEmpty else { return }
        key.save(keyDraft)
        keyDraft = ""
    }

    // MARK: Модели и язык

    private var modelSection: some View {
        Section("Модели и язык") {
            modelPicker("Основная модель", hint: "вопросы, экран, настройка словами", value: $store.settings.grokModel)
            modelPicker("Быстрая модель", hint: "объяснение, перевод, исправление", value: $store.settings.grokFastModel)
            TextField("Язык ответов", text: $store.settings.grokLanguage)
            TextField("Второй язык для перевода", text: $store.settings.grokSecondLanguage)
        }
    }

    @ViewBuilder
    private func modelPicker(_ title: String, hint: String, value: Binding<String>) -> some View {
        let label = VStack(alignment: .leading, spacing: 1) {
            Text(title)
            Text(hint).font(.caption).foregroundStyle(.secondary)
        }
        if key.models.isEmpty {
            TextField(text: value) { label }
        } else {
            Picker(selection: value) {
                if !key.models.contains(value.wrappedValue) {
                    Text("\(value.wrappedValue) (нет в списке)").tag(value.wrappedValue)
                }
                ForEach(key.models.filter { !$0.contains("imagine") && !$0.contains("voice") }, id: \.self) {
                    Text($0).tag($0)
                }
            } label: { label }
        }
    }

    // MARK: Настроить словами

    private var nlSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Запрос", text: $nl.request,
                          prompt: Text("Например: правый край — яркость, удержание левого нижнего угла — открыть Telegram, нарисованная W — перевести текст"),
                          axis: .vertical)
                    .labelsHidden()
                    .lineLimit(2...5)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { nl.propose() }
                HStack {
                    if nl.isWorking {
                        ProgressView().controlSize(.small)
                        Text("Grok думает…").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Предложить изменения") { nl.propose() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(nl.request.trimmingCharacters(in: .whitespaces).isEmpty || nl.isWorking || !key.hasKey)
                }
            }
            .padding(.vertical, 4)

            if let error = nl.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange).font(.callout)
            }

            if !nl.proposals.isEmpty {
                if !nl.summary.isEmpty {
                    Text(nl.summary).font(.callout.weight(.medium))
                }
                ForEach(nl.proposals) { p in
                    HStack(spacing: 10) {
                        Group {
                            if let icon = p.icon {
                                Image(nsImage: icon).resizable().frame(width: 20, height: 20)
                            } else {
                                Image(systemName: p.symbol).foregroundStyle(.secondary).frame(width: 20)
                            }
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(p.target).font(.system(size: 12)).foregroundStyle(.secondary)
                            Text(p.detail)
                        }
                        Spacer()
                        if let problem = p.problem {
                            Label(problem, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(.orange)
                        } else {
                            Image(systemName: "arrow.left.arrow.right").foregroundStyle(.tertiary)
                        }
                    }
                }
                HStack {
                    Spacer()
                    Button("Отменить") { nl.discard() }
                    Button("Применить (\(nl.applicable.count))") { nl.applyAll() }
                        .buttonStyle(.borderedProminent)
                        .disabled(nl.applicable.isEmpty)
                }
            }
        } header: {
            Text("Настроить словами")
        } footer: {
            Text(key.hasKey ? "Опишите, что хотите, — Grok предложит изменения, а вы подтвердите их." : "Добавьте ключ API, чтобы настраивать жесты словами.")
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Где включён Grok

    private var bindingsSection: some View {
        Section("ИИ‑жесты") {
            let items = grokBindings
            if items.isEmpty {
                Text("Пока ни один жест не вызывает Grok. Назначьте действие «Grok: …» углу, краю или рисунку.")
                    .foregroundStyle(.secondary)
            }
            ForEach(items, id: \.trigger) { item in
                HStack(spacing: 10) {
                    Image(systemName: item.action.symbol).foregroundStyle(.secondary).frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.action.title)
                        Text(item.trigger).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if let points = item.points {
                        StrokeCanvas(points: points, color: .accentColor, lineWidth: 2).frame(width: 30, height: 24)
                    }
                    Button("Попробовать") {
                        SettingsWindowController.shared.window?.orderBack(nil)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            ActionRunner.run(item.action, origin: .test)
                        }
                    }
                    .disabled(!key.hasKey)
                }
            }
        }
    }

    private struct Binding_ { let trigger: String; let action: Action; let points: [CGPoint]? }

    private var grokBindings: [Binding_] {
        let s = store.settings
        var out: [Binding_] = []
        for g in s.gestures where g.enabled && g.action.kind.isGrok {
            out.append(.init(trigger: "Рисунок «\(g.name)» с \(s.drawingModifier.short)", action: g.action, points: g.previewPoints))
        }
        for c in Corner.allCases {
            if s.corners[c].tap.kind.isGrok { out.append(.init(trigger: "\(c.title) · касание", action: s.corners[c].tap, points: nil)) }
            if s.corners[c].hold.kind.isGrok { out.append(.init(trigger: "\(c.title) · удержание", action: s.corners[c].hold, points: nil)) }
        }
        return out
    }
}

/// Значок Grok для интерфейса (без чужого логотипа — нейтральный знак).
struct GrokBadge: View {
    var size: CGFloat = 22

    var body: some View {
        Image(systemName: "sparkles")
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.22), .black], startPoint: .top, endPoint: .bottom)))
    }
}
