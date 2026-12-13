import AppKit
import Foundation
import UserNotifications

/// Tools that let the chat model inspect and act on this Mac itself:
/// system/disk/battery/network info, installed apps, running
/// processes, Spotlight search, calendar and reminders, the
/// clipboard, plus small user-initiated actions (open an app or URL,
/// reveal a file in Finder, move something to the Trash, schedule a
/// notification). Folder research lives in `ChatFolderTools`; both
/// sets are advertised together and recorded the same way.
enum ChatComputerTools {
    static let toolNames = [
        "system_info",
        "disk_usage",
        "list_applications",
        "running_processes",
        "battery_info",
        "network_info",
        "spotlight_search",
        "calendar_events",
        "create_calendar_event",
        "reminders_list",
        "create_reminder",
        "complete_reminder",
        "delete_reminder",
        "clipboard_read",
        "set_clipboard",
        "open_application",
        "open_url",
        "reveal_in_finder",
        "move_to_trash",
        "schedule_notification",
    ]

    static func definitions(enabledTools: Set<String> = Set(toolNames)) -> [[String: Any]] {
        let allSchemas = schemas()
        return toolNames.filter(enabledTools.contains).map { name in
            [
                "type": "function",
                "function": [
                    "name": name,
                    "description": descriptions[name] ?? "",
                    "parameters": allSchemas[name] ?? [:],
                ] as [String: Any],
            ]
        }
    }

    // Descriptions are written as direct instructions to the model:
    // action tools say CALL THIS when…, because a model that is only
    // told a tool "shows" something may describe the action in plain
    // text instead of actually invoking it (the original failure:
    // promising "I'll remind you in 2 minutes" with no tool call).
    static let descriptions: [String: String] = [
        "system_info":
            "Show basic information about this Mac: macOS version, chip/architecture, CPU cores, memory, model, current user, uptime, and the current date/time. CALL THIS for questions about this Mac or the current time instead of guessing.",
        "disk_usage":
            "Show every mounted volume with its free and total space. CALL THIS when the user asks how much disk space is free.",
        "list_applications":
            "List applications installed on this Mac. Pass a query to filter by name. CALL THIS when the user asks whether an app is installed or what apps exist.",
        "running_processes":
            "List running processes sorted by CPU usage (name, pid, CPU %, memory %). CALL THIS when the user asks what is running or why the Mac is slow.",
        "battery_info":
            "Show battery status: percentage, charging state, power source, and cycle count. CALL THIS for battery questions.",
        "network_info":
            "Show network status: default interface, IPv4 addresses, and the connected Wi-Fi network name when available. CALL THIS for network/Wi-Fi questions.",
        "spotlight_search":
            "Search the whole Mac with Spotlight (file names and contents) and return matching paths. CALL THIS when the user asks to find a file anywhere on the Mac.",
        "calendar_events":
            "List upcoming calendar events for the next N days (default 7). CALL THIS when the user asks about their schedule, today's/tomorrow's events, or meetings.",
        "create_calendar_event":
            "CRITICAL — CALL THIS TOOL immediately when the user asks to create/add/schedule a calendar event or meeting (e.g. 'add a meeting tomorrow at 10', 'yarın saat 10'da toplantı ekle'). NEVER say the event was added in plain text without calling this tool first. Always pass title and start_at. start_at (and optional end_at) are ISO 8601 dates: '2026-12-13T14:30:00' in local time, or with Z/offset. Compute absolute times from the current date/time in the context. Example: user says 'bugün 15:00'te dişçi randevusu ekle' → title='Dişçi randevusu', start_at=<today>T15:00:00.",
        "reminders_list":
            "List incomplete reminders with their due dates and identifiers ([id: …]). CALL THIS when the user asks what reminders they have, or before complete_reminder/delete_reminder when you don't already know the identifier.",
        "create_reminder":
            "CRITICAL — CALL THIS TOOL immediately when the user asks to be reminded about something (e.g. 'remind me in 2 minutes', '2 dakika sonra hatırlat', 'yarın sabah 9'da ara diye hatırlat'). NEVER promise a reminder in plain text ('Sizi 2 dakika sonra hatırlatacağım') without calling this tool first — plain text creates nothing. Creates a real reminder in the Reminders app. Always pass title, plus exactly one timing: in_minutes or in_seconds for relative times ('in 2 minutes' → in_minutes=2; 'in 90 seconds' → in_seconds=90), or due_at ISO 8601 for absolute times ('tomorrow at 9:00' → due_at=<tomorrow>T09:00:00, computed from the current date/time in the context). Examples: '2 dk sonra toplantıyı hatırlat' → title='Toplantı', in_minutes=2. 'remind me to call mom tomorrow at 9am' → title='Call mom', due_at=<tomorrow>T09:00:00. Only confirm the reminder to the user AFTER this tool succeeds.",
        "complete_reminder":
            "CALL THIS when the user asks to mark a reminder done/completed (e.g. 'mark X as done', 'X hatırlatıcısını tamamlandı işaretle'). Prefer the identifier from reminders_list when known; otherwise pass title_query with the reminder's title (or a distinctive part of it). NEVER claim a reminder was completed in plain text without calling this tool.",
        "delete_reminder":
            "CALL THIS when the user asks to delete/remove a reminder (e.g. 'delete the X reminder', 'X hatırlatıcısını sil'). Prefer the identifier from reminders_list when known; otherwise pass title_query with the reminder's title (or a distinctive part of it). NEVER claim a reminder was deleted in plain text without calling this tool.",
        "clipboard_read":
            "Read the current clipboard contents (text or file paths). CALL THIS when the user asks what is on the clipboard or to work with copied content.",
        "set_clipboard":
            "Replace the clipboard contents with the given text. CALL THIS when the user asks you to copy something for them (e.g. 'copy this text', 'bu metni kopyala') — then confirm only after it succeeds.",
        "open_application":
            "Open a Mac application by name (e.g. \"Calculator\", \"Safari\") or bundle identifier. CALL THIS whenever the user asks you to open/launch an app; never claim you opened it without calling this.",
        "open_url":
            "Open a URL in the default browser/app (http, https, mailto, or file URLs). CALL THIS whenever the user asks you to open a link/website/address; never claim you opened it without calling this.",
        "reveal_in_finder":
            "Reveal a file or folder in Finder (selects it in its containing folder). Path may start with ~. CALL THIS when the user asks to show/locate a file in Finder.",
        "move_to_trash":
            "Move a file or folder to the Trash. It stays recoverable from Trash. Path may start with ~. CALL THIS when the user explicitly asks to delete/trash a file; never claim you deleted it without calling this.",
        "schedule_notification":
            "CRITICAL — CALL THIS TOOL when the user wants a timed alert/notification that pops up on this Mac (e.g. 'notify me in 5 minutes', '5 dakika sonra bildir'). Pass title plus a timing: in_minutes/in_seconds for relative times, or due_at ISO 8601 for an absolute time. For a reminder saved in the Reminders app instead, use create_reminder. NEVER promise a notification in plain text without calling this tool first.",
    ]

