import AppKit
import ApplicationServices
import ScreenCaptureKit

// MARK: - Выделенный текст и буфер обмена

enum TextContext {
    enum Source { case selection, clipboard }

    struct Captured {
        let text: String
        let source: Source
    }

    /// Выделенный текст в активной программе: сначала через «Универсальный доступ»,
    /// затем через ⌘C (с возвратом прежнего содержимого буфера). Если ничего не выделено — буфер обмена.
    static func capture(allowClipboard: Bool = true, completion: @escaping (Captured?) -> Void) {
        if let text = accessibilitySelection(), !text.isEmpty {
            completion(Captured(text: text, source: .selection))
            return
        }
        whenModifiersReleased {
            copySelection { copied in
                if let copied, !copied.isEmpty {
                    completion(Captured(text: copied, source: .selection))
                } else if allowClipboard, let clip = NSPasteboard.general.string(forType: .string), !clip.isEmpty {
                    completion(Captured(text: clip, source: .clipboard))
                } else {
                    completion(nil)
                }
            }
        }
    }

    static func accessibilitySelection() -> String? {
        let system = AXUIElementCreateSystemWide()
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let element = focused else { return nil }
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element as! AXUIElement, kAXSelectedTextAttribute as CFString,
                                            &selected) == .success else { return nil }
        return selected as? String
    }

    /// ⌘C и ожидание нового содержимого буфера (до 0,45 с), затем возврат старого.
    static func copySelection(completion: @escaping (String?) -> Void) {
        let pb = NSPasteboard.general
        let saved = PasteboardSnapshot(pb)
        let before = pb.changeCount
        Keys.press(8, .maskCommand)

        var attempts = 0
        func poll() {
            attempts += 1
            if pb.changeCount != before {
                let text = pb.string(forType: .string)
                saved.restore(to: pb)
                completion(text)
            } else if attempts < 15 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: poll)
            } else {
                completion(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03, execute: poll)
    }

    /// Вставить текст на место выделения (через буфер обмена и ⌘V), потом вернуть старый буфер.
    static func paste(_ text: String) {
        whenModifiersReleased {
            let pb = NSPasteboard.general
            let saved = PasteboardSnapshot(pb)
            pb.clearContents()
            pb.setString(text, forType: .string)
            Keys.press(9, .maskCommand)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { saved.restore(to: pb) }
        }
    }

    /// Ждём, пока пользователь отпустит ⌥ / ⌃ после рисования, чтобы ⌘C не превратился в ⌥⌘C.
    static func whenModifiersReleased(_ work: @escaping () -> Void, attempt: Int = 0) {
        let held = NSEvent.modifierFlags.intersection([.option, .control, .command, .shift, .function])
        if held.isEmpty || attempt > 40 {
            work()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025) {
                whenModifiersReleased(work, attempt: attempt + 1)
            }
        }
    }
}

/// Копия содержимого буфера обмена, чтобы вернуть его после ⌘C / ⌘V.
struct PasteboardSnapshot {
    private let items: [[NSPasteboard.PasteboardType: Data]]

    init(_ pb: NSPasteboard) {
        items = (pb.pasteboardItems ?? []).map { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types { if let data = item.data(forType: type) { dict[type] = data } }
            return dict
        }
    }

    func restore(to pb: NSPasteboard) {
        pb.clearContents()
        let restored = items.map { dict -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in dict { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pb.writeObjects(restored) }
    }
}

// MARK: - Снимок области экрана

enum ScreenGrab {
    enum GrabError: LocalizedError {
        case permission
        case failed(String)
        var errorDescription: String? {
            switch self {
            case .permission:
                L("Нужно разрешение «Запись экрана»: Системные настройки → Конфиденциальность и безопасность → Запись экрана и системного звука → PadPilot.", "Screen Recording permission is needed: System Settings → Privacy & Security → Screen & System Audio Recording → PadPilot.")
            case .failed(let text): L("Не удалось сделать снимок экрана: \(text)", "Couldn’t capture the screen: \(text)")
            }
        }
    }

