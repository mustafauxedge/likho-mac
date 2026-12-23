import Foundation

enum GeminiError: LocalizedError {
    case noAPIKey
    case badResponse(String)
    case apiError(String)

    var errorDescription: String? {
        switch self {
        case .noAPIKey:
            return "No Gemini API key yet. Open Settings and paste your free key."
        case .badResponse(let detail):
            return "Unexpected response from Gemini. \(detail)"
        case .apiError(let message):
            return message
        }
    }
}

/// Talks to Google's Gemini API with the user's own free-tier key.
/// Speed-tuned: streaming (words appear as they are generated),
/// thinking turned to minimum (translation/grammar needs no deep
/// reasoning), short prompts, and an in-memory result cache.
struct GeminiClient {

    /// Current free-tier model (Dec 2026). Editable in Settings so the app
    /// never hard-breaks when Google renames models.
    static let defaultModel = "gemini-3.5-flash-lite"

    static var model: String {
        let saved = UserDefaults.standard.string(forKey: "geminiModel")?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return saved.isEmpty ? defaultModel : saved
    }

    /// Same text + action again (e.g. re-clicking a tab) = instant.
    private static var cache: [String: String] = [:]
    private static var lastWarmUp: Date = .distantPast

    /// Warm the TLS connection to Google so the first real request
    /// doesn't pay the handshake cost. No API key, no quota used.
    static func warmUp() {
        guard Date().timeIntervalSince(lastWarmUp) > 60 else { return }
        lastWarmUp = Date()
        guard let url = URL(string: "https://generativelanguage.googleapis.com/") else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "HEAD"
        request.timeoutInterval = 5
        URLSession.shared.dataTask(with: request).resume()
    }

    func process(text: String, action: WritingAction, tone: Tone,
                 direction overrideDirection: TranslateDirection? = nil,
                 onPartial: ((String) -> Void)? = nil) async throws -> String {
        guard let apiKey = KeychainStore.load() else {
            throw GeminiError.noAPIKey
        }

        let modelName = Self.model
        // Explicit direction (panel chips / pill ⇄) wins over auto-detect.
        let direction = overrideDirection ?? TextLanguage.direction(of: text)
        let cacheKey = "\(modelName)|\(action.rawValue)|\(tone.rawValue)|\(direction)|\(text)"
        if let cached = Self.cache[cacheKey] {
            onPartial?(cached)
            return cached
        }

        let systemPrompt: String
        switch action {
        case .fixGrammar:
            systemPrompt = "Fix grammar, spelling and punctuation. Keep meaning, tone, names, numbers, formatting. Return ONLY the corrected text."
        case .translate:
            // Bidirectional (v1.5): direction follows the selected script.
            switch direction {
            case .banglaToEnglish:
                systemPrompt = "Translate the Bangla/mixed text into natural professional English. Keep names, numbers, intent. Return ONLY the translation."
            case .englishToBangla:
                systemPrompt = "Translate the English text into natural, easy Bangla (Bengali script) that a Bangladeshi reader understands at once. Keep names, numbers, intent and tone. Technical terms with no common Bangla equivalent may stay in English. Return ONLY the translation."
            }
        case .rewrite:
            systemPrompt = "Rewrite so it sounds \(tone.instruction). Bangla input → English output. Keep meaning, names, numbers. Return ONLY the rewritten text."
        }

        guard let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(modelName):streamGenerateContent?alt=sse") else {
            throw GeminiError.badResponse("Invalid model name: \(modelName)")
        }

        // Thinking off/minimal = much faster first word for this kind of task.
        let thinking: GenerateRequest.ThinkingConfig?
        if modelName.contains("gemini-3") {
            thinking = .init(thinkingLevel: "minimal", thinkingBudget: nil)
        } else if modelName.contains("2.5") {
            thinking = .init(thinkingLevel: nil, thinkingBudget: 0)
        } else {
            thinking = nil
        }

        let body = GenerateRequest(
            systemInstruction: GenerateRequest.Content(parts: [GenerateRequest.Part(text: systemPrompt)]),
            contents: [GenerateRequest.Content(parts: [GenerateRequest.Part(text: text)])],
            generationConfig: GenerateRequest.Config(
                temperature: 0.1,
                maxOutputTokens: min(1024, max(160, text.count * 2)),
                thinkingConfig: thinking
            )
        )

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONEncoder().encode(body)
        request.timeoutInterval = 30

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GeminiError.badResponse("No HTTP response.")
        }

        if http.statusCode != 200 {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            if let apiError = try? JSONDecoder().decode(APIErrorResponse.self, from: data) {
                throw GeminiError.apiError(friendlyMessage(for: http.statusCode,
                                                           raw: apiError.error.message))
            }
            throw GeminiError.apiError(friendlyMessage(for: http.statusCode, raw: ""))
        }

        // Server-sent events: "data: {json}" lines, text arrives in pieces.
        var full = ""
        var lastSent = Date.distantPast
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard !json.isEmpty, let data = json.data(using: .utf8),
                  let chunk = try? JSONDecoder().decode(GenerateResponse.self, from: data) else {
                continue
            }
            let piece = chunk.candidates?.first?.content?.parts?
                .compactMap { $0.text }.joined() ?? ""
            guard !piece.isEmpty else { continue }
            full += piece
            // Update UI at most ~20x/sec to keep it smooth.
            if Date().timeIntervalSince(lastSent) > 0.05 {
                lastSent = Date()
                onPartial?(full)
            }
        }

        let result = full.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else {
            throw GeminiError.badResponse("Gemini returned an empty result. Try again.")
        }
        if Self.cache.count > 100 { Self.cache.removeAll() }
        Self.cache[cacheKey] = result
        onPartial?(result)
        return result
    }

    private func friendlyMessage(for status: Int, raw: String) -> String {
        switch status {
        case 400:
            return "Gemini rejected the request. Check the model name in Settings. \(raw)"
        case 403:
            return "Gemini refused the key (403). The free tier may not be available for this Google project, or the key is wrong. Check the key in Settings, or create a new free key at aistudio.google.com/apikey. \(raw)"
        case 404:
            return "Model not found (404). Google may have renamed it — update the model name in Settings. \(raw)"
        case 429:
            return "Free-tier limit reached for now (429). Wait a minute, or try again tomorrow if the daily limit is used up."
        default:
            return "Gemini error \(status). \(raw)"
        }
    }

    // MARK: - Wire format

    private struct GenerateRequest: Encodable {
        struct Part: Encodable { let text: String }
        struct Content: Encodable { let parts: [Part] }
        struct ThinkingConfig: Encodable {
            let thinkingLevel: String?
            let thinkingBudget: Int?
        }
        struct Config: Encodable {
            let temperature: Double
            let maxOutputTokens: Int
            let thinkingConfig: ThinkingConfig?
        }
        let systemInstruction: Content
        let contents: [Content]
        let generationConfig: Config
    }

    private struct GenerateResponse: Decodable {
        struct Candidate: Decodable {
            struct Content: Decodable {
                struct Part: Decodable { let text: String? }
                let parts: [Part]?
            }
            let content: Content?
        }
        let candidates: [Candidate]?
    }

    private struct APIErrorResponse: Decodable {
        struct APIError: Decodable { let message: String }
        let error: APIError
    }
}
