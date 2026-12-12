import Combine
import Foundation
import FoundationModels

/// Thin wrapper around Apple's on-device Foundation Models (macOS 26+).
///
/// Everything runs locally through `SystemLanguageModel`; nothing leaves
/// the Mac. When the framework or device is unavailable, calls return nil
/// and the UI hides the actions.
enum AppleIntelligence {
    static var isAvailable: Bool {
        guard #available(macOS 26.0, *) else { return false }
        return SystemLanguageModel.default.availability == .available
    }

    /// Summarizes text in its own language with a fresh session.
    @MainActor
    static func summarize(_ text: String) async -> String? {
        guard isAvailable, #available(macOS 26.0, *) else { return nil }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let session = LanguageModelSession(
            instructions:
                "Summarize the user's text concisely, in the same language as the input. Reply with the summary only."
        )

        do {
            let response = try await session.respond(to: trimmed)
            let summary = LocalLLMClient.cleanModelOutput(response.content)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return summary.isEmpty ? nil : summary
        } catch {
            return nil
        }
    }
}

/// One message in the in-island Apple Intelligence chat. Persisted inside
/// chat conversations (see `ChatHistory`), so it is Codable; `contextText`
/// carries extracted attachment content for the model without polluting
/// the text shown in the bubble.
struct IntelligenceChatMessage: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    let isUser: Bool
    let text: String
    var date: Date = Date()
    var attachmentNames: [String] = []
    var contextText: String = ""
    /// Folders attached with this user message; the model may research
    /// them with the file tools during this conversation.
    var toolRootPaths: [String] = []
    /// Tool invocations made while producing this (assistant) reply.
    var toolCalls: [ChatToolCallRecord] = []

    /// What the model should read for this message (text + attachments).
    var modelText: String {
        if contextText.isEmpty { return text }
        return text.isEmpty ? contextText : "\(text)\n\n\(contextText)"
    }
}

/// Stateful multi-conversation chat. The active conversation is backed by
/// a single on-device `LanguageModelSession` (kept untyped so this file
/// still compiles on macOS versions without Foundation Models) for the
/// Apple backend, or by HTTP calls for local LLM servers. Completed
/// conversations persist through `ChatHistoryStore`.
@MainActor
final class IntelligenceChatController: ObservableObject {
    @Published private(set) var conversations: [ChatConversation] = []
    @Published private(set) var activeConversationID: UUID?
    @Published private(set) var isResponding = false
    /// Outcome of the most recently completed request, recorded
    /// before `isResponding` flips back to false so observers of the
    /// transition (the wing indicator, completion sound) can tell a
    /// real answer from an error bubble.
    @Published private(set) var lastRequestSucceeded: Bool?

    private let store: ChatHistoryStore
    private var sessionStorage: Any?

    init(store: ChatHistoryStore = ChatHistoryStore()) {
        self.store = store
        self.conversations = store.conversations
        self.activeConversationID =
            store.conversations
            .max(by: { $0.updatedAt < $1.updatedAt })?.id
        self.sessionStorage = nil
    }

    // MARK: - Derived state

    var activeConversation: ChatConversation? {
        guard let activeConversationID else { return nil }
        return conversations.first { $0.id == activeConversationID }
    }

    var messages: [IntelligenceChatMessage] {
        activeConversation?.messages ?? []
    }

    /// Conversations grouped for the history list: named groups first
    /// (alphabetical), ungrouped chats last; newest first inside a group.
    var groupedConversations: [(group: String, items: [ChatConversation])] {
        let sorted = conversations.sorted { $0.updatedAt > $1.updatedAt }
        var groups: [String: [ChatConversation]] = [:]
        for conversation in sorted {
            groups[conversation.group, default: []].append(conversation)
        }
        let names = groups.keys.filter { !$0.isEmpty }.sorted()
        var result = names.map { (group: $0, items: groups[$0] ?? []) }
        if let ungrouped = groups[""] {
            result.append((group: "", items: ungrouped))
        }
        return result
    }

    var groupNames: [String] { store.groupNames }

    // MARK: - Conversation lifecycle

    func newChat() {
        activeConversationID = nil
        sessionStorage = nil
    }

    func openConversation(id: UUID) {
        activeConversationID = id
        sessionStorage = nil
    }

