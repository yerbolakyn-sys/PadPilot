import Foundation
import Security

// MARK: - Ключ API в Связке ключей

enum GrokKeychain {
    private static let service = "PadPilot"
    private static let account = "xai-api-key"

    static var apiKey: String? {
        var query: [String: Any] = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty
        else { return nil }
        return key
    }

    static var hasKey: Bool { apiKey != nil }

    static func save(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        SecItemDelete(baseQuery as CFDictionary)
        guard !trimmed.isEmpty else { return }
        var add = baseQuery
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}

// MARK: - Сообщения

struct GrokMessage {
    enum Role: String { case user, assistant }
    var role: Role
    var text: String
    /// JPEG в base64 — для вопросов по снимку экрана.
    var imageBase64: String?
}

enum GrokError: LocalizedError {
    case noKey
    case http(Int, String)
    case badResponse
    case network(String)

    var errorDescription: String? {
        switch self {
        case .noKey:
            return L("Добавьте ключ xAI API в настройках PadPilot → Grok.", "Add an xAI API key in PadPilot Settings → Grok.")
        case .http(let code, let body):
            let lower = body.lowercased()
            if code == 401 || lower.contains("incorrect api key") || lower.contains("invalid api key") {
                return L("Неверный ключ API. Проверьте его в настройках → Grok.", "Invalid API key. Check it in Settings → Grok.")
            }
            if code == 402 || lower.contains("credit") || lower.contains("billing") || lower.contains("spending limit") {
                return L("На счёте xAI закончились кредиты. Пополните баланс на console.x.ai.", "Your xAI account is out of credits. Top up at console.x.ai.")
            }
            if code == 404 || lower.contains("model not found") || lower.contains("does not exist") {
                return L("Модель не найдена. Выберите другую в настройках → Grok.", "Model not found. Pick another one in Settings → Grok.")
            }
            if code == 429 { return L("Слишком много запросов. Подождите немного.", "Too many requests. Wait a moment.") }
            let short = body.count > 220 ? String(body.prefix(220)) + "…" : body
            return L("Ошибка xAI API (\(code)): \(short)", "xAI API error (\(code)): \(short)")
        case .badResponse:
            return L("Не удалось разобрать ответ Grok.", "Couldn’t read Grok’s response.")
        case .network(let text):
            return L("Нет связи с xAI: \(text)", "Can’t reach xAI: \(text)")
        }
    }
}

// MARK: - Клиент xAI API (Responses API, потоковый вывод)

final class GrokClient {
    static let shared = GrokClient()
    static let baseURL = URL(string: "https://api.x.ai/v1")!

    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 120
        c.timeoutIntervalForResource = 600
        return URLSession(configuration: c)
    }()

    /// Потоковый ответ. onDelta вызывается на главном потоке с каждым новым куском текста.
    @discardableResult
    func stream(model: String, instructions: String, messages: [GrokMessage],
                onDelta: @escaping (String) -> Void,
                completion: @escaping (Result<String, Error>) -> Void) -> Task<Void, Never> {
        Task {
            do {
                let text = try await streamResponses(model: model, instructions: instructions,
                                                     messages: messages, onDelta: onDelta)
                await MainActor.run { completion(.success(text)) }
            } catch is CancellationError {
                return
            } catch {
                await MainActor.run { completion(.failure(error)) }
            }
        }
    }

    /// Ответ одним куском (с JSON‑схемой — для настройки словами).
    func respond(model: String, instructions: String, messages: [GrokMessage],
                 jsonSchema: (name: String, schema: [String: Any])? = nil) async throws -> String {
        var body = requestBody(model: model, instructions: instructions, messages: messages, stream: false)
        if let jsonSchema {
            body["text"] = ["format": ["type": "json_schema", "name": jsonSchema.name,
                                       "schema": jsonSchema.schema, "strict": true]]
        }
        let (data, response) = try await send(path: "responses", body: body)
        try check(response, data)
        guard let text = Self.outputText(from: data) else { throw GrokError.badResponse }
        return text
    }

