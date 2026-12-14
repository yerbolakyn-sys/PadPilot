import AppKit
import SwiftUI

/// Модель диалога в панели Grok.
final class GrokConversation: ObservableObject {
    struct Turn: Identifiable {
        let id = UUID()
        var question: String?
        var answer: String
    }

    @Published var title = "Grok"
    @Published var symbol = "sparkles"
    @Published var contextLabel: String?
    @Published var contextText = ""
    @Published var contextImage: NSImage?
    @Published var turns: [Turn] = []
    @Published var isStreaming = false
    @Published var error: String?
    @Published var needsKey = false
    @Published var screenPermission = false
    @Published var canReplace = false
    @Published var draft = ""
    @Published var isQuestionMode = false
    @Published var model = ""

    var instructions = ""
    var history: [GrokMessage] = []
    var task: Task<Void, Never>?

    var lastAnswer: String { turns.last?.answer ?? "" }
}

final class GrokPanelWindow: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 460, height: 420),
                   styleMask: [.borderless, .nonactivatingPanel, .resizable],
                   backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = true
        becomesKeyOnlyIfNeeded = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { GrokPanel.shared.close() }
}

final class GrokPanel {
    static let shared = GrokPanel()

    let conversation = GrokConversation()
    private lazy var window: GrokPanelWindow = {
        let w = GrokPanelWindow()
        let host = NSHostingView(rootView: GrokPanelView(model: conversation))
        w.contentView = host
        return w
    }()
    private var escMonitor: Any?

    // MARK: Показ

    func start(title: String, symbol: String, contextLabel: String?, contextText: String,
               contextImage: NSImage? = nil, model: String, instructions: String,
               firstMessage: GrokMessage, canReplace: Bool) {
        reset()
        let c = conversation
        c.title = title
        c.symbol = symbol
        c.contextLabel = contextLabel
        c.contextText = contextText
        c.contextImage = contextImage
        c.model = model
        c.instructions = instructions
        c.canReplace = canReplace
        present()
        send(firstMessage, question: nil)
    }

    func openQuestion(context: String?, model: String, instructions: String) {
        reset()
        let c = conversation
        c.title = L("Спросить Grok", "Ask Grok")
        c.symbol = "bubble.left.and.bubble.right"
        c.model = model
        c.isQuestionMode = true
        c.contextText = context ?? ""
        c.contextLabel = context == nil ? nil : L("Выделенный текст", "Selected text")
        c.instructions = instructions + (context.map { "\n\nContext — the text the user selected:\n\"\"\"\n\($0)\n\"\"\"" } ?? "")
        present(focus: true)
    }

    func showError(title: String, message: String, needsKey: Bool, screenPermission: Bool = false) {
        reset()
        conversation.title = title
        conversation.error = message
        conversation.needsKey = needsKey
        conversation.screenPermission = screenPermission
        present()
    }

    func ask(_ question: String) {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !conversation.isStreaming else { return }
        conversation.draft = ""
        conversation.isQuestionMode = false
        send(GrokMessage(role: .user, text: q), question: q)
    }

    func close() {
        conversation.task?.cancel()
        window.orderOut(nil)
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = nil
    }

    /// Вставить ответ на место выделенного текста в исходной программе.
    func replaceSelection() {
        let text = conversation.lastAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { TextContext.paste(text) }
    }

    func copyAnswer() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(conversation.lastAnswer, forType: .string)
        HUD.shared.show(symbol: "doc.on.doc", title: L("Скопировано", "Copied"))
    }

    // MARK: Внутреннее

    private func reset() {
        conversation.task?.cancel()
        let c = conversation
        c.turns = []
        c.history = []
        c.error = nil
        c.needsKey = false
        c.screenPermission = false
        c.isStreaming = false
        c.isQuestionMode = false
        c.canReplace = false
        c.contextImage = nil
        c.contextLabel = nil
        c.contextText = ""
        c.draft = ""
        c.symbol = "sparkles"
    }

    private func send(_ message: GrokMessage, question: String?) {
        let c = conversation
        c.error = nil
        c.history.append(message)
        c.turns.append(.init(question: question, answer: ""))
        c.isStreaming = true
        let index = c.turns.count - 1
        c.task = GrokClient.shared.stream(
            model: c.model, instructions: c.instructions, messages: c.history,
            onDelta: { [weak c] delta in
                guard let c, index < c.turns.count else { return }
                c.turns[index].answer += delta
            },
            completion: { [weak c] result in
                guard let c else { return }
                c.isStreaming = false
                switch result {
                case .success(let text):
                    c.history.append(GrokMessage(role: .assistant, text: text))
                    if index < c.turns.count, c.turns[index].answer.isEmpty { c.turns[index].answer = text }
                case .failure(let error):
                    if index < c.turns.count, c.turns[index].answer.isEmpty { c.turns.remove(at: index) }
                    c.error = error.localizedDescription
                    if case GrokError.noKey = error { c.needsKey = true }
                }
            })
    }

    private func present(focus: Bool = false) {
        let mouse = NSEvent.mouseLocation
        let screen = ScreenGrab.screen(containing: mouse).visibleFrame
        let size = window.frame.size
        var origin = NSPoint(x: mouse.x + 18, y: mouse.y - size.height - 12)
        if origin.x + size.width > screen.maxX { origin.x = mouse.x - size.width - 18 }
        origin.x = min(max(origin.x, screen.minX + 8), screen.maxX - size.width - 8)
        origin.y = min(max(origin.y, screen.minY + 8), screen.maxY - size.height - 8)
        window.setFrameOrigin(origin)
        window.orderFrontRegardless()
        if focus { window.makeKey() }

        if escMonitor == nil {
            escMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
                if e.keyCode == 53 { DispatchQueue.main.async { self?.close() } }
            }
        }
    }
}