    /// Deletes a conversation (also from the active slot, starting fresh).
    func deleteConversation(id: UUID) {
        store.delete(id: id)
        conversations = store.conversations
        if activeConversationID == id {
            activeConversationID = nil
            sessionStorage = nil
        }
    }

    /// Deletes the active conversation, if any (the header trash button).
    func clear() {
        if let activeConversationID {
            deleteConversation(id: activeConversationID)
        } else {
            sessionStorage = nil
        }
    }

    /// Forks the active conversation at `messageID`: the branch holds the
    /// conversation up to and including that message, then becomes active.
    func forkActiveConversation(atMessageID messageID: UUID) {
        guard let sourceID = activeConversationID,
            let branch = store.fork(conversationID: sourceID, atMessageID: messageID)
        else { return }
        conversations = store.conversations
        activeConversationID = branch.id
        sessionStorage = nil
    }

    /// Forks another conversation whole (from the history list).
    func forkConversation(id: UUID) {
        guard let branch = store.fork(conversationID: id) else { return }
        conversations = store.conversations
        activeConversationID = branch.id
        sessionStorage = nil
    }

    func renameConversation(id: UUID, title: String) {
        store.rename(id: id, title: title)
        conversations = store.conversations
    }

    func setConversationGroup(id: UUID, group: String) {
        store.setGroup(id: id, group: group)
        conversations = store.conversations
    }

    // MARK: - Sending

    func send(
        _ rawText: String,
        attachments: [ChatAttachment] = [],
        configuration: LLMConfiguration
    ) async {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        // Attachments still being extracted are queued, not dropped: the
        // user may press Send/Enter immediately and the reply waits for
        // the extraction below instead of going out without the file.
        guard !isResponding, !text.isEmpty || !attachments.isEmpty else { return }
        if configuration.usesAppleIntelligence, !AppleIntelligence.isAvailable { return }

        var conversation = ensureActiveConversation()

        let displayedText =
            text.isEmpty
            ? attachments.map(\.name).joined(separator: ", ")
            : text
        // The user bubble lands right away (with the file names); the
        // extracted context is filled in once extraction finishes.
        let userMessage = IntelligenceChatMessage(
            isUser: true,
            text: displayedText,
            attachmentNames: attachments.map(\.name),
            contextText: "",
            toolRootPaths: attachments.filter(\.isDirectory).map {
                $0.url.standardizedFileURL.path
            }
        )
        conversation.messages.append(userMessage)
        if conversation.title.isEmpty {
            conversation.title = Self.makeTitle(from: displayedText)
        }
        conversation.updatedAt = Date()
        persist(conversation)

        isResponding = true
        defer { isResponding = false }

        // Queue behind any still-running extractions before the model
        // sees the conversation, so a just-attached document is always
        // included in the first reply.
        let resolvedAttachments = await resolveAttachments(attachments)
        let attachmentContext =
            resolvedAttachments
            .map { attachment in
                if attachment.isDirectory {
                    // Folders aren't read wholesale: the model gets a
                    // top-level listing now and researches deeper with
                    // the file tools (`toolRootPaths` on the message).
                    let listing = ChatFolderTools.quickListing(at: attachment.url.path)
                    return """
                        [Attached folder: \(attachment.name)]
                        Use the file tools to inspect this folder when the answer depends on its contents. Top-level contents:
                        \(listing)
                        """
                }
                let body =
                    attachment.extractedText.isEmpty
                    ? "(no readable text could be extracted)"
                    : attachment.extractedText
                return "[Attached file: \(attachment.name)]\n\(body)"
            }
            .joined(separator: "\n\n")

        var conversationWithContext = conversation
        var resolvedUserMessage = userMessage
        if !attachmentContext.isEmpty {
            resolvedUserMessage.contextText = attachmentContext
            if let userIndex = conversationWithContext.messages.firstIndex(where: {
                $0.id == userMessage.id
            }) {
                conversationWithContext.messages[userIndex].contextText = attachmentContext
            }
        }

        let result = await respond(
            configuration: configuration,
            conversation: conversationWithContext,
            newUserMessage: resolvedUserMessage
        ) { partial in
            self.updateStreamingReply(conversationID: conversationWithContext.id, text: partial)
        }

        var updated = conversationWithContext
        if let reply = result.text {
            updated.messages.append(
                IntelligenceChatMessage(isUser: false, text: reply, toolCalls: result.toolCalls))
        } else {
            updated.messages.append(
                IntelligenceChatMessage(
                    isUser: false, text: "__chat_error__", toolCalls: result.toolCalls)
            )
        }
        lastRequestSucceeded = result.text != nil
        updated.updatedAt = Date()
        // The user may have switched conversations while waiting; only
        // persist into the same conversation we started from.
        if activeConversationID == updated.id {
            persist(updated)
        }
    }

