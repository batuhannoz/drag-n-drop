import Foundation

/// Fits a chat turn into Apple's on-device model, whose context window
/// is small (4096 tokens on macOS 27): advertising every chat tool
/// alone overflows it, so each message only gets the tools it is
/// likely to need, and history and attachments are trimmed.
enum AppleChatPlan {
    static let maximumTools = 7
    static let maximumToolResultCharacters = 2_000
    static let maximumHistoryCharacters = 2_000
    static let maximumMessageCharacters = 3_500

    /// English and Turkish word stems (diacritics removed) per tool group.
    /// Stems of three letters or fewer must match a whole word.
    private static let groups: [(stems: [String], tools: [String])] = [
        (["remind", "hatirlat", "animsat"],
         ["create_reminder", "reminders_list", "complete_reminder", "delete_reminder"]),
        (["calendar", "takvim", "event", "etkinlik", "meeting", "toplanti", "randevu"],
         ["calendar_events", "create_calendar_event"]),
        (["timer", "alarm", "notify", "notification", "bildirim", "zamanlayici"],
         ["schedule_notification"]),
        (["battery", "pil", "pili", "pilim", "pilin", "sarj", "charge"], ["battery_info"]),
        (["disk", "storage", "depolama"], ["disk_usage"]),
        (["network", "wifi", "wi-fi", "internet", "ip", "ag"], ["network_info"]),
        (["mac", "ram", "cpu", "islemci", "system", "sistem", "surum", "version"], ["system_info"]),
        (["app", "apps", "application", "uygulama", "open", "launch", "ac"],
         ["open_application", "list_applications"]),
        (["process", "surec", "running", "calisan"], ["running_processes"]),
        (["clipboard", "pano", "copy", "kopyala"], ["clipboard_read", "set_clipboard"]),
        (["http", "https", "url", "site", "website", "www"], ["open_url"]),
        (["file", "folder", "dosya", "klasor", "desktop", "masaust", "download", "indiril",
          "document", "belge", "pdf", "directory"],
         ["list_directory", "read_file", "search_files", "file_info"]),
        (["search", "grep", "icinde", "contain"], ["search_content"]),
        (["image", "photo", "picture", "screenshot", "resim", "foto", "gorsel"], ["analyze_image"]),
        (["where", "find", "nerede", "bul"], ["spotlight_search"]),
        (["reveal", "finder", "goster"], ["reveal_in_finder"]),
        (["trash", "delete", "cop", "sil"], ["move_to_trash"]),
    ]

    static func words(in text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "ı", with: "i")
            .split { !$0.isLetter && !$0.isNumber && $0 != "-" }
            .map(String.init)
    }

    /// The enabled tools worth advertising for `message`, at most
    /// `maximumTools`. Plain conversation gets none.
    static func tools(for message: String, hasFolders: Bool, enabled: Set<String>) -> Set<String> {
        let words = words(in: message)
        var picked: [String] = []
        func add(_ names: [String]) {
            for name in names where enabled.contains(name) && !picked.contains(name) {
                picked.append(name)
            }
        }
        for group in groups
        where group.stems.contains(where: { stem in
            words.contains { stem.count <= 3 ? $0 == stem : $0.hasPrefix(stem) }
        }) {
            add(group.tools)
        }
        if hasFolders { add(["list_directory", "read_file", "search_files"]) }
        return Set(picked.prefix(maximumTools))
    }

    static func clipped(_ text: String, to limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit)) + "\n…[truncated]"
    }

    /// The newest earlier turns that fit, followed by the new message.
    static func prompt(earlier: [(isUser: Bool, text: String)], message: String, historyLimit: Int) -> String {
        var history: [String] = []
        var used = 0
        for turn in earlier.reversed() {
            let line = "\(turn.isUser ? "User" : "Assistant"): \(clipped(turn.text, to: 600))"
            guard used + line.count <= historyLimit else { break }
            used += line.count
            history.insert(line, at: 0)
        }
        let latest = clipped(message, to: maximumMessageCharacters)
        guard !history.isEmpty else { return latest }
        return """
            Earlier in this chat, for reference only:
            \(history.joined(separator: "\n"))

            Answer only this new message:
            \(latest)
            """
    }
}