    /// Список доступных моделей (проверка ключа).
    func listModels() async throws -> [String] {
        guard let key = GrokKeychain.apiKey else { throw GrokError.noKey }
        var req = URLRequest(url: Self.baseURL.appendingPathComponent("models"))
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await data(for: req)
        try check(response, data)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let items = json?["data"] as? [[String: Any]] ?? []
        return items.compactMap { $0["id"] as? String }.sorted()
    }

    // MARK: Внутреннее

    private func streamResponses(model: String, instructions: String, messages: [GrokMessage],
                                 onDelta: @escaping (String) -> Void) async throws -> String {
        let body = requestBody(model: model, instructions: instructions, messages: messages, stream: true)
        let request = try makeRequest(path: "responses", body: body)
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch {
            throw GrokError.network(error.localizedDescription)
        }
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            var data = Data()
            for try await b in bytes { data.append(b) }
            try check(response, data)
        }

        var full = ""
        var rawLines: [String] = []
        for try await line in bytes.lines {
            try Task.checkCancellation()
            guard line.hasPrefix("data:") else {
                if !line.isEmpty { rawLines.append(line) }
                continue
            }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let type = json["type"] as? String ?? ""

            var delta: String?
            if type == "response.output_text.delta" {
                delta = json["delta"] as? String
            } else if let choices = json["choices"] as? [[String: Any]], // формат Chat Completions
                      let d = choices.first?["delta"] as? [String: Any] {
                delta = d["content"] as? String
            } else if type == "error" || type == "response.failed" {
                let message = ((json["error"] as? [String: Any])?["message"] as? String)
                    ?? ((json["response"] as? [String: Any])?["error"] as? [String: Any])?["message"] as? String
                    ?? payload
                throw GrokError.http(500, message)
            } else if type == "response.completed", full.isEmpty,
                      let resp = json["response"] as? [String: Any],
                      let respData = try? JSONSerialization.data(withJSONObject: resp),
                      let text = Self.outputText(from: respData) {
                delta = text
            }
            if let delta, !delta.isEmpty {
                full += delta
                await MainActor.run { onDelta(delta) }
            }
        }
        // Сервер ответил без SSE — пробуем разобрать как обычный JSON.
        if full.isEmpty, !rawLines.isEmpty, let data = rawLines.joined().data(using: .utf8),
           let text = Self.outputText(from: data) {
            full = text
            await MainActor.run { onDelta(text) }
        }
        return full
    }

    private func requestBody(model: String, instructions: String, messages: [GrokMessage], stream: Bool) -> [String: Any] {
        let input: [[String: Any]] = messages.map { m in
            if let image = m.imageBase64 {
                return ["role": m.role.rawValue, "content": [
                    ["type": "input_text", "text": m.text],
                    ["type": "input_image", "image_url": "data:image/jpeg;base64,\(image)", "detail": "high"],
                ]]
            }
            return ["role": m.role.rawValue, "content": m.text]
        }
        return ["model": model, "instructions": instructions, "input": input, "stream": stream, "store": false]
    }

    func makeRequest(path: String, body: [String: Any]) throws -> URLRequest {
        guard let key = GrokKeychain.apiKey else { throw GrokError.noKey }
        var req = URLRequest(url: Self.baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    private func send(path: String, body: [String: Any]) async throws -> (Data, URLResponse) {
        try await data(for: makeRequest(path: path, body: body))
    }

    private func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            throw GrokError.network(error.localizedDescription)
        }
    }

    private func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { throw GrokError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            var message = String(decoding: data, as: UTF8.self)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let e = json["error"] as? [String: Any], let m = e["message"] as? String { message = m }
                else if let e = json["error"] as? String { message = e }
                else if let m = json["message"] as? String { message = m }
            }
            throw GrokError.http(http.statusCode, message)
        }
    }

    /// Текст из ответа Responses API (или Chat Completions).
    static func outputText(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let text = json["output_text"] as? String, !text.isEmpty { return text }
        if let output = json["output"] as? [[String: Any]] {
            let parts = output.flatMap { item -> [String] in
                guard let content = item["content"] as? [[String: Any]] else { return [] }
                return content.compactMap { c in
                    (c["type"] as? String) == "output_text" ? c["text"] as? String : nil
                }
            }
            if !parts.isEmpty { return parts.joined() }
        }
        if let choices = json["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content
        }
        return nil
    }
}