    /// Re-asks the model for a fresh reply to the last user message,
    /// replacing the current last assistant reply (including a failed
    /// one). The stored user message — attachments context included —
    /// is replayed, so the new answer builds on the same prompt.
    func regenerateLastReply(configuration: LLMConfiguration) async {
        guard !isResponding,
            let activeConversation,
            let assistantIndex = activeConversation.messages.lastIndex(where: { !$0.isUser }),
            assistantIndex == activeConversation.messages.count - 1,
            let userIndex = activeConversation.messages[..<assistantIndex]
                .lastIndex(where: { $0.isUser })
        else { return }
        if configuration.usesAppleIntelligence, !AppleIntelligence.isAvailable { return }

        var conversation = activeConversation
        let userMessage = conversation.messages[userIndex]
        conversation.messages.removeSubrange(assistantIndex...)
        conversation.updatedAt = Date()
        persist(conversation)

        isResponding = true
        defer { isResponding = false }

        let result = await respond(
            configuration: configuration,
            conversation: conversation,
            newUserMessage: userMessage
        ) { partial in
            self.updateStreamingReply(conversationID: conversation.id, text: partial)
        }

        var updated = conversation
        // Streaming chunks may have appended a partial reply under the
        // same conversation; replace it with the final text below.
        if let streamingIndex = updated.messages.lastIndex(where: { !$0.isUser }) {
            updated.messages.replaceSubrange(streamingIndex..., with: [])
        }
        if let reply = result.text {
            updated.messages.append(
                IntelligenceChatMessage(isUser: false, text: reply, toolCalls: result.toolCalls))
        } else {
            updated.messages.append(
                IntelligenceChatMessage(
                    isUser: false, text: "__chat_error__", toolCalls: result.toolCalls)
            )
        }
        lastRequestSucceeded = result.text != nil
        updated.updatedAt = Date()
        if activeConversationID == updated.id {
            persist(updated)
        }
    }

    /// Waits for every attachment's extraction and returns copies with the
    /// final text filled in.
    private func resolveAttachments(_ attachments: [ChatAttachment]) async -> [ChatAttachment] {
        var resolved: [ChatAttachment] = []
        resolved.reserveCapacity(attachments.count)
        for attachment in attachments {
            var copy = attachment
            copy.extractedText = await attachment.resolvedText()
            copy.isExtracting = false
            copy.extractionTask = nil
            resolved.append(copy)
        }
        return resolved
    }

    private static func makeTitle(from text: String) -> String {
        let singleLine =
            text
            .split(whereSeparator: { $0.isNewline })
            .first
            .map(String.init) ?? text
        return String(singleLine.prefix(48))
    }

    private func ensureActiveConversation() -> ChatConversation {
        if let activeConversation {
            return activeConversation
        }
        let conversation = ChatConversation.new()
        activeConversationID = conversation.id
        persist(conversation)
        return conversation
    }

    private func persist(_ conversation: ChatConversation) {
        store.upsert(conversation)
        conversations = store.conversations
    }

    // MARK: - Backends

    private func updateStreamingReply(conversationID: UUID, text: String) {
        guard activeConversationID == conversationID,
            var current = conversations.first(where: { $0.id == conversationID })
        else { return }

        if let lastIndex = current.messages.indices.last, !current.messages[lastIndex].isUser {
            current.messages[lastIndex] = IntelligenceChatMessage(
                id: current.messages[lastIndex].id,
                isUser: false,
                text: text,
                toolCalls: current.messages[lastIndex].toolCalls
            )
        } else {
            current.messages.append(IntelligenceChatMessage(isUser: false, text: text))
        }

        if let convIndex = conversations.firstIndex(where: { $0.id == conversationID }) {
            conversations[convIndex] = current
        }
    }

