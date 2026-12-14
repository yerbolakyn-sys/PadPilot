import AppKit
import QuartzCore

/// Проверка связи с xAI из командной строки: PadPilot --grok-selftest
/// Ключ берётся из Связки ключей внутри приложения и наружу не выводится.
enum GrokSelfTest {
    static func run() async {
        let s = ConfigStore.shared.settings
        print("== PadPilot: проверка Grok ==")
        guard GrokKeychain.hasKey else { print("Нет ключа в Связке ключей"); return }

        // 1. Модели
        do {
            let models = try await GrokClient.shared.listModels()
            print("[models] \(models.count): \(models.joined(separator: ", "))")
        } catch { print("[models] ОШИБКА: \(error.localizedDescription)") }

        // 2. Сырой поток: какие события присылает сервер
        do {
            let body: [String: Any] = ["model": s.grokFastModel, "instructions": "Answer briefly.",
                                       "input": [["role": "user", "content": "Say hi in 3 words"]],
                                       "stream": true, "store": false]
            let req = try GrokClient.shared.makeRequest(path: "responses", body: body)
            let (bytes, response) = try await URLSession.shared.bytes(for: req)
            print("[sse] HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1), content-type: \((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? "?")")
            var types: [String] = []
            var other: [String] = []
            for try await line in bytes.lines {
                if line.hasPrefix("data:") {
                    let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                    if let d = payload.data(using: .utf8),
                       let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                        let t = j["type"] as? String ?? (j["object"] as? String ?? "?")
                        if types.last != t { types.append(t) }
                    } else { other.append(String(payload.prefix(80))) }
                } else if !line.isEmpty, !line.hasPrefix("event:"), other.count < 3 {
                    other.append(String(line.prefix(120)))
                }
            }
            print("[sse] события: \(types.joined(separator: " → "))")
            if !other.isEmpty { print("[sse] прочее: \(other)") }
        } catch { print("[sse] ОШИБКА: \(error.localizedDescription)") }

        // 3. Скорость моделей через обычный путь приложения
        for model in [s.grokFastModel, s.grokModel] {
            await timed(model: model, label: "text",
                        messages: [GrokMessage(role: .user, text: "Объясни в одном предложении, что такое трекпад.")])
        }

        // 4. Картинка в base64 (как у жеста «обведи и спроси»)
        if let b64 = testImageBase64() {
            await timed(model: s.grokModel, label: "image",
                        messages: [GrokMessage(role: .user, text: "Какое число и какое слово на картинке? Ответь коротко.",
                                               imageBase64: b64)])
        }

        // 5. Настройка словами (JSON‑схема)
        do {
            let apps = NLConfigurator.installedApps()
            let t0 = CACurrentMediaTime()
            let json = try await GrokClient.shared.respond(
                model: s.grokModel,
                instructions: NLConfigurator.instructions(settings: s, appNames: apps.keys.sorted()),
                messages: [GrokMessage(role: .user, text: "удержание левого нижнего угла — открыть Safari, нижний край — масштаб")],
                jsonSchema: (name: "padpilot_changes", schema: NLConfigurator.schema))
            let parsed = try NLConfigurator.parse(json, apps: apps)
            print(String(format: "[nl] %.1f с · %@", CACurrentMediaTime() - t0, parsed.summary))
            for p in parsed.proposals { print("   • \(p.target): \(p.detail)\(p.problem.map { " ⚠︎ \($0)" } ?? "")") }
        } catch { print("[nl] ОШИБКА: \(error.localizedDescription)") }
        print("== готово ==")
    }

    private static func timed(model: String, label: String, messages: [GrokMessage]) async {
        let t0 = CACurrentMediaTime()
        var first: Double?
        let result: Result<String, Error> = await withCheckedContinuation { cont in
            GrokClient.shared.stream(model: model, instructions: "Отвечай по‑русски.", messages: messages,
                                     onDelta: { _ in if first == nil { first = CACurrentMediaTime() - t0 } },
                                     completion: { cont.resume(returning: $0) })
        }
        let total = CACurrentMediaTime() - t0
        switch result {
        case .success(let text):
            print(String(format: "[%@] %@ · первый токен %.1f с · всего %.1f с · %@", label, model,
                         first ?? -1, total, String(text.prefix(160)).replacingOccurrences(of: "\n", with: " ")))
        case .failure(let error):
            print("[\(label)] \(model) ОШИБКА: \(error.localizedDescription)")
        }
    }

    private static func testImageBase64() -> String? {
        let image = NSImage(size: NSSize(width: 480, height: 200), flipped: false) { rect in
            NSColor.white.setFill(); rect.fill()
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.boldSystemFont(ofSize: 64), .foregroundColor: NSColor.black]
            ("7341 Kiwi" as NSString).draw(at: NSPoint(x: 40, y: 60), withAttributes: attrs)
            return true
        }
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { return nil }
        return jpeg.base64EncodedString()
    }
}
