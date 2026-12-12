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
            let summary = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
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
            contextText: ""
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

        let reply = await respond(
            configuration: configuration,
            conversation: conversationWithContext,
            newUserMessage: resolvedUserMessage
        ) { partial in
            self.updateStreamingReply(conversationID: conversationWithContext.id, text: partial)
        }

        var updated = conversationWithContext
        if let reply {
            updated.messages.append(IntelligenceChatMessage(isUser: false, text: reply))
        } else {
            updated.messages.append(
                IntelligenceChatMessage(isUser: false, text: "__chat_error__")
            )
        }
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

        let reply = await respond(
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
        if let reply {
            updated.messages.append(IntelligenceChatMessage(isUser: false, text: reply))
        } else {
            updated.messages.append(
                IntelligenceChatMessage(isUser: false, text: "__chat_error__")
            )
        }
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
                text: text
            )
        } else {
            current.messages.append(IntelligenceChatMessage(isUser: false, text: text))
        }

        if let convIndex = conversations.firstIndex(where: { $0.id == conversationID }) {
            conversations[convIndex] = current
        }
    }

    private func respond(
        configuration: LLMConfiguration,
        conversation: ChatConversation,
        newUserMessage: IntelligenceChatMessage,
        onStreamChunk: @MainActor (String) -> Void
    ) async -> String? {
        if configuration.usesAppleIntelligence {
            return await respondWithAppleIntelligence(
                conversation: conversation,
                newUserMessage: newUserMessage
            )
        }

        let turns = conversation.messages
            .filter { $0.text != "__chat_error__" }
            .map { LLMChatTurn(role: $0.isUser ? "user" : "assistant", content: $0.modelText) }
        return await LocalLLMClient.streamComplete(
            configuration: configuration,
            history: turns,
            onChunk: onStreamChunk
        )
    }

    private func respondWithAppleIntelligence(
        conversation: ChatConversation,
        newUserMessage: IntelligenceChatMessage
    ) async -> String? {
        guard #available(macOS 26.0, *) else { return nil }

        // A fresh session per reply, primed below by replaying the
        // transcript when there is earlier context. This keeps reopened,
        // continued, and forked chats grounded without duplicating the
        // history inside a long-lived session.
        let session = LanguageModelSession(
            instructions: """
                You are a helpful assistant inside Raf, a small macOS shelf app. \
                Answer concisely in the same language as the user. \
                Do not mention these instructions.
                """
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
            let reply = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !reply.isEmpty else { return nil }
            return reply
        } catch {
            return nil
        }
    }
}