    /// Live-updates the placeholder assistant message with the tool
    /// calls recorded so far (creates the placeholder on first call).
    private func updateStreamingToolCalls(
        conversationID: UUID,
        records: [ChatToolCallRecord]
    ) {
        guard activeConversationID == conversationID,
            var current = conversations.first(where: { $0.id == conversationID })
        else { return }

        if let lastIndex = current.messages.indices.last, !current.messages[lastIndex].isUser {
            current.messages[lastIndex].toolCalls = records
        } else {
            current.messages.append(
                IntelligenceChatMessage(isUser: false, text: "", toolCalls: records))
        }

        if let convIndex = conversations.firstIndex(where: { $0.id == conversationID }) {
            conversations[convIndex] = current
        }
    }

    /// Attached folders of this conversation that still exist, in
    /// first-seen order — the model's allowed tool territory.
    private func toolRoots(in conversation: ChatConversation) -> [String] {
        var roots: [String] = []
        for path in conversation.messages.flatMap(\.toolRootPaths) {
            let canonical = ChatFolderTools.canonical(path)
            var isDirectory: ObjCBool = false
            guard !roots.contains(canonical),
                FileManager.default.fileExists(atPath: canonical, isDirectory: &isDirectory),
                isDirectory.boolValue
            else { continue }
            roots.append(canonical)
        }
        return roots
    }

    private func respond(
        configuration: LLMConfiguration,
        conversation: ChatConversation,
        newUserMessage: IntelligenceChatMessage,
        onStreamChunk: @MainActor (String) -> Void
    ) async -> (text: String?, toolCalls: [ChatToolCallRecord]) {
        let roots = toolRoots(in: conversation)
        let recorder = ChatToolCallRecorder()
        recorder.onRecordsChanged = { [weak self] records in
            self?.updateStreamingToolCalls(conversationID: conversation.id, records: records)
        }

        if configuration.usesAppleIntelligence {
            return await respondWithAppleIntelligence(
                conversation: conversation,
                newUserMessage: newUserMessage,
                roots: roots,
                recorder: recorder,
                enabledTools: configuration.enabledTools
            )
        }

        // Computer tools are always available, so local backends go
        // through the tool loop even without an attached folder. If
        // the round comes back unparsable on the first try (a model
        // without tool support, or an unreachable server), the loop
        // falls back to plain streaming below.
        return await respondWithLocalTools(
            configuration: configuration,
            conversation: conversation,
            roots: roots,
            recorder: recorder,
            onStreamChunk: onStreamChunk
        )
    }

    /// Tool-calling loop for local backends: ask the model, run any
    /// tool calls it requests (recording each for the UI), feed the
    /// results back, and repeat until it answers in plain text.
    private func respondWithLocalTools(
        configuration: LLMConfiguration,
        conversation: ChatConversation,
        roots: [String],
        recorder: ChatToolCallRecorder,
        onStreamChunk: @MainActor (String) -> Void
    ) async -> (text: String?, toolCalls: [ChatToolCallRecord]) {
        var rounds: [LLMRoundMessage] = conversation.messages
            .filter { $0.text != "__chat_error__" && !($0.text.isEmpty && !$0.isUser) }
            .map {
                LLMRoundMessage(
                    role: $0.isUser ? "user" : "assistant",
                    content: $0.modelText
                )
            }

        // Generous round budget: multi-step research (list a folder,
        // inspect entries, then read/search the interesting ones,
        // retrying failed lookups) routinely takes more than a few
        // calls. The loop still stops as soon as the model answers
        // without requesting another tool.
        for _ in 0..<16 {
            guard
                let step = await LocalLLMClient.chatStep(
                    configuration: configuration,
                    history: rounds,
                    folderRoots: roots
                )
            else {
                if recorder.records.isEmpty {
                    // No tool round ever parsed: the model may not
                    // support tool calling. Fall back to the plain
                    // streaming chat so the conversation still works.
                    let turns = rounds.map { LLMChatTurn(role: $0.role, content: $0.content) }
                    let reply = await LocalLLMClient.streamComplete(
                        configuration: configuration,
                        history: turns,
                        onChunk: onStreamChunk
                    )
                    return (reply, [])
                }
                return (nil, recorder.records)
            }

            if step.toolCalls.isEmpty {
                if let text = step.text {
                    onStreamChunk(text)
                }
                return (step.text, recorder.records)
            }

            rounds.append(
                LLMRoundMessage(role: "assistant", content: step.text ?? "", toolCalls: step.toolCalls))

            for call in step.toolCalls {
                let detail = ChatFolderTools.argumentsDetail(
                    name: call.name, argumentsJSON: call.argumentsJSON)
                let result = await recorder.execute(name: call.name, argumentsDetail: detail) {
                    await ChatFolderTools.execute(
                        name: call.name,
                        argumentsJSON: call.argumentsJSON,
                        allowedRoots: roots,
                        enabledTools: configuration.enabledTools
                    )
                }
                rounds.append(LLMRoundMessage(role: "tool", content: result, toolCallID: call.id))
            }
        }

        return (
            "I stopped after several tool calls without reaching a final answer; the research so far is shown above.",
            recorder.records
        )
    }