// MARK: - Вид панели

struct GrokPanelView: View {
    @ObservedObject var model: GrokConversation
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.5)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        contextChip
                        ForEach(model.turns) { turn in
                            if let q = turn.question {
                                Text(q)
                                    .font(.system(size: 13, weight: .medium))
                                    .padding(.horizontal, 10).padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.accentColor.opacity(0.15)))
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                            if turn.answer.isEmpty && model.isStreaming {
                                ThinkingDots()
                            } else {
                                Text(markdown(turn.answer))
                                    .font(.system(size: 13.5))
                                    .lineSpacing(3)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        if let error = model.error { errorView(error) }
                        if model.isQuestionMode && model.turns.isEmpty {
                            Text(L("Задайте вопрос — Grok ответит здесь.", "Ask a question — Grok answers here."))
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(16)
                }
                .onChange(of: model.lastAnswer) { _, _ in proxy.scrollTo("bottom", anchor: .bottom) }
            }
            Divider().opacity(0.5)
            footer
        }
        .frame(minWidth: 380, minHeight: 240)
        .background(BlurBackground(material: .popover, cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
        .onAppear { if model.isQuestionMode { inputFocused = true } }
        .onChange(of: model.isQuestionMode) { _, q in if q { inputFocused = true } }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: model.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(LinearGradient(colors: [.black, Color(white: 0.3)], startPoint: .top, endPoint: .bottom)))
            VStack(alignment: .leading, spacing: 1) {
                Text(model.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Text(model.model.isEmpty ? "Grok" : "Grok · \(model.model)")
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if model.isStreaming { ProgressView().controlSize(.small) }
            Button { GrokPanel.shared.close() } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help(L("Закрыть (Esc)", "Close (Esc)"))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    @ViewBuilder
    private var contextChip: some View {
        if let image = model.contextImage {
            Image(nsImage: image)
                .resizable().aspectRatio(contentMode: .fit)
                .frame(maxHeight: 120)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        } else if let label = model.contextLabel, !model.contextText.isEmpty {
            DisclosureGroup {
                Text(model.contextText)
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            } label: {
                Label(L("\(label) · \(model.contextText.count) симв.", "\(label) · \(model.contextText.count) chars"), systemImage: "text.quote")
                    .font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
        }
    }

    private func errorView(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if model.needsKey {
                    Button(L("Открыть настройки Grok", "Open Grok settings")) {
                        GrokPanel.shared.close()
                        SettingsWindowController.shared.show(pane: .grok)
                    }
                }
                if model.screenPermission {
                    Button(L("Открыть «Запись экрана»", "Open Screen Recording settings")) { ScreenGrab.openPermissionSettings() }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            TextField(model.turns.isEmpty ? L("Спросите Grok…", "Ask Grok…") : L("Спросить ещё…", "Ask a follow-up…"), text: $model.draft)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($inputFocused)
                .onSubmit { GrokPanel.shared.ask(model.draft) }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.06)))
                .onTapGesture { NSApp.windows.first { $0 is GrokPanelWindow }?.makeKey(); inputFocused = true }
            if !model.lastAnswer.isEmpty && !model.isStreaming {
                Button { GrokPanel.shared.copyAnswer() } label: { Image(systemName: "doc.on.doc") }
                    .help(L("Копировать ответ", "Copy answer"))
                if model.canReplace {
                    Button(L("Заменить", "Replace")) { GrokPanel.shared.replaceSelection() }
                        .help(L("Вставить ответ вместо выделенного текста", "Paste the answer over the selected text"))
                }
            }
        }
        .controlSize(.regular)
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    private func markdown(_ text: String) -> AttributedString {
        // Простая подготовка блочного Markdown: списки → «•», заголовки → жирный текст.
        let prepared = text.components(separatedBy: "\n").map { line -> String in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let indent = String(line.prefix(while: { $0 == " " }))
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") { return indent + "• " + trimmed.dropFirst(2) }
            if trimmed.hasPrefix("#") {
                let title = trimmed.drop(while: { $0 == "#" }).trimmingCharacters(in: .whitespaces)
                return title.isEmpty ? "" : "**\(title)**"
            }
            return line
        }.joined(separator: "\n")
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: prepared, options: options)) ?? AttributedString(text)
    }
}

struct ThinkingDots: View {
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate * 5
            HStack(spacing: 5) {
                ForEach(0..<3) { i in
                    Circle().fill(Color.secondary)
                        .frame(width: 7, height: 7)
                        .opacity(0.3 + 0.7 * max(0, sin(t - Double(i) * 0.9)))
                }
                Text(L("Grok думает…", "Grok is thinking…")).font(.callout).foregroundStyle(.secondary).padding(.leading, 4)
            }
        }
    }
}
