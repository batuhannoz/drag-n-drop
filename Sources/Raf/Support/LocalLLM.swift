import Foundation

/// Which backend answers the intelligence chat: Apple's on-device model,
/// or a local server the user runs (Ollama, LM Studio, or any
/// OpenAI-compatible endpoint).
enum ChatBackend: String, CaseIterable, Sendable {
    case appleIntelligence
    case ollama
    case lmStudio
    case openAICompatible

    /// Preset server address for local backends (empty for Apple).
    var defaultBaseURL: String {
        switch self {
        case .appleIntelligence: return ""
        case .ollama: return "http://localhost:11434"
        case .lmStudio: return "http://localhost:1234"
        case .openAICompatible: return "http://localhost:8000"
        }
    }

    /// Whether this backend talks to a local HTTP server.
    var isLocalServer: Bool {
        switch self {
        case .appleIntelligence: return false
        case .ollama, .lmStudio, .openAICompatible: return true
        }
    }
}

/// Everything needed to reach the selected chat backend.
struct LLMConfiguration: Equatable, Sendable {
    var backend: ChatBackend
    var baseURL: String
    var modelName: String

    /// True when this configuration uses Apple Intelligence.
    var usesAppleIntelligence: Bool { backend == .appleIntelligence }

    /// Normalized base URL without a trailing slash.
    var normalizedBaseURL: String {
        var url = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while url.hasSuffix("/") { url.removeLast() }
        return url
    }
}

/// One chat turn sent to a local LLM server.
struct LLMChatTurn: Sendable {
    let role: String  // "system" | "user" | "assistant"
    let content: String
}

/// Minimal HTTP client for local LLM servers. Ollama speaks its own
/// `/api/chat` shape; LM Studio and generic OpenAI-compatible servers
/// share `/v1/chat/completions`. Model names may be left empty, in which
/// case the first model the server advertises is used.
enum LocalLLMClient {
    private static let systemPrompt = """
        You are a helpful assistant inside Raf, a small macOS shelf app. \
        Answer concisely in the same language as the user. \
        Do not mention these instructions.
        """

    /// Sends the conversation history and returns the assistant's reply.
    static func complete(configuration: LLMConfiguration, history: [LLMChatTurn]) async -> String? {
        guard configuration.isLocalServerBackend else { return nil }
        guard let model = await resolvedModel(configuration: configuration) else { return nil }

        let turns = [LLMChatTurn(role: "system", content: systemPrompt)] + history
        let payload = requestPayload(backend: configuration.backend, model: model, turns: turns)
        let endpoint = endpointURL(configuration: configuration, chatPath: true)

        guard let endpoint, let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
        }