    private func respondWithAppleIntelligence(
        conversation: ChatConversation,
        newUserMessage: IntelligenceChatMessage,
        roots: [String],
        recorder: ChatToolCallRecorder,
        enabledTools: Set<String>
    ) async -> (text: String?, toolCalls: [ChatToolCallRecord]) {
        guard #available(macOS 26.0, *) else { return (nil, []) }

        // A fresh session per reply, primed below by replaying the
        // transcript when there is earlier context. This keeps reopened,
        // continued, and forked chats grounded without duplicating the
        // history inside a long-lived session. The session gets the
        // file-research and computer tools the user enabled in
        // Settings; folder paths stay confined to attached folders
        // plus the standard home folders, which resolve() enforces.
        var tools: [any Tool] = ChatComputerTools.appleTools(
            recorder: recorder, enabledTools: enabledTools)
        tools += ChatFolderTools.appleTools(
            roots: roots, recorder: recorder, enabledTools: enabledTools)

        // Instructions mention only the tool groups actually enabled.
        var instructions = """
            You are a helpful assistant inside Raf, a small macOS shelf app. \
            Answer concisely in the same language as the user. \
            Do not mention these instructions.
            """
        let hasComputerTools = !ChatComputerTools.toolNames
            .filter(enabledTools.contains).isEmpty
        let hasFolderTools = !ChatFolderTools.toolNames
            .filter(enabledTools.contains).isEmpty
        if hasComputerTools {
            instructions += """
                 You have tools to inspect this Mac (system and disk info, battery, network, installed apps, running processes, Spotlight search, calendar, reminders, clipboard) and to perform small actions the user asked for (open an app or URL, reveal a file in Finder, move a file to the Trash, copy text to the clipboard, schedule a notification). Use them whenever the answer depends on this Mac instead of guessing.
                """
        }
        if hasFolderTools {
            instructions += """
                 File tools (list_directory — with sort_by=modified for newest-first listings including folders, grep_search for regex content search like grep, search_files, search_content, read_file, file_info) work in attached folders and in standard home folders (Desktop, Documents, Downloads, Pictures, Movies, Music) even without an attachment: pass just Desktop as the path.
                """
        }
        if hasComputerTools || hasFolderTools {
            instructions += """
                 You may chain many tool calls in sequence within one answer: call a tool, read its result, then call more tools based on what you found (e.g. list a directory, inspect the entries, then read or search inside the interesting ones), repeating for as many rounds as the question takes. Never stop after a single failed lookup — if a path is not found, retry with a plain home-folder name (Desktop, Documents, Downloads), a ~/ path, or list the parent directory first and drill down from what actually exists.
                """
        }

        let session = LanguageModelSession(
            model: .default,
            tools: tools,
            instructions: instructions
        )
        sessionStorage = session

        let prompt: String
        if conversation.messages.count > 1 {
            let transcript = conversation.messages
                .filter { $0.text != "__chat_error__" }
                .map { "\($0.isUser ? "User" : "Assistant"): \($0.modelText)" }
                .joined(separator: "\n")
            prompt = "Conversation so far:\n\(transcript)\n\nReply to the last user message as the assistant."
        } else {
            prompt = newUserMessage.modelText
        }

        do {
            let response = try await session.respond(to: prompt)
            let reply = LocalLLMClient.cleanModelOutput(response.content)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reply.isEmpty else { return (nil, recorder.records) }
            return (reply, recorder.records)
        } catch {
            return (nil, recorder.records)
        }
    }
}