    /// Прямоугольник вокруг курсора по нарисованной на тачпаде фигуре (координаты тачпада, высота = 1).
    static func region(for stroke: [CGPoint]?, around cursor: CGPoint, on screen: NSScreen) -> CGRect {
        let frame = screen.frame
        var w = frame.width * 0.45, h = frame.height * 0.45
        if let stroke, let minX = stroke.map(\.x).min(), let maxX = stroke.map(\.x).max(),
           let minY = stroke.map(\.y).min(), let maxY = stroke.map(\.y).max() {
            let scale = frame.height * 1.1 // вся высота тачпада ≈ высота экрана
            w = max(260, (maxX - minX) * scale)
            h = max(180, (maxY - minY) * scale)
        }
        w = min(w, frame.width); h = min(h, frame.height)
        var rect = CGRect(x: cursor.x - w / 2, y: cursor.y - h / 2, width: w, height: h)
        rect.origin.x = min(max(rect.minX, frame.minX), frame.maxX - w)
        rect.origin.y = min(max(rect.minY, frame.minY), frame.maxY - h)
        return rect // глобальные координаты AppKit (начало — снизу слева)
    }

    static func screen(containing point: CGPoint) -> NSScreen {
        NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Снимок области (глобальные координаты AppKit) в JPEG base64.
    static func capture(_ rect: CGRect, on screen: NSScreen) async throws -> (base64: String, image: NSImage) {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw GrabError.permission
        }
        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        guard let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw GrabError.failed(L("дисплей не найден", "display not found"))
        }
        let ownApps = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])

        // Координаты внутри дисплея, начало — сверху слева.
        let local = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                           width: rect.width, height: rect.height)
        let config = SCStreamConfiguration()
        config.sourceRect = local
        let scale = min(screen.backingScaleFactor, 1600 / max(rect.width, rect.height))
        config.width = Int(rect.width * scale)
        config.height = Int(rect.height * scale)
        config.showsCursor = false

        let cgImage: CGImage
        do {
            cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        } catch {
            throw GrabError.failed(error.localizedDescription)
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) else {
            throw GrabError.failed("JPEG")
        }
        let image = NSImage(cgImage: cgImage, size: NSSize(width: rect.width, height: rect.height))
        return (jpeg.base64EncodedString(), image)
    }

    static func openPermissionSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Grok‑действия

enum GrokActions {
    private static var settings: AppSettings { ConfigStore.shared.settings }

    static func run(_ action: Action, stroke: [CGPoint]?) {
        guard GrokKeychain.hasKey else {
            GrokPanel.shared.showError(title: "Grok", message: GrokError.noKey.localizedDescription, needsKey: true)
            return
        }
        switch action.kind {
        case .grokExplain:
            withText { ctx in
                ask(title: L("Объяснение", "Explanation"), symbol: action.symbol, context: ctx, model: settings.grokFastModel,
                    instructions: base + "Explain the text simply and to the point: what it means, key terms, context. If it is code or an error, explain what is going on and how to fix it.")
            }
        case .grokTranslate:
            withText { ctx in
                ask(title: L("Перевод", "Translation"), symbol: action.symbol, context: ctx, model: settings.grokFastModel,
                    instructions: "You are a translator. If the text is in \(settings.grokLanguage), translate it into \(settings.grokSecondLanguage). Otherwise translate it into \(settings.grokLanguage). Output only the translation, keep the formatting, no explanations.",
                    canReplace: true)
            }
        case .grokSummarize:
            withText { ctx in
                ask(title: L("Кратко", "Summary"), symbol: action.symbol, context: ctx, model: settings.grokFastModel,
                    instructions: base + "Summarize the text as 3–6 bullet points with the most important parts.")
            }
        case .grokFix:
            replaceInPlace(title: L("Исправляю текст…", "Fixing text…"),
                           instructions: "Fix spelling, grammar and punctuation in the text. Keep its language, meaning, tone and formatting. Output only the corrected text, without quotes or explanations.")
        case .grokPrompt:
            let prompt = action.value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty else { return }
            if action.replace {
                replaceInPlace(title: L("Grok работает…", "Grok is working…"),
                               instructions: "Apply the user's instruction to the text and output only the result, without explanations. Instruction: \(prompt)")
            } else {
                withText(allowEmpty: true) { ctx in
                    ask(title: prompt, symbol: action.symbol, context: ctx, model: settings.grokFastModel,
                        instructions: base + "User instruction: \(prompt)", canReplace: true)
                }
            }
        case .grokAsk:
            TextContext.capture(allowClipboard: false) { ctx in
                GrokPanel.shared.openQuestion(context: ctx?.text, model: settings.grokModel, instructions: base)
            }
        case .grokScreen:
            askAboutScreen(stroke: stroke)
        default:
            break
        }
    }

    private static var base: String {
        "You are Grok inside PadPilot, a macOS assistant. Answer in \(settings.grokLanguage) unless the user asks otherwise. Be brief and specific, use Markdown (lists, **bold**, `code`). "
    }

