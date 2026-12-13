import Foundation
import Observation

// MARK: - Sağlayıcılar

enum AIProviderKind: String, Codable, CaseIterable, Identifiable {
    case claude, openai, gemini

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .openai: return "ChatGPT"
        case .gemini: return "Gemini"
        }
    }

    var company: String {
        switch self {
        case .claude: return "Anthropic"
        case .openai: return "OpenAI"
        case .gemini: return "Google"
        }
    }

    var icon: String {
        switch self {
        case .claude: return "sparkle"
        case .openai: return "bubble.left.and.bubble.right.fill"
        case .gemini: return "wand.and.stars"
        }
    }

    /// Varsayılan model. Ayarlardan istediğin model adını yazabilirsin.
    var defaultModel: String {
        switch self {
        case .claude: return "claude-sonnet-5-5"
        case .openai: return "gpt-5-mini"
        case .gemini: return "gemini-2.5-flash"
        }
    }

    var suggestedModels: [String] {
        switch self {
        case .claude: return ["claude-sonnet-5-5", "claude-haiku-5-5", "claude-opus-5-5"]
        case .openai: return ["gpt-5-mini", "gpt-5", "gpt-4.1-mini"]
        case .gemini: return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.5-flash-lite"]
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .claude: return "sk-ant-..."
        case .openai: return "sk-..."
        case .gemini: return "AIza..."
        }
    }

    var keyURL: URL {
        switch self {
        case .claude: return URL(string: "https://console.anthropic.com/settings/keys")!
        case .openai: return URL(string: "https://platform.openai.com/api-keys")!
        case .gemini: return URL(string: "https://aistudio.google.com/app/apikey")!
        }
    }
}

struct AIMessage: Codable, Hashable {
    enum Role: String, Codable { case user, assistant }
    var role: Role
    var content: String
}

enum AIError: LocalizedError {
    case missingKey
    case http(Int, String)
    case emptyResponse
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return T("API anahtarı bulunamadı. Ayarlar > Yapay Zekâ bölümünden anahtarını ekle.", "No API key found. Add your key in Settings > AI.")
        case .http(let code, let message):
            if code == 401 || code == 403 { return T("API anahtarı geçersiz veya yetkisiz (\(code)).", "API key is invalid or unauthorized (\(code)).") }
            if code == 429 { return T("İstek limiti aşıldı ya da bakiye yetersiz (429). Biraz sonra tekrar dene.", "Rate limit or quota exceeded (429). Try again shortly.") }
            return T("Yapay zekâ hatası (\(code)): \(message)", "AI error (\(code)): \(message)")
        case .emptyResponse:
            return T("Yapay zekâdan boş yanıt geldi. Tekrar dene.", "The AI returned an empty response. Please retry.")
        case .decoding:
            return T("Yapay zekâ yanıtı okunamadı. Tekrar dene.", "Couldn't read the AI response. Please retry.")
        }
    }
}

protocol AIClient {
    func complete(system: String, messages: [AIMessage], expectJSON: Bool, maxTokens: Int) async throws -> String
}

enum AIClientFactory {
    static func make(provider: AIProviderKind, model: String, apiKey: String) -> AIClient {
        let model = model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? provider.defaultModel : model
        switch provider {
        case .claude: return ClaudeClient(apiKey: apiKey, model: model)
        case .openai: return OpenAIClient(apiKey: apiKey, model: model)
        case .gemini: return GeminiClient(apiKey: apiKey, model: model)
        }
    }
}

// MARK: - Etkinlik (üstteki ince yükleme çubuğu için)

@MainActor
@Observable
final class AIActivity {
    static let shared = AIActivity()
    private(set) var pending = 0
    var isBusy: Bool { pending > 0 }
    func begin() { pending += 1 }
    func end() { pending = max(0, pending - 1) }
}

// MARK: - HTTP

enum HTTP {
    static func send(_ request: URLRequest) async throws -> [String: Any] {
        await AIActivity.shared.begin()
        do {
            let result = try await sendRaw(request)
            await AIActivity.shared.end()
            return result
        } catch {
            await AIActivity.shared.end()
            throw error
        }
    }

    private static func sendRaw(_ request: URLRequest) async throws -> [String: Any] {
        var request = request
        request.timeoutInterval = 120
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            var message = String(data: data, encoding: .utf8) ?? ""
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let err = obj["error"] as? [String: Any], let m = err["message"] as? String { message = m }
                else if let m = obj["message"] as? String { message = m }
            }
            throw AIError.http(status, String(message.prefix(300)))
        }
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AIError.emptyResponse }
        return obj
    }

    static func jsonRequest(url: URL, headers: [String: String], body: [String: Any]) throws -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        headers.forEach { req.setValue($0.value, forHTTPHeaderField: $0.key) }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }
}