    private static func schemas() -> [String: [String: Any]] {
        [
            "system_info": objectSchema(properties: [:], required: []),
            "disk_usage": objectSchema(properties: [:], required: []),
            "list_applications": objectSchema(
                properties: ["query": "Optional case-insensitive text to filter application names"], required: []),
            "running_processes": objectSchema(
                properties: ["limit": "How many processes to return (default 20, max 50)"], required: []),
            "battery_info": objectSchema(properties: [:], required: []),
            "network_info": objectSchema(properties: [:], required: []),
            "spotlight_search": objectSchema(
                properties: [
                    "query": "Spotlight search text (matches file names and contents)",
                    "limit": "Maximum results to return (default 30, max 100)",
                ], required: ["query"]),
            "calendar_events": objectSchema(
                properties: ["days": "How many days ahead to look (default 7, max 31)"], required: []),
            "create_calendar_event": objectSchema(
                properties: [
                    "title": "Event title",
                    "start_at": "Start date/time, ISO 8601: '2026-12-13T14:30:00' local time, or with Z/offset",
                    "end_at": "End date/time, ISO 8601 same format (default: one hour after start)",
                    "location": "Optional event location",
                    "notes": "Optional notes",
                ], required: ["title", "start_at"]),
            "reminders_list": objectSchema(properties: [:], required: []),
            "create_reminder": objectSchema(
                properties: [
                    "title": "Reminder text (what to remind about)",
                    "notes": "Optional extra details",
                    "in_minutes": "Minutes from now (relative timing, e.g. 2 for 'in 2 minutes')",
                    "in_seconds": "Seconds from now (relative timing, preferred under 1 minute)",
                    "due_at": "Absolute due date/time, ISO 8601: '2026-12-13T14:30:00' local time, or with Z/offset",
                ], required: ["title"]),
            "complete_reminder": objectSchema(
                properties: [
                    "identifier": "Reminder identifier from reminders_list ([id: …]) — preferred when known",
                    "title_query":
                        "Title (or distinctive part of it) of the reminder to complete; used when no identifier is known",
                ], required: []),
            "delete_reminder": objectSchema(
                properties: [
                    "identifier": "Reminder identifier from reminders_list ([id: …]) — preferred when known",
                    "title_query":
                        "Title (or distinctive part of it) of the reminder to delete; used when no identifier is known",
                ], required: []),
            "clipboard_read": objectSchema(properties: [:], required: []),
            "set_clipboard": objectSchema(
                properties: ["text": "The text to put on the clipboard"], required: ["text"]),
            "open_application": objectSchema(
                properties: ["name": "Application name or bundle identifier"], required: ["name"]),
            "open_url": objectSchema(
                properties: ["url": "The URL to open"], required: ["url"]),
            "reveal_in_finder": objectSchema(
                properties: ["path": "File or folder path (absolute or starting with ~)"], required: ["path"]),
            "move_to_trash": objectSchema(
                properties: ["path": "File or folder path to move to Trash (absolute or starting with ~)"],
                required: ["path"]),
            "schedule_notification": objectSchema(
                properties: [
                    "title": "Notification title",
                    "body": "Notification body text",
                    "in_minutes": "Minutes from now to show the notification",
                    "in_seconds": "Seconds from now (preferred under 1 minute)",
                    "due_at":
                        "Absolute date/time, ISO 8601: '2026-12-13T14:30:00' local time, or with Z/offset; provide this instead of in_minutes/in_seconds for clock times",
                ], required: ["title"]),
        ]
    }