// MARK: - Apple Intelligence tools

extension ChatFolderTools {
    /// JSON-serializes string arguments for the shared executor.
    static func argumentsJSON(_ arguments: [String: String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: arguments),
            let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    @available(macOS 26.0, *)
    static func appleTools(
        roots: [String],
        recorder: ChatToolCallRecorder,
        enabledTools: Set<String> = Set(allToolNames)
    ) -> [any Tool] {
        let tools: [any Tool] = [
            ChatFolderListDirectoryTool(roots: roots, recorder: recorder),
            ChatFolderReadFileTool(roots: roots, recorder: recorder),
            ChatFolderSearchFilesTool(roots: roots, recorder: recorder),
            ChatFolderSearchContentTool(roots: roots, recorder: recorder),
            ChatFolderGrepSearchTool(roots: roots, recorder: recorder),
            ChatFolderFileInfoTool(roots: roots, recorder: recorder),
        ]
        return tools.filter { enabledTools.contains($0.name) }
    }
}

@available(macOS 26.0, *)
private struct ChatFolderListDirectoryTool: Tool {
    let name = "list_directory"
    let description = ChatFolderTools.descriptions["list_directory"] ?? ""
    let roots: [String]
    let recorder: ChatToolCallRecorder

    @Generable
    struct Arguments {
        var path: String
        var sortBy: String?
    }

    func call(arguments: Arguments) async throws -> String {
        var args = ["path": arguments.path]
        if let sortBy = arguments.sortBy, !sortBy.isEmpty {
            args["sort_by"] = sortBy
        }
        let json = ChatFolderTools.argumentsJSON(args)
        return await recorder.execute(
            name: name,
            argumentsDetail: ChatFolderTools.argumentsDetail(name: name, argumentsJSON: json)
        ) {
            await ChatFolderTools.execute(name: name, argumentsJSON: json, allowedRoots: roots)
        }
    }
}

@available(macOS 26.0, *)
private struct ChatFolderReadFileTool: Tool {
    let name = "read_file"
    let description = ChatFolderTools.descriptions["read_file"] ?? ""
    let roots: [String]
    let recorder: ChatToolCallRecorder

    @Generable
    struct Arguments {
        var path: String
    }

    func call(arguments: Arguments) async throws -> String {
        let json = ChatFolderTools.argumentsJSON(["path": arguments.path])
        return await recorder.execute(
            name: name,
            argumentsDetail: ChatFolderTools.argumentsDetail(name: name, argumentsJSON: json)
        ) {
            await ChatFolderTools.execute(name: name, argumentsJSON: json, allowedRoots: roots)
        }
    }
}

@available(macOS 26.0, *)
private struct ChatFolderSearchFilesTool: Tool {
    let name = "search_files"
    let description = ChatFolderTools.descriptions["search_files"] ?? ""
    let roots: [String]
    let recorder: ChatToolCallRecorder

    @Generable
    struct Arguments {
        var path: String
        var query: String
    }

    func call(arguments: Arguments) async throws -> String {
        let json = ChatFolderTools.argumentsJSON([
            "path": arguments.path,
            "query": arguments.query,
        ])
        return await recorder.execute(
            name: name,
            argumentsDetail: ChatFolderTools.argumentsDetail(name: name, argumentsJSON: json)
        ) {
            await ChatFolderTools.execute(name: name, argumentsJSON: json, allowedRoots: roots)
        }
    }
}

@available(macOS 26.0, *)
private struct ChatFolderSearchContentTool: Tool {
    let name = "search_content"
    let description = ChatFolderTools.descriptions["search_content"] ?? ""
    let roots: [String]
    let recorder: ChatToolCallRecorder

    @Generable
    struct Arguments {
        var path: String
        var pattern: String
    }