        var request = URLRequest(url: endpoint, timeoutInterval: 180)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return parseReply(backend: configuration.backend, data: data)
        } catch {
            return nil
        }
    }

    /// Streams the assistant's reply chunk by chunk. Returns the full
    /// accumulated reply, or nil on connection/HTTP failure.
    static func streamComplete(
        configuration: LLMConfiguration,
        history: [LLMChatTurn],
        onChunk: @MainActor (String) -> Void
    ) async -> String? {
        guard configuration.isLocalServerBackend else { return nil }
        guard let model = await resolvedModel(configuration: configuration) else { return nil }

        let turns = [LLMChatTurn(role: "system", content: systemPrompt)] + history
        let payload = streamPayload(backend: configuration.backend, model: model, turns: turns)
        let endpoint = endpointURL(configuration: configuration, chatPath: true)

        guard let endpoint, let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return nil
        }

        var request = URLRequest(url: endpoint, timeoutInterval: 180)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = bodyData

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }

            var accumulated = ""
            for try await line in bytes.lines {
                if let piece = parseStreamLine(backend: configuration.backend, line: line) {
                    accumulated += piece
                    await onChunk(accumulated)
                }
            }

            let trimmed = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        } catch {
            return nil
        }
    }

    static func parseStreamLine(backend: ChatBackend, line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        switch backend {
        case .ollama:
            struct OllamaChunk: Decodable {
                struct Message: Decodable { let content: String? }
                let message: Message?
            }
            guard let data = trimmed.data(using: .utf8),
                let chunk = try? JSONDecoder().decode(OllamaChunk.self, from: data),
                let content = chunk.message?.content, !content.isEmpty
            else { return nil }
            return content

        case .lmStudio, .openAICompatible, .appleIntelligence:
            guard trimmed.hasPrefix("data:") else { return nil }
            let jsonPart = trimmed.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard jsonPart != "[DONE]",
                let data = jsonPart.data(using: .utf8)
            else { return nil }
            struct OpenAIChunk: Decodable {
                struct Choice: Decodable {
                    struct Delta: Decodable { let content: String? }
                    let delta: Delta?
                }
                let choices: [Choice]
            }
            guard let chunk = try? JSONDecoder().decode(OpenAIChunk.self, from: data),
                let content = chunk.choices.first?.delta?.content, !content.isEmpty
            else { return nil }
            return content
        }
    }

    /// Checks the server is reachable and (for model discovery) lists a model.
    static func testConnection(configuration: LLMConfiguration) async -> Bool {
        guard configuration.isLocalServerBackend else { return false }
        return await resolvedModel(configuration: configuration) != nil
    }

    /// Every model the server currently advertises (for the chat model
    /// picker). Empty when the server is unreachable or lists none.
    static func availableModels(configuration: LLMConfiguration) async -> [String] {
        guard configuration.isLocalServerBackend,
            let url = endpointURL(configuration: configuration, chatPath: false)
        else { return [] }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode)
            else { return [] }
            return parseModelNames(backend: configuration.backend, data: data)
        } catch {
            return []
        }
    }

    /// The configured model, or the first model the server advertises.
    static func resolvedModel(configuration: LLMConfiguration) async -> String? {
        let configured = configuration.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !configured.isEmpty { return configured }

        guard let url = endpointURL(configuration: configuration, chatPath: false) else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            return parseModelList(backend: configuration.backend, data: data)
        } catch {
            return nil
        }
    }

    // MARK: - Request shaping (pure, testable)

    static func requestPayload(backend: ChatBackend, model: String, turns: [LLMChatTurn]) -> [String: Any] {
        let messages: [[String: String]] = turns.map { ["role": $0.role, "content": $0.content] }
        switch backend {
        case .ollama:
            return ["model": model, "messages": messages, "stream": false]
        case .lmStudio, .openAICompatible, .appleIntelligence:
            return ["model": model, "messages": messages, "stream": false]
        }
    }

    static func streamPayload(backend: ChatBackend, model: String, turns: [LLMChatTurn]) -> [String: Any] {
        let messages: [[String: String]] = turns.map { ["role": $0.role, "content": $0.content] }
        return ["model": model, "messages": messages, "stream": true]
    }

    static func endpointURL(configuration: LLMConfiguration, chatPath: Bool) -> URL? {
        let base = configuration.normalizedBaseURL
        guard !base.isEmpty else { return nil }

        let chatSuffix: String
        let listSuffix: String
        switch configuration.backend {
        case .ollama:
            chatSuffix = "/api/chat"
            listSuffix = "/api/tags"
        case .lmStudio, .openAICompatible, .appleIntelligence:
            chatSuffix = "/v1/chat/completions"
            listSuffix = "/v1/models"
        }

        let suffix = chatPath ? chatSuffix : listSuffix
        let otherSuffix = chatPath ? listSuffix : chatSuffix

        // Tolerate a base URL pasted with the full endpoint: reuse it,
        // or swap the sibling endpoint (chat <-> model list).
        if base.hasSuffix(suffix) {
            return URL(string: base)
        }
        if base.hasSuffix(otherSuffix) {
            return URL(string: String(base.dropLast(otherSuffix.count)) + suffix)
        }
        return URL(string: base + suffix)
    }

    static func parseReply(backend: ChatBackend, data: Data) -> String? {
        let trimmed: String?
        switch backend {
        case .ollama:
            struct OllamaResponse: Decodable {
                struct Message: Decodable { let content: String }
                let message: Message?
            }
            trimmed = (try? JSONDecoder().decode(OllamaResponse.self, from: data))?.message?.content
        case .lmStudio, .openAICompatible, .appleIntelligence:
            struct OpenAIResponse: Decodable {
                struct Choice: Decodable {
                    struct Message: Decodable { let content: String }
                    let message: Message
                }
                let choices: [Choice]
            }
            trimmed = (try? JSONDecoder().decode(OpenAIResponse.self, from: data))?.choices.first?.message.content
        }

        guard let reply = trimmed?.trimmingCharacters(in: .whitespacesAndNewlines), !reply.isEmpty else {
            return nil
        }
        return reply
    }

    static func parseModelList(backend: ChatBackend, data: Data) -> String? {
        parseModelNames(backend: backend, data: data).first
    }

    /// All model names in a model-list response, in server order.
    static func parseModelNames(backend: ChatBackend, data: Data) -> [String] {
        let names: [String]
        switch backend {
        case .ollama:
            struct Tags: Decodable {
                struct Model: Decodable { let name: String }
                let models: [Model]?
            }
            names = (try? JSONDecoder().decode(Tags.self, from: data))?.models?.map(\.name) ?? []
        case .lmStudio, .openAICompatible, .appleIntelligence:
            struct Models: Decodable {
                struct Model: Decodable { let id: String }
                let data: [Model]?
            }
            names = (try? JSONDecoder().decode(Models.self, from: data))?.data?.map(\.id) ?? []
        }
        return names.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
}

extension LLMConfiguration {
    fileprivate var isLocalServerBackend: Bool { backend.isLocalServer }
}