    private static func withText(allowEmpty: Bool = false, _ body: @escaping (TextContext.Captured?) -> Void) {
        TextContext.capture { ctx in
            if ctx == nil && !allowEmpty {
                HUD.shared.show(symbol: "text.cursor", title: L("Выделите текст", "Select some text first"))
                return
            }
            body(ctx)
        }
    }

    private static func ask(title: String, symbol: String, context: TextContext.Captured?, model: String,
                            instructions: String, canReplace: Bool = false) {
        let text = context?.text ?? ""
        GrokPanel.shared.start(
            title: title, symbol: symbol,
            contextLabel: context.map { $0.source == .selection ? L("Выделенный текст", "Selected text") : L("Из буфера обмена", "From clipboard") },
            contextText: text,
            model: model, instructions: instructions,
            firstMessage: GrokMessage(role: .user, text: text.isEmpty ? L("(пусто)", "(empty)") : text),
            canReplace: canReplace && context?.source == .selection)
    }

    /// Взять выделенный текст, отправить в Grok и вставить результат на его место.
    private static func replaceInPlace(title: String, instructions: String) {
        TextContext.capture(allowClipboard: false) { ctx in
            guard let ctx, ctx.source == .selection else {
                HUD.shared.show(symbol: "text.cursor", title: L("Выделите текст", "Select some text first"))
                return
            }
            HUD.shared.show(symbol: "sparkles", title: title, sticky: true)
            GrokClient.shared.stream(model: settings.grokFastModel, instructions: instructions,
                                     messages: [GrokMessage(role: .user, text: ctx.text)],
                                     onDelta: { _ in }) { result in
                switch result {
                case .success(let output):
                    let cleaned = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !cleaned.isEmpty else { HUD.shared.show(symbol: "exclamationmark.triangle", title: L("Пустой ответ", "Empty answer")); return }
                    TextContext.paste(cleaned)
                    HUD.shared.show(symbol: "checkmark.circle.fill", title: cleaned == ctx.text ? L("Ошибок нет", "No mistakes found") : L("Готово", "Done"))
                case .failure(let error):
                    HUD.shared.hide()
                    GrokPanel.shared.showError(title: "Grok", message: error.localizedDescription,
                                               needsKey: (error as? GrokError).map { if case .noKey = $0 { true } else { false } } ?? false)
                }
            }
        }
    }

    private static func askAboutScreen(stroke: [CGPoint]?) {
        let cursor = NSEvent.mouseLocation
        let screen = ScreenGrab.screen(containing: cursor)
        let rect = ScreenGrab.region(for: stroke, around: cursor, on: screen)
        Task { @MainActor in
            do {
                let shot = try await ScreenGrab.capture(rect, on: screen)
                ScreenHighlight.shared.flash(rect)
                GrokPanel.shared.start(
                    title: L("Что на экране", "On screen"), symbol: "viewfinder",
                    contextLabel: L("Обведённая область", "Circled area"), contextText: "", contextImage: shot.image,
                    model: settings.grokModel,
                    instructions: base + "The user circled part of the screen and wants to understand it. Describe and explain the main point. If it is an error, explain the cause and the fix. If the text is in another language, translate it. If it is a chart or table, give the takeaways.",
                    firstMessage: GrokMessage(role: .user, text: "What is this, and what should I do with it?", imageBase64: shot.base64),
                    canReplace: false)
            } catch {
                let permission = (error as? ScreenGrab.GrabError).map { if case .permission = $0 { true } else { false } } ?? false
                GrokPanel.shared.showError(title: L("Обвести и спросить", "Circle and ask"), message: error.localizedDescription,
                                           needsKey: false, screenPermission: permission)
            }
        }
    }
}

// MARK: - Подсветка обведённой области

final class ScreenHighlight {
    static let shared = ScreenHighlight()
    private var panel: OverlayPanel?

    func flash(_ rect: CGRect) {
        let p = panel ?? OverlayPanel(size: rect.size)
        panel = p
        p.setFrame(rect, display: true)
        let view = NSView(frame: NSRect(origin: .zero, size: rect.size))
        view.wantsLayer = true
        view.layer?.cornerRadius = 16
        view.layer?.borderWidth = 3
        view.layer?.borderColor = NSColor.controlAccentColor.cgColor
        view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor
        p.contentView = view
        p.alphaValue = 1
        p.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.35
                p.animator().alphaValue = 0
            }
        }
    }
}
