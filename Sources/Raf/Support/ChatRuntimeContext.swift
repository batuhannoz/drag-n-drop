import Foundation

/// Runtime facts every chat reply starts with, so the model never has
/// to guess the date, its host, or what territory it may inspect.
/// Standard system-prompt practice for agents: pin "now" (and the
/// host/locale) explicitly, list the attached folders/files by their
/// absolute paths, and state the working rules for tools and
/// attachments once, centrally, for both backends.
enum ChatRuntimeContext {
    /// Short block of known facts, dated at the moment of the request.
    static func block(now: Date = Date(), attachedFolders: [String] = [], attachedFiles: [String] = []) -> String {
        let dayFormatter = DateFormatter()
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd (EEEE)"
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale(identifier: "en_US_POSIX")
        timeFormatter.dateFormat = "HH:mm:ss"
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]

        let version = ProcessInfo.processInfo.operatingSystemVersion
        let memoryGB = Double(ProcessInfo.processInfo.physicalMemory) / 1_000_000_000

        var lines = [
            "Current date/time: \(dayFormatter.string(from: now)) \(timeFormatter.string(from: now)) \(TimeZone.current.identifier) (ISO 8601: \(iso.string(from: now)))",
            "Host: macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion), \(ProcessInfo.processInfo.processorCount) CPU cores, \(String(format: "%.1f", memoryGB)) GB RAM, user \(NSUserName()), locale \(Locale.current.identifier)",
            "Home directory: \(NSHomeDirectory())",
        ]
        if attachedFolders.isEmpty {
            lines.append(
                "Attached folders: none. Standard home folders (Desktop, Documents, Downloads, Pictures, Movies, Music, Applications) are reachable by plain name without an attachment."
            )
        } else {
            lines.append("Attached folders (tool territory): \(attachedFolders.joined(separator: ", "))")
        }
        if !attachedFiles.isEmpty {
            lines.append(
                "Attached files already provided in the conversation: \(attachedFiles.joined(separator: ", "))")
        }
        return lines.joined(separator: "\n")
    }

    /// Working rules shared by both chat backends.
    static let agentGuidance = """
        How to work:
        - Files and folders attached by the user in this conversation are already provided to you (their absolute paths are listed in the context above and in the user messages). Never ask the user where an attached file is, never ask them to describe or re-attach it, and never claim you cannot see an attached file.
        - If the user asks about an image (photo, screenshot, picture), answer from the image analysis included with the message — OCR text, colors, labels, barcodes — and from the image itself when you can see it. Call analyze_image or read_file with the attached file's exact absolute path (a bare attached filename also works) when you need more detail. OCR is machine-read and can misread small text or numbers; mention that only when it matters.
        - Use tools for facts about this Mac, its files, and the current time instead of guessing. Chain tool calls: read a result, then act on it. If a tool call fails, retry once with a corrected path (absolute path, bare attached filename, or a plain home-folder name like Desktop) or by listing the parent folder — do not give up after a single failed lookup.
        - CRITICAL — act, don't narrate: never claim in plain text that you set/scheduled/created/opened/copied/completed/deleted something unless a tool call for it succeeded in this turn. A promise like "I'll remind you in 2 minutes" without calling create_reminder does nothing at all. Call the matching tool first (create_reminder, create_calendar_event, schedule_notification, open_application, set_clipboard, complete_reminder, delete_reminder, …), then confirm based on its result. If the call fails, say so honestly instead of claiming success.
        - Times: for relative times pass in_minutes/in_seconds to create_reminder/schedule_notification ("in 2 minutes" → in_minutes=2, "30 saniye sonra" → in_seconds=30). For clock times ("tomorrow at 9", "yarın 09:00") compute an ISO 8601 due_at/start_at from the current date/time pinned above and pass that. Example: "2 dk sonra toplantıyı hatırlat" → create_reminder(title="Toplantı", in_minutes=2).
        - When a question is ambiguous, say what you found and what you assumed rather than asking where things are.
        """
}