private let jsonOnlyInstruction = "\n\nRespond ONLY with a single valid JSON object. No markdown fences, no commentary."

// MARK: - Claude (Anthropic Messages API)

struct ClaudeClient: AIClient {
    let apiKey: String
    let model: String

    func complete(system: String, messages: [AIMessage], expectJSON: Bool, maxTokens: Int) async throws -> String {
        let body: [String: Any] = [
            "model": model,
            "max_tokens": maxTokens,
            "system": expectJSON ? system + jsonOnlyInstruction : system,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        ]
        let req = try HTTP.jsonRequest(
            url: URL(string: "https://api.anthropic.com/v1/messages")!,
            headers: ["x-api-key": apiKey, "anthropic-version": "2023-06-01"],
            body: body
        )
        let json = try await HTTP.send(req)
        let blocks = json["content"] as? [[String: Any]] ?? []
        let text = blocks.compactMap { ($0["type"] as? String) == "text" ? $0["text"] as? String : nil }.joined()
        guard !text.isEmpty else { throw AIError.emptyResponse }
        return text
    }
}

// MARK: - ChatGPT (OpenAI Chat Completions)

struct OpenAIClient: AIClient {
    let apiKey: String
    let model: String

    func complete(system: String, messages: [AIMessage], expectJSON: Bool, maxTokens: Int) async throws -> String {
        var all: [[String: String]] = [["role": "system", "content": expectJSON ? system + jsonOnlyInstruction : system]]
        all += messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        var body: [String: Any] = [
            "model": model,
            "messages": all,
            "max_completion_tokens": maxTokens
        ]
        if expectJSON { body["response_format"] = ["type": "json_object"] }
        // gpt-5 ailesi akıl yürütme modelleri: hız için en düşük akıl yürütme
        if model.hasPrefix("gpt-5") { body["reasoning_effort"] = "minimal" }
        else if model.range(of: "^o[0-9]", options: .regularExpression) != nil { body["reasoning_effort"] = "low" }
        let req = try HTTP.jsonRequest(
            url: URL(string: "https://api.openai.com/v1/chat/completions")!,
            headers: ["Authorization": "Bearer \(apiKey)"],
            body: body
        )
        let json = try await HTTP.send(req)
        let choices = json["choices"] as? [[String: Any]] ?? []
        let message = choices.first?["message"] as? [String: Any]
        guard let text = message?["content"] as? String, !text.isEmpty else { throw AIError.emptyResponse }
        return text
    }
}

// MARK: - Gemini (Google Generative Language API)

struct GeminiClient: AIClient {
    let apiKey: String
    let model: String

    func complete(system: String, messages: [AIMessage], expectJSON: Bool, maxTokens: Int) async throws -> String {
        var config: [String: Any] = ["maxOutputTokens": maxTokens]
        if expectJSON { config["responseMimeType"] = "application/json" }
        // Gemini 2.5: düşünmeyi kapat (Pro'da kapatılamaz, en düşük bütçe)
        if model.contains("gemini-2.5") { config["thinkingConfig"] = ["thinkingBudget": model.contains("pro") ? 128 : 0] }
        let body: [String: Any] = [
            "systemInstruction": ["parts": [["text": expectJSON ? system + jsonOnlyInstruction : system]]],
            "contents": messages.map { m -> [String: Any] in ["role": m.role == .user ? "user" : "model", "parts": [["text": m.content]]] },
            "generationConfig": config
        ]
        let escaped = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? model
        let req = try HTTP.jsonRequest(
            url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(escaped):generateContent")!,
            headers: ["x-goog-api-key": apiKey],
            body: body
        )
        let json = try await HTTP.send(req)
        let candidates = json["candidates"] as? [[String: Any]] ?? []
        let content = candidates.first?["content"] as? [String: Any]
        let parts = content?["parts"] as? [[String: Any]] ?? []
        let text = parts.compactMap { $0["text"] as? String }.joined()
        guard !text.isEmpty else { throw AIError.emptyResponse }
        return text
    }
}

// MARK: - JSON ayıklama

enum JSONExtractor {
    static func decode<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = s.firstIndex(where: { $0 == "{" || $0 == "[" }),
           let end = s.lastIndex(where: { $0 == "}" || $0 == "]" }),
           start <= end {
            s = String(s[start...end])
        }
        guard let data = s.data(using: .utf8) else { throw AIError.decoding("utf8") }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AIError.decoding(error.localizedDescription)
        }
    }
}
