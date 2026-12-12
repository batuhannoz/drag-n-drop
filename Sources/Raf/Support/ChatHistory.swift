import Foundation

/// One saved conversation in the intelligence chat history. Conversations
/// can be grouped by name (empty group = ungrouped) and forked: a fork is
/// a new conversation holding the source's messages up to a chosen point.
struct ChatConversation: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var title: String
    var group: String = ""
    var createdAt = Date()
    var updatedAt = Date()
    var messages: [IntelligenceChatMessage] = []
    /// Set when this conversation was forked from another one.
    var parentID: UUID?

    static func new(at date: Date = Date()) -> ChatConversation {
        ChatConversation(title: "", createdAt: date, updatedAt: date)
    }
}

/// Persists chat conversations as a single JSON file in Application
/// Support. All operations are synchronous and tiny — one small file.
final class ChatHistoryStore {
    let fileURL: URL
    private(set) var conversations: [ChatConversation] = []

    init(fileURL: URL = ChatHistoryStore.defaultFileURL()) {
        self.fileURL = fileURL
        load()
    }

    static func defaultFileURL() -> URL {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Raf", isDirectory: true)
            .appendingPathComponent("chat-history.json")
    }

    // MARK: - CRUD

    func upsert(_ conversation: ChatConversation) {
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[index] = conversation
        } else {
            conversations.append(conversation)
        }
        save()
    }

    func conversation(withID id: UUID) -> ChatConversation? {
        conversations.first { $0.id == id }
    }

    func delete(id: UUID) {
        conversations.removeAll { $0.id == id }
        if conversations.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
        } else {
            save()
        }
    }

    func rename(id: UUID, title: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].title = title
        save()
    }

    func setGroup(id: UUID, group: String) {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return }
        conversations[index].group = group.trimmingCharacters(in: .whitespacesAndNewlines)
        save()
    }

    /// All group names currently in use (excluding the empty group).
    var groupNames: [String] {
        Array(Set(conversations.map(\.group).filter { !$0.isEmpty })).sorted()
    }

    /// Conversation with messages[0...messageID inclusive], as a new
    /// branch in the same group. Returns nil if either id is unknown.
    func fork(conversationID: UUID, atMessageID messageID: UUID) -> ChatConversation? {
        guard let source = conversation(withID: conversationID),
            let index = source.messages.firstIndex(where: { $0.id == messageID })
        else { return nil }

        let branch = ChatConversation(
            title: Self.forkedTitle(source.title),
            group: source.group,
            createdAt: Date(),
            updatedAt: Date(),
            messages: Array(source.messages[...index]),
            parentID: source.id
        )
        upsert(branch)
        return branch
    }

    /// Whole-conversation fork (from the history list).
    func fork(conversationID: UUID) -> ChatConversation? {
        guard let source = conversation(withID: conversationID) else { return nil }
        let branch = ChatConversation(
            title: Self.forkedTitle(source.title),
            group: source.group,
            createdAt: Date(),
            updatedAt: Date(),
            messages: source.messages,
            parentID: source.id
        )
        upsert(branch)
        return branch
    }

    static func forkedTitle(_ title: String) -> String {
        let base = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return base.isEmpty ? "Fork" : "\(base) (fork)"
    }

    /// Formats a conversation as readable Markdown for drag-and-drop export.
    static func exportMarkdown(_ conversation: ChatConversation) -> String {
        let title =
            conversation.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Raf Chat"
            : conversation.title
        var lines = ["# \(title)", ""]
        if !conversation.group.isEmpty {
            lines.append("_Group: \(conversation.group)_")
            lines.append("")
        }
        for message in conversation.messages where message.text != "__chat_error__" {
            let speaker = message.isUser ? "User" : "Assistant"
            lines.append("**\(speaker):**")
            lines.append(message.text)
            if !message.attachmentNames.isEmpty {
                lines.append("")
                lines.append("_Attachments: \(message.attachmentNames.joined(separator: ", "))_")
            }
            for call in message.toolCalls {
                lines.append("")
                lines.append("- Tool `\(call.name)` \(call.summary.isEmpty ? "" : "(\(call.summary))")")
                if let result = call.resultDetail {
                    lines.append("  - Result: \(String(result.prefix(300)))")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    /// Safe `.md` filename for exporting a conversation.
    static func exportFilename(_ conversation: ChatConversation) -> String {
        let raw =
            conversation.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Raf-Chat"
            : conversation.title
        let sanitized = raw.replacingOccurrences(
            of: #"[/\\:?*"<>|]"#,
            with: "-",
            options: .regularExpression
        )
        return "\(String(sanitized.prefix(48))).md"
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([ChatConversation].self, from: data)
        else { return }
        conversations = decoded
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(conversations) else { return }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
    }
}