    func call(arguments: Arguments) async throws -> String {
        let json = ChatFolderTools.argumentsJSON([
            "path": arguments.path,
            "pattern": arguments.pattern,
        ])
        return await recorder.execute(
            name: name,
            argumentsDetail: ChatFolderTools.argumentsDetail(name: name, argumentsJSON: json)
        ) {
            await ChatFolderTools.execute(name: name, argumentsJSON: json, allowedRoots: roots)
        }
    }
}

@available(macOS 26.0, *)
private struct ChatFolderGrepSearchTool: Tool {
    let name = "grep_search"
    let description = ChatFolderTools.descriptions["grep_search"] ?? ""
    let roots: [String]
    let recorder: ChatToolCallRecorder

    @Generable
    struct Arguments {
        var path: String
        var pattern: String
        var glob: String?
        var caseSensitive: Bool?
    }

    func call(arguments: Arguments) async throws -> String {
        var args = ["path": arguments.path, "pattern": arguments.pattern]
        if let glob = arguments.glob, !glob.isEmpty {
            args["glob"] = glob
        }
        if let caseSensitive = arguments.caseSensitive {
            args["case_sensitive"] = caseSensitive ? "true" : "false"
        }
        let json = ChatFolderTools.argumentsJSON(args)
        return await recorder.execute(
            name: name,
            argumentsDetail: ChatFolderTools.argumentsDetail(name: name, argumentsJSON: json)
        ) {
            await ChatFolderTools.execute(name: name, argumentsJSON: json, allowedRoots: roots)
        }
    }
}

@available(macOS 26.0, *)
private struct ChatFolderFileInfoTool: Tool {
    let name = "file_info"
    let description = ChatFolderTools.descriptions["file_info"] ?? ""
    let roots: [String]
    let recorder: ChatToolCallRecorder

    @Generable
    struct Arguments {
        var path: String
    }

    func call(arguments: Arguments) async throws -> String {
        let json = ChatFolderTools.argumentsJSON(["path": arguments.path])
        return await recorder.execute(
            name: name,
            argumentsDetail: ChatFolderTools.argumentsDetail(name: name, argumentsJSON: json)
        ) {
            await ChatFolderTools.execute(name: name, argumentsJSON: json, allowedRoots: roots)
        }
    }
}

// MARK: - Apple Intelligence computer tools

extension ChatComputerTools {
    @available(macOS 26.0, *)
    static func appleTools(
        recorder: ChatToolCallRecorder,
        enabledTools: Set<String> = Set(toolNames)
    ) -> [any Tool] {
        let tools: [any Tool] = [
            ChatComputerSystemInfoTool(recorder: recorder),
            ChatComputerDiskUsageTool(recorder: recorder),
            ChatComputerListApplicationsTool(recorder: recorder),
            ChatComputerRunningProcessesTool(recorder: recorder),
            ChatComputerBatteryInfoTool(recorder: recorder),
            ChatComputerNetworkInfoTool(recorder: recorder),
            ChatComputerSpotlightSearchTool(recorder: recorder),
            ChatComputerCalendarEventsTool(recorder: recorder),
            ChatComputerRemindersListTool(recorder: recorder),
            ChatComputerClipboardReadTool(recorder: recorder),
            ChatComputerSetClipboardTool(recorder: recorder),
            ChatComputerOpenApplicationTool(recorder: recorder),
            ChatComputerOpenURLTool(recorder: recorder),
            ChatComputerRevealInFinderTool(recorder: recorder),
            ChatComputerMoveToTrashTool(recorder: recorder),
            ChatComputerScheduleNotificationTool(recorder: recorder),
        ]
        return tools.filter { enabledTools.contains($0.name) }
    }

