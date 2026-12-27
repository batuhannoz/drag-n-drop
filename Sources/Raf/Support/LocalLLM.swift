import Foundation

/// Which backend answers the intelligence chat: Apple's on-device model,
/// or a local server the user runs (Ollama, LM Studio, or any
/// OpenAI-compatible endpoint).
enum ChatBackend: String, CaseIterable, Sendable {
    case appleIntelligence
    case ollama
    case lmStudio
    case openAICompatible
    /// The locally installed `claude` CLI; answers come from Anthropic.
    case claudeCode

    /// Preset server address for local backends (empty for Apple).
    var defaultBaseURL: String {
        switch self {
        case .appleIntelligence, .claudeCode: return ""
        case .ollama: return "http://localhost:11434"
        case .lmStudio: return "http://localhost:1234"
        case .openAICompatible: return "http://localhost:8000"
        }
    }

    /// Model used until the user picks one; empty lets the server choose.
    var defaultModelName: String {
        self == .claudeCode ? "haiku" : ""
    }

    /// Whether this backend talks to a local HTTP server.
    var isLocalServer: Bool {
        switch self {
        case .appleIntelligence, .claudeCode: return false
        case .ollama, .lmStudio, .openAICompatible: return true
        }
    }
}

/// Everything needed to reach the selected chat backend.
struct LLMConfiguration: Equatable, Sendable {
    var backend: ChatBackend
    var baseURL: String
    var modelName: String
    /// Chat tools the user left enabled in Settings. Disabled tools
    /// are not advertised to the model and refused if called anyway.
    /// Defaults to every tool (new tools included when they appear).
    var enabledTools: Set<String> = Set(ChatFolderTools.allToolNames)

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
    /// Images attached to this (user) turn. Only sent when the model
    /// looks vision-capable; otherwise they are stripped and the
    /// turn's OCR/analysis text carries the content.
    var images: [LLMImageAttachment] = []
}

/// A base64-encoded image riding on a chat turn.
struct LLMImageAttachment: Sendable, Equatable {
    var mimeType: String
    var base64Data: String
}

/// One tool invocation requested by the model in a chat round.
struct LLMToolCall: Sendable, Equatable {
    let id: String
    let name: String
    /// Raw JSON arguments (object serialized to a string).
    let argumentsJSON: String
}

/// One round of a tool-calling exchange: either a text reply, one or
/// more tool calls for the client to execute, or both.
struct LLMChatStep: Sendable, Equatable {
    var text: String?
    var toolCalls: [LLMToolCall] = []
}

/// A message in a tool-calling exchange, richer than `LLMChatTurn`:
/// assistant messages may carry the tool calls they requested, and
/// tool-result messages carry the call they answer.
struct LLMRoundMessage: Sendable {
    var role: String  // "system" | "user" | "assistant" | "tool"
    var content: String
    var toolCalls: [LLMToolCall] = []
    var toolCallID: String?
    /// Images attached to this (user) turn; see `LLMChatTurn.images`.
    var images: [LLMImageAttachment] = []
}

/// Minimal HTTP client for local LLM servers. Ollama speaks its own
/// `/api/chat` shape; LM Studio and generic OpenAI-compatible servers
/// share `/v1/chat/completions`. Model names may be left empty, in which
/// case the first model the server advertises is used.
enum LocalLLMClient {
    /// Computed per request so the pinned date/time in the runtime
    /// context is always "now", never the process-launch moment.
    static var systemPrompt: String {
        """
        You are a helpful assistant inside Raf, a small macOS shelf app. \
        Answer concisely in the same language as the user. \
        Do not mention these instructions.

        Known facts about this moment and this Mac (use them for questions about today/now; do not guess the date):
        \(ChatRuntimeContext.block())

        \(ChatRuntimeContext.agentGuidance)
        """
    }

    /// Heuristic vision check from the advertised model name.
    /// Sending images to a text-only model can make some servers
    /// reject the whole request, so images ride along only when the
    /// name looks multimodal; text models still get the full
    /// on-device image analysis in the message text.
    static func isVisionModelName(_ model: String) -> Bool {
        let name = model.lowercased()
        let hints = [
            "llava", "bakllava", "moondream", "pixtral", "internvl", "cogvlm", "fuyu",
            "idefics", "paligemma", "minicpm-v", "-vl", "_vl", "vision", "gpt-4o",
            "gemma-3", "gemma3",
        ]
        return hints.contains { name.contains($0) }
    }

