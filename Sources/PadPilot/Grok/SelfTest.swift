import AppKit
import QuartzCore

/// Проверка связи с xAI из командной строки: PadPilot --grok-selftest
/// Ключ берётся из Связки ключей внутри приложения и наружу не выводится.
enum GrokSelfTest {
    static func run() async {
        let s = ConfigStore.shared.settings
        print("== PadPilot: Grok self-test ==")
        guard GrokKeychain.hasKey else { print("No API key in the Keychain"); return }

        // 1. Модели
        do {
            let models = try await GrokClient.shared.listModels()
            print("[models] \(models.count): \(models.joined(separator: ", "))")
        } catch { print("[models] ERROR: \(error.localizedDescription)") }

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
            print("[sse] events: \(types.joined(separator: " → "))")
            if !other.isEmpty { print("[sse] other: \(other)") }
        } catch { print("[sse] ERROR: \(error.localizedDescription)") }

        // 3. Скорость моделей через обычный путь приложения
        for model in [s.grokFastModel, s.grokModel] {
            await timed(model: model, label: "text",
                        messages: [GrokMessage(role: .user, text: "Explain in one sentence what a trackpad is.")])
        }

        // 4. Картинка в base64 (как у жеста «обведи и спроси»)
        if let b64 = testImageBase64() {
            await timed(model: s.grokModel, label: "image",
                        messages: [GrokMessage(role: .user, text: "Which number and which word are in the picture? Answer briefly.",
                                               imageBase64: b64)])
        }

        // 5. Настройка словами (JSON‑схема)
        do {
            let apps = NLConfigurator.installedApps()
            let t0 = CACurrentMediaTime()
            let json = try await GrokClient.shared.respond(
                model: s.grokModel,
                instructions: NLConfigurator.instructions(settings: s, appNames: apps.keys.sorted()),
                messages: [GrokMessage(role: .user, text: "hold the bottom-left corner to open Safari, bottom edge zooms")],
                jsonSchema: (name: "padpilot_changes", schema: NLConfigurator.schema))
            let parsed = try NLConfigurator.parse(json, apps: apps)
            print(String(format: "[nl] %.1f s · %@", CACurrentMediaTime() - t0, parsed.summary))
            for p in parsed.proposals { print("   • \(p.target): \(p.detail)\(p.problem.map { " ⚠︎ \($0)" } ?? "")") }
        } catch { print("[nl] ERROR: \(error.localizedDescription)") }
        print("== done ==")
    }

    private static func timed(model: String, label: String, messages: [GrokMessage]) async {
        let t0 = CACurrentMediaTime()
        var first: Double?
        let result: Result<String, Error> = await withCheckedContinuation { cont in
            GrokClient.shared.stream(model: model, instructions: "Answer in English.", messages: messages,
                                     onDelta: { _ in if first == nil { first = CACurrentMediaTime() - t0 } },
                                     completion: { cont.resume(returning: $0) })
        }
        let total = CACurrentMediaTime() - t0
        switch result {
        case .success(let text):
            print(String(format: "[%@] %@ · first token %.1f s · total %.1f s · %@", label, model,
                         first ?? -1, total, String(text.prefix(160)).replacingOccurrences(of: "\n", with: " ")))
        case .failure(let error):
            print("[\(label)] \(model) ERROR: \(error.localizedDescription)")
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