    /// Records and runs one computer tool through the shared executor.
    @available(macOS 26.0, *)
    static func runAppleTool(
        name: String,
        arguments: [String: Any],
        recorder: ChatToolCallRecorder
    ) async -> String {
        let json = argumentsJSON(arguments)
        return await recorder.execute(
            name: name,
            argumentsDetail: ChatFolderTools.argumentsDetail(name: name, argumentsJSON: json)
        ) {
            await execute(name: name, argumentsJSON: json)
        }
    }
}

@available(macOS 26.0, *)
private struct ChatComputerSystemInfoTool: Tool {
    let name = "system_info"
    let description = ChatComputerTools.descriptions["system_info"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(name: name, arguments: [:], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerDiskUsageTool: Tool {
    let name = "disk_usage"
    let description = ChatComputerTools.descriptions["disk_usage"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(name: name, arguments: [:], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerListApplicationsTool: Tool {
    let name = "list_applications"
    let description = ChatComputerTools.descriptions["list_applications"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var query: String?
    }

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(
            name: name, arguments: ["query": arguments.query ?? ""], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerRunningProcessesTool: Tool {
    let name = "running_processes"
    let description = ChatComputerTools.descriptions["running_processes"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var limit: Int?
    }

    func call(arguments: Arguments) async throws -> String {
        var args: [String: Any] = [:]
        if let limit = arguments.limit { args["limit"] = limit }
        return await ChatComputerTools.runAppleTool(name: name, arguments: args, recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerBatteryInfoTool: Tool {
    let name = "battery_info"
    let description = ChatComputerTools.descriptions["battery_info"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(name: name, arguments: [:], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerNetworkInfoTool: Tool {
    let name = "network_info"
    let description = ChatComputerTools.descriptions["network_info"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(name: name, arguments: [:], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerSpotlightSearchTool: Tool {
    let name = "spotlight_search"
    let description = ChatComputerTools.descriptions["spotlight_search"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var query: String
        var limit: Int?
    }

    func call(arguments: Arguments) async throws -> String {
        var args: [String: Any] = ["query": arguments.query]
        if let limit = arguments.limit { args["limit"] = limit }
        return await ChatComputerTools.runAppleTool(name: name, arguments: args, recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerCalendarEventsTool: Tool {
    let name = "calendar_events"
    let description = ChatComputerTools.descriptions["calendar_events"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var days: Int?
    }

    func call(arguments: Arguments) async throws -> String {
        var args: [String: Any] = [:]
        if let days = arguments.days { args["days"] = days }
        return await ChatComputerTools.runAppleTool(name: name, arguments: args, recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerRemindersListTool: Tool {
    let name = "reminders_list"
    let description = ChatComputerTools.descriptions["reminders_list"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(name: name, arguments: [:], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerClipboardReadTool: Tool {
    let name = "clipboard_read"
    let description = ChatComputerTools.descriptions["clipboard_read"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {}

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(name: name, arguments: [:], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerSetClipboardTool: Tool {
    let name = "set_clipboard"
    let description = ChatComputerTools.descriptions["set_clipboard"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var text: String
    }

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(
            name: name, arguments: ["text": arguments.text], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerOpenApplicationTool: Tool {
    let name = "open_application"
    let description = ChatComputerTools.descriptions["open_application"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var name: String
    }

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(
            name: name, arguments: ["name": arguments.name], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerOpenURLTool: Tool {
    let name = "open_url"
    let description = ChatComputerTools.descriptions["open_url"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var url: String
    }

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(
            name: name, arguments: ["url": arguments.url], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerRevealInFinderTool: Tool {
    let name = "reveal_in_finder"
    let description = ChatComputerTools.descriptions["reveal_in_finder"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var path: String
    }

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(
            name: name, arguments: ["path": arguments.path], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerMoveToTrashTool: Tool {
    let name = "move_to_trash"
    let description = ChatComputerTools.descriptions["move_to_trash"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var path: String
    }

    func call(arguments: Arguments) async throws -> String {
        await ChatComputerTools.runAppleTool(
            name: name, arguments: ["path": arguments.path], recorder: recorder)
    }
}

@available(macOS 26.0, *)
private struct ChatComputerScheduleNotificationTool: Tool {
    let name = "schedule_notification"
    let description = ChatComputerTools.descriptions["schedule_notification"] ?? ""
    let recorder: ChatToolCallRecorder

    @Generable struct Arguments {
        var title: String
        var body: String?
        var inMinutes: Int
    }

    func call(arguments: Arguments) async throws -> String {
        var args: [String: Any] = ["title": arguments.title, "in_minutes": arguments.inMinutes]
        if let body = arguments.body { args["body"] = body }
        return await ChatComputerTools.runAppleTool(name: name, arguments: args, recorder: recorder)
    }
}