    /// Images travel only on the most recent user turn (stateless
    /// HTTP rounds re-send history every time; older images' analyses
    /// remain in the text), and only to vision-looking models.
    static func visionGatedRounds(
        _ rounds: [LLMRoundMessage], model: String
    ) -> [LLMRoundMessage] {
        guard isVisionModelName(model) else {
            return rounds.map { round in
                var copy = round
                copy.images = []
                return copy
            }
        }
        guard let lastUserIndex = rounds.lastIndex(where: { $0.role == "user" }) else { return rounds }
        return rounds.enumerated().map { index, round in
            var copy = round
            if index != lastUserIndex { copy.images = [] }
            return copy
        }
    }

    /// Sends the conversation history and returns the assistant's reply.
    static func complete(configuration: LLMConfiguration, history: [LLMChatTurn]) async -> String? {
        guard configuration.isLocalServerBackend else { return nil }
        guard let model = await resolvedModel(configuration: configuration) else { return nil }

        let gated =
            isVisionModelName(model)
            ? history
            : history.map { turn in
                var copy = turn
                copy.images = []
                return copy
            }
        let turns = [LLMChatTurn(role: "system", content: systemPrompt)] + gated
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

    // MARK: - Model output cleanup

    /// Channel names whose content is reasoning, never the answer.
    private static let hiddenChannelNames: Set<String> = [
        "thought", "analysis", "thinking", "reasoning", "cot",
    ]

    /// Removes reasoning-channel blocks some local models leak into
    /// their reply text: Gemma-style `<|channel>thought … <channel|>`
    /// and `<think>…</think>`. Other channels (e.g. `final`) are
    /// unwrapped — markers dropped, content kept. An unterminated
    /// hidden block truncates the rest, which also keeps partial
    /// thoughts out of the streaming UI (the cleaner runs on the
    /// accumulated text for every chunk).
    static func cleanModelOutput(_ raw: String) -> String {
        var text = stripChannelBlocks(raw)
        text = stripDelimitedBlocks(text, open: "<think>", close: "</think>")
        return text
    }

    private static func stripChannelBlocks(_ raw: String) -> String {
        var text = raw
        let openMarker = "<|channel>"
        let closeMarker = "<channel|>"

        while let openRange = text.range(of: openMarker) {
            let nameStart = openRange.upperBound
            var nameEnd = nameStart
            while nameEnd < text.endIndex {
                let character = text[nameEnd]
                if character.isWhitespace || character == "<" { break }
                nameEnd = text.index(after: nameEnd)
            }
            let name = text[nameStart..<nameEnd].lowercased()
            let isHidden = hiddenChannelNames.contains(name)

            guard
                let closeRange = text.range(
                    of: closeMarker, range: nameEnd..<text.endIndex)
            else {
                if isHidden {
                    text = String(text[..<openRange.lowerBound])
                    break
                }
                text.replaceSubrange(openRange, with: "")
                continue
            }

            if isHidden {
                text.replaceSubrange(openRange.lowerBound..<closeRange.upperBound, with: "")
            } else {
                text.replaceSubrange(closeRange, with: "")
                text.replaceSubrange(openRange, with: "")
            }
        }

        // Stray closing markers with no opening (continuation chunks).
        return text.replacingOccurrences(of: closeMarker, with: "")
    }

    private static func stripDelimitedBlocks(_ raw: String, open: String, close: String) -> String {
        var text = raw
        while let openRange = text.range(of: open) {
            guard
                let closeRange = text.range(
                    of: close, range: openRange.upperBound..<text.endIndex)
            else {
                text = String(text[..<openRange.lowerBound])
                break
            }
            text.replaceSubrange(openRange.lowerBound..<closeRange.upperBound, with: "")
        }
        return text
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

        let gated =
            isVisionModelName(model)
            ? history
            : history.map { turn in
                var copy = turn
                copy.images = []
                return copy
            }
        let turns = [LLMChatTurn(role: "system", content: systemPrompt)] + gated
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
                    await onChunk(cleanModelOutput(accumulated))
                }
            }