    private static func objectSchema(properties: [String: String], required: [String]) -> [String: Any] {
        var props: [String: Any] = [:]
        for (key, help) in properties {
            let type =
                (key == "limit" || key == "days" || key == "in_minutes" || key == "in_seconds")
                ? "integer" : "string"
            props[key] = ["type": type, "description": help] as [String: Any]
        }
        return ["type": "object", "properties": props, "required": required]
    }

    // MARK: - Execution

    static func execute(
        name: String,
        argumentsJSON: String,
        enabledTools: Set<String>? = nil
    ) async -> (result: String, isError: Bool) {
        // Mirrors the check in ChatFolderTools.execute: tools the
        // user disabled in Settings are not offered to the model and
        // must not run if called anyway. nil = everything enabled
        // (direct/legacy callers, tests).
        if let enabledTools, toolNames.contains(name), !enabledTools.contains(name) {
            return (
                "Tool '\(name)' is disabled in Raf Settings → Intelligence → Chat tools. Do not retry it; answer without it or use another enabled tool.",
                true
            )
        }

        let arguments = parseArguments(argumentsJSON)

        switch name {
        case "system_info":
            return run { try systemInfo() }
        case "disk_usage":
            return run { try diskUsage() }
        case "list_applications":
            return run { try listApplications(query: stringArg("query", in: arguments)) }
        case "running_processes":
            return run { try runningProcesses(limit: intArg("limit", in: arguments)) }
        case "battery_info":
            return run { try batteryInfo() }
        case "network_info":
            return run { try networkInfo() }
        case "spotlight_search":
            return run {
                try spotlightSearch(
                    query: try requiredStringArg("query", in: arguments),
                    limit: intArg("limit", in: arguments))
            }
        case "calendar_events":
            return await runAsync { try await calendarEvents(days: intArg("days", in: arguments)) }
        case "create_calendar_event":
            return await runAsync {
                try await createCalendarEvent(
                    title: try requiredStringArg("title", in: arguments),
                    startAt: try requiredStringArg("start_at", in: arguments),
                    endAt: stringArg("end_at", in: arguments),
                    location: stringArg("location", in: arguments),
                    notes: stringArg("notes", in: arguments))
            }
        case "reminders_list":
            return await runAsync { try await remindersList() }
        case "create_reminder":
            return await runAsync {
                try await createReminder(
                    title: try requiredStringArg("title", in: arguments),
                    notes: stringArg("notes", in: arguments),
                    inMinutes: intArg("in_minutes", in: arguments),
                    inSeconds: intArg("in_seconds", in: arguments),
                    dueAt: stringArg("due_at", in: arguments))
            }
        case "complete_reminder":
            return await runAsync {
                try await completeReminder(
                    identifier: stringArg("identifier", in: arguments),
                    titleQuery: stringArg("title_query", in: arguments))
            }
        case "delete_reminder":
            return await runAsync {
                try await deleteReminder(
                    identifier: stringArg("identifier", in: arguments),
                    titleQuery: stringArg("title_query", in: arguments))
            }
        case "clipboard_read":
            return run { clipboardRead() }
        case "set_clipboard":
            return run { try setClipboard(text: try requiredStringArg("text", in: arguments)) }
        case "open_application":
            return run { try openApplication(name: try requiredStringArg("name", in: arguments)) }
        case "open_url":
            return run { try openURL(try requiredStringArg("url", in: arguments)) }
        case "reveal_in_finder":
            return run { try revealInFinder(pathArg: try requiredStringArg("path", in: arguments)) }
        case "move_to_trash":
            return run { try moveToTrash(pathArg: try requiredStringArg("path", in: arguments)) }
        case "schedule_notification":
            return await runAsync {
                try await scheduleNotification(
                    title: try requiredStringArg("title", in: arguments),
                    body: stringArg("body", in: arguments),
                    inMinutes: intArg("in_minutes", in: arguments),
                    inSeconds: intArg("in_seconds", in: arguments),
                    dueAt: stringArg("due_at", in: arguments))
            }
        default:
            return ("Unknown tool '\(name)'.", true)
        }
    }