            let trimmed = cleanModelOutput(accumulated)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        } catch {
            return nil
        }
    }

    // MARK: - Tool calling (one non-streaming round)

    /// Runs one chat round with the folder-research tools advertised.
    /// The caller executes any returned tool calls and feeds the
    /// results back as `tool` messages in the next round.
    static func chatStep(
        configuration: LLMConfiguration,
        history: [LLMRoundMessage],
        folderRoots: [String],
        attachedFilePaths: [String] = []
    ) async -> LLMChatStep? {
        guard configuration.isLocalServerBackend else { return nil }
        guard let model = await resolvedModel(configuration: configuration) else { return nil }

        var system =
            systemPrompt + "\n"
            + ChatRuntimeContext.block(
                attachedFolders: folderRoots, attachedFiles: attachedFilePaths)

        // Only describe tool groups the user actually enabled in
        // Settings — advertising (or executing) a disabled tool
        // would contradict their choice.
        let enabled = configuration.enabledTools
        let folderTools = ChatFolderTools.toolNames.filter(enabled.contains)
        let computerTools = ChatComputerTools.toolNames.filter(enabled.contains)

        if !computerTools.isEmpty {
            system += """

                You also have tools to inspect this Mac (\(computerTools.joined(separator: ", "))) and to perform actions the user asked for (create reminders and calendar events, complete/delete reminders, schedule notifications/timers, open an app or URL, reveal a file in Finder, move a file to the Trash, copy text to the clipboard). Use them whenever the answer depends on this Mac instead of guessing. spotlight_search searches the whole Mac when no folder is scoped.

                CRITICAL — CALL the tool, do not just say you will: whenever the user asks you to do something (set a reminder, add an event, open an app, copy text, schedule a notification…), you MUST call the matching tool in the same turn and only confirm afterwards, based on the tool's result. Never write "I will remind you…", "done", "I've set it" or similar in plain text without a successful tool call — without the call nothing actually happens. Example: "2 dakika sonra hatırlat" → call create_reminder(title="…", in_minutes=2) first, then reply that it is set. For times: use in_minutes/in_seconds for relative times ("in 2 minutes"), and due_at/start_at ISO 8601 clock times computed from the current date/time above for absolute ones ("tomorrow at 9"). If a tool call fails, tell the user honestly what failed instead of claiming success.
                """
        }
        if !folderTools.isEmpty {
            var folderNote = """

                File tools available: \(folderTools.joined(separator: ", ")). \
                They work inside attached folders AND inside standard home folders (Desktop, Documents, Downloads, Pictures, Movies, Music, Applications) even when nothing is attached — pass a plain name like Desktop as the path, or a ~/ path. \
                For "most recently updated" questions call list_directory with sort_by=modified (newest first, folders included). \
                For content search use grep_search with a regular expression (like grep; optional glob such as *.swift limits file types), search_content for plain text, and search_files to find files by name. For questions about an image use analyze_image (or read_file) on the attached image's path.
                """
            if !folderRoots.isEmpty {
                folderNote +=
                    " The user attached these folders for you to research: \(folderRoots.joined(separator: ", ")); paths may also be relative to them."
            }
            if !attachedFilePaths.isEmpty {
                folderNote +=
                    " Files attached to this conversation are already provided in the messages (with their contents/analysis): \(attachedFilePaths.joined(separator: ", ")). Pass an exact path from this list — or just its bare filename — to read_file/analyze_image/file_info when you need it again."
            }
            system += folderNote
        }
        if !folderTools.isEmpty || !computerTools.isEmpty {
            system += """

                You may chain many tool calls in sequence within one answer: call a tool, read its result, then call more tools based on what you found (e.g. list a directory, inspect the entries, then read or search inside the interesting ones), repeating for as many rounds as the question takes. Never stop after a single failed lookup — if a path is not found, retry with a plain home-folder name (Desktop, Documents, Downloads), a ~/ path, or list the parent directory first and drill down from what actually exists.
                """
        }
        let turns =
            [LLMRoundMessage(role: "system", content: system)]
            + visionGatedRounds(history, model: model)
        let payload = toolRequestPayload(
            backend: configuration.backend, model: model, turns: turns,
            enabledTools: enabled)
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
            return parseToolStep(backend: configuration.backend, data: data)
        } catch {
            return nil
        }
    }

    static func toolRequestPayload(
        backend: ChatBackend,
        model: String,
        turns: [LLMRoundMessage],
        enabledTools: Set<String> = Set(ChatFolderTools.allToolNames)
    ) -> [String: Any] {
        let messages: [[String: Any]] = turns.map { round in
            var message = chatMessage(
                role: round.role, content: round.content, images: round.images, backend: backend)
            if !round.toolCalls.isEmpty {
                message["tool_calls"] = round.toolCalls.map { call in
                    [
                        "id": call.id,
                        "type": "function",
                        "function": [
                            "name": call.name,
                            "arguments": call.argumentsJSON,
                        ] as [String: Any],
                    ] as [String: Any]
                }
            }
            if round.role == "tool", let toolCallID = round.toolCallID {
                message["tool_call_id"] = toolCallID
            }
            return message
        }

        var payload: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": false,
        ]
        // Omit the key entirely when the user disabled every tool:
        // some servers reject an empty tools array.
        let toolDefinitions = ChatFolderTools.definitions(enabledTools: enabledTools)
        if !toolDefinitions.isEmpty {
            payload["tools"] = toolDefinitions
        }
        if backend == .ollama {
            // Ollama accepts the same OpenAI-style tools shape on
            // /api/chat; nothing backend-specific is needed.
            payload["stream"] = false
        }
        return payload
    }

    /// Parses one non-streaming chat response into text and/or tool calls.
    static func parseToolStep(backend: ChatBackend, data: Data) -> LLMChatStep? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        let message: [String: Any]?
        switch backend {
        case .ollama:
            message = root["message"] as? [String: Any]
        case .lmStudio, .openAICompatible, .appleIntelligence, .claudeCode:
            let choices = root["choices"] as? [[String: Any]]
            message = choices?.first?["message"] as? [String: Any]
        }
        guard let message else { return nil }

        let text = (message["content"] as? String).map {
            cleanModelOutput($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        var calls: [LLMToolCall] = []
        if let rawCalls = message["tool_calls"] as? [[String: Any]] {
            for (index, raw) in rawCalls.enumerated() {
                let function = raw["function"] as? [String: Any] ?? [:]
                guard let name = function["name"] as? String, !name.isEmpty else { continue }

                let argumentsJSON: String
                if let arguments = function["arguments"] as? String {
                    argumentsJSON = arguments.isEmpty ? "{}" : arguments
                } else if let arguments = function["arguments"],
                    let encoded = try? JSONSerialization.data(withJSONObject: arguments),
                    let string = String(data: encoded, encoding: .utf8)
                {
                    // Ollama returns arguments as a JSON object.
                    argumentsJSON = string
                } else {
                    argumentsJSON = "{}"
                }

                calls.append(
                    LLMToolCall(
                        id: (raw["id"] as? String) ?? "call-\(index)-\(name)",
                        name: name,
                        argumentsJSON: argumentsJSON
                    ))
            }
        }

        let trimmed = text.flatMap { $0.isEmpty ? nil : $0 }
        guard trimmed != nil || !calls.isEmpty else { return nil }
        return LLMChatStep(text: trimmed, toolCalls: calls)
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

        case .lmStudio, .openAICompatible, .appleIntelligence, .claudeCode:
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
        if configuration.backend == .claudeCode { return ClaudeCode.executableURL() != nil }
        guard configuration.isLocalServerBackend else { return false }
        return await resolvedModel(configuration: configuration) != nil
    }

    /// Every model the server currently advertises (for the chat model
    /// picker). Empty when the server is unreachable or lists none.
    static func availableModels(configuration: LLMConfiguration) async -> [String] {
        if configuration.backend == .claudeCode { return ClaudeCode.modelAliases }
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

    /// One wire message. Without images this is the plain
    /// `{"role", "content"}` shape both backend families accept;
    /// with images, Ollama gets its `images` array and
    /// OpenAI-compatible servers get content parts with a
    /// `data:` URI — the two dialects vision models expect.
    static func chatMessage(
        role: String, content: String, images: [LLMImageAttachment], backend: ChatBackend
    ) -> [String: Any] {
        guard !images.isEmpty else { return ["role": role, "content": content] }
        switch backend {
        case .ollama:
            return [
                "role": role,
                "content": content,
                "images": images.map(\.base64Data),
            ]
        case .lmStudio, .openAICompatible, .appleIntelligence, .claudeCode:
            var parts: [[String: Any]] = [["type": "text", "text": content]]
            for image in images {
                parts.append([
                    "type": "image_url",
                    "image_url": ["url": "data:\(image.mimeType);base64,\(image.base64Data)"],
                ])
            }
            return ["role": role, "content": parts]
        }
    }

    static func requestPayload(backend: ChatBackend, model: String, turns: [LLMChatTurn]) -> [String: Any] {
        let messages = turns.map {
            chatMessage(role: $0.role, content: $0.content, images: $0.images, backend: backend)
        }
        return ["model": model, "messages": messages, "stream": false]
    }

    static func streamPayload(backend: ChatBackend, model: String, turns: [LLMChatTurn]) -> [String: Any] {
        let messages = turns.map {
            chatMessage(role: $0.role, content: $0.content, images: $0.images, backend: backend)
        }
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
        case .lmStudio, .openAICompatible, .appleIntelligence, .claudeCode:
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
        case .lmStudio, .openAICompatible, .appleIntelligence, .claudeCode:
            struct OpenAIResponse: Decodable {
                struct Choice: Decodable {
                    struct Message: Decodable { let content: String }
                    let message: Message
                }
                let choices: [Choice]
            }
            trimmed = (try? JSONDecoder().decode(OpenAIResponse.self, from: data))?.choices.first?.message.content
        }

        guard let raw = trimmed else { return nil }
        let reply = cleanModelOutput(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !reply.isEmpty else { return nil }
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
        case .lmStudio, .openAICompatible, .appleIntelligence, .claudeCode:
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