    private static func run(_ body: () throws -> String) -> (result: String, isError: Bool) {
        do {
            return (ChatFolderTools.truncate(try body()), false)
        } catch {
            return (error.localizedDescription, true)
        }
    }

    private static func runAsync(
        _ body: () async throws -> String
    ) async -> (result: String, isError: Bool) {
        do {
            return (ChatFolderTools.truncate(try await body()), false)
        } catch {
            return (error.localizedDescription, true)
        }
    }

    struct ToolError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func fail(_ message: String) -> ToolError { ToolError(message: message) }

    static func parseArguments(_ json: String) -> [String: Any] {
        guard let data = json.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    static func stringArg(_ key: String, in arguments: [String: Any]) -> String {
        (arguments[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func requiredStringArg(_ key: String, in arguments: [String: Any]) throws -> String {
        let value = stringArg(key, in: arguments)
        guard !value.isEmpty else {
            throw fail("Missing required '\(key)' argument.")
        }
        return value
    }

    static func intArg(_ key: String, in arguments: [String: Any]) -> Int? {
        if let number = arguments[key] as? NSNumber { return number.intValue }
        if let string = arguments[key] as? String { return Int(string) }
        return nil
    }

    /// JSON-serializes arguments for the shared executor (Apple tools).
    static func argumentsJSON(_ arguments: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: arguments),
            let json = String(data: data, encoding: .utf8)
        else { return "{}" }
        return json
    }

    /// Runs a short system command and returns its combined output.
    static func runProcess(_ executable: String, _ arguments: [String], timeout: TimeInterval = 15) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        let killer = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

        do {
            try process.run()
        } catch {
            killer.cancel()
            return ""
        }
        process.waitUntilExit()
        killer.cancel()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func resolvedPath(_ pathArg: String) -> String {
        let expanded = (pathArg as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return expanded }
        return (NSHomeDirectory() as NSString).appendingPathComponent(expanded)
    }

    // MARK: - System / disk

    private static func systemInfo() throws -> String {
        let info = ProcessInfo.processInfo
        let version = info.operatingSystemVersion

        var machine = utsname()
        uname(&machine)
        let arch = withUnsafeBytes(of: &machine.machine) { bytes in
            String(cString: bytes.bindMemory(to: CChar.self).baseAddress!)
        }

        var model = runProcess("/usr/sbin/sysctl", ["-n", "hw.model"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if model.isEmpty { model = Host.current().localizedName ?? "unknown" }

        let memoryGB = Double(info.physicalMemory) / 1_000_000_000
        let uptime = formatUptime(info.systemUptime)

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .full
        dateFormatter.timeStyle = .short

        return """
            macOS: \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)
            Model: \(model)
            Architecture: \(arch) (\(info.processorCount) logical cores)
            Memory: \(String(format: "%.1f", memoryGB)) GB
            User: \(NSUserName())
            Host name: \(Host.current().localizedName ?? "-")
            Uptime: \(uptime)
            Now: \(dateFormatter.string(from: Date())) (\(TimeZone.current.identifier))
            Locale: \(Locale.current.identifier)
            """
    }

    private static func formatUptime(_ interval: TimeInterval) -> String {
        let totalMinutes = Int(interval) / 60
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 { return "\(days)d \(hours)h \(minutes)m" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    private static func diskUsage() throws -> String {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeTotalCapacityKey, .volumeAvailableCapacityKey]
        let volumes =
            FileManager.default.mountedVolumeURLs(
                includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []

        var lines: [String] = []
        var seen = Set<String>()
        for url in volumes {
            guard seen.insert(url.path).inserted,
                let values = try? url.resourceValues(forKeys: Set(keys)),
                let total = values.volumeTotalCapacity,
                let available = values.volumeAvailableCapacity
            else { continue }
            let name = values.volumeName ?? url.lastPathComponent
            lines.append(
                "\(name) (\(url.path)): \(gbString(available)) free of \(gbString(total))")
        }
        guard !lines.isEmpty else { throw fail("No volumes found.") }
        return lines.sorted().joined(separator: "\n")
    }

    private static func gbString(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    // MARK: - Clipboard

    private static func clipboardRead() -> String {
        let pasteboard = NSPasteboard.general
        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            return String(text.prefix(4_000))
        }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty {
            return "Clipboard files:\n" + urls.map { "  \($0.path)" }.joined(separator: "\n")
        }
        let types = pasteboard.types?.map(\.rawValue).joined(separator: ", ") ?? "none"
        return "Clipboard has no readable text or files. Types: \(types)"
    }

    private static func setClipboard(text: String) throws -> String {
        let trimmed = text
        guard !trimmed.isEmpty else { throw fail("Missing required 'text' argument.") }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(trimmed, forType: .string)
        return "Copied \(trimmed.count) characters to the clipboard."
    }

    // MARK: - Open / reveal / trash

    private static func openApplication(name: String) throws -> String {
        var url: URL?
        if name.contains("."), !name.contains(" ") {
            url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name)
        }
        if url == nil {
            url = applicationURL(named: name)
        }
        guard let url else {
            throw fail("No application named '\(name)' was found on this Mac.")
        }
        NSWorkspace.shared.openApplication(
            at: url, configuration: NSWorkspace.OpenConfiguration()
        ) { _, _ in }
        return "Opening \((url.lastPathComponent as NSString).deletingPathExtension)…"
    }

    private static func openURL(_ urlString: String) throws -> String {
        guard let url = URL(string: urlString),
            let scheme = url.scheme?.lowercased(),
            ["http", "https", "mailto", "tel", "file"].contains(scheme)
        else {
            throw fail("'\(urlString)' is not a valid http/https/mailto/file URL.")
        }
        guard NSWorkspace.shared.open(url) else {
            throw fail("Couldn't open \(urlString).")
        }
        return "Opened \(urlString)."
    }

    private static func revealInFinder(pathArg: String) throws -> String {
        let path = resolvedPath(pathArg)
        guard FileManager.default.fileExists(atPath: path) else {
            throw fail("No such file or folder: \(pathArg)")
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        return "Revealed \(path) in Finder."
    }

    private static func moveToTrash(pathArg: String) throws -> String {
        let path = resolvedPath(pathArg)
        guard path != "/" else { throw fail("Refusing to trash the root volume.") }
        guard FileManager.default.fileExists(atPath: path) else {
            throw fail("No such file or folder: \(pathArg)")
        }
        var resulting: NSURL?
        do {
            try FileManager.default.trashItem(
                at: URL(fileURLWithPath: path), resultingItemURL: &resulting)
        } catch {
            throw fail("Couldn't move '\(pathArg)' to the Trash: \(error.localizedDescription)")
        }
        return "Moved to Trash: \(resulting?.path ?? path)"
    }

    // MARK: - Notifications

    private static func scheduleNotification(
        title: String,
        body: String,
        inMinutes: Int?,
        inSeconds: Int?,
        dueAt: String
    ) async throws -> String {
        let due = try resolveDueDate(inMinutes: inMinutes, inSeconds: inSeconds, dueAt: dueAt)
        guard due > Date() else {
            throw fail(
                "That time is already in the past. Use a future time (relative in_minutes/in_seconds from now, or a future clock time)."
            )
        }
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .sound])
        guard granted else {
            throw fail("Notification permission is denied. Enable it in System Settings → Notifications → Raf.")
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let interval = max(1, due.timeIntervalSinceNow)
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
        )
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            center.add(request) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM HH:mm:ss"
        let seconds = Int(interval.rounded())
        return
            "Notification '\(title)' scheduled for \(formatter.string(from: due)) (in \(seconds) second(s)). Tell the user it is set."
    }
}
