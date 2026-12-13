import EventKit
import Foundation

/// The shell- and EventKit-backed computer tools (see the core set in
/// `ChatComputerTools.swift`).
extension ChatComputerTools {
    // MARK: - Applications

    /// Finds an installed app bundle by (case-insensitive) name in the
    /// standard application folders.
    static func applicationURL(named name: String) -> URL? {
        let wanted = name.lowercased()
        for root in applicationRoots() {
            for url in appBundles(in: root) {
                let base = (url.lastPathComponent as NSString).deletingPathExtension.lowercased()
                if base == wanted { return url }
            }
        }
        return nil
    }

    private static func applicationRoots() -> [URL] {
        [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
        ]
    }

    /// `.app` bundles directly in `directory` and one level below it
    /// (e.g. /Applications/Utilities).
    private static func appBundles(in directory: URL) -> [URL] {
        let manager = FileManager.default
        guard
            let entries = try? manager.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isDirectoryKey])
        else { return [] }

        var bundles: [URL] = []
        for entry in entries {
            if entry.pathExtension == "app" {
                bundles.append(entry)
            } else if (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                if let children = try? manager.contentsOfDirectory(
                    at: entry, includingPropertiesForKeys: nil)
                {
                    bundles.append(contentsOf: children.filter { $0.pathExtension == "app" })
                }
            }
        }
        return bundles
    }

    static func listApplications(query: String) throws -> String {
        var found: [(name: String, url: URL)] = []
        for root in applicationRoots() {
            for url in appBundles(in: root) {
                let name = (url.lastPathComponent as NSString).deletingPathExtension
                if query.isEmpty || name.localizedCaseInsensitiveContains(query) {
                    found.append((name, url))
                }
            }
        }
        found.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        guard !found.isEmpty else {
            return query.isEmpty
                ? "No applications found."
                : "No application matching '\(query)' was found."
        }

        let cap = 100
        var lines = found.prefix(cap).map { entry in
            var line = "  \(entry.name)"
            if !query.isEmpty,
                let version = appVersion(at: entry.url)
            {
                line += " — v\(version)"
            }
            line += " — \(entry.url.path)"
            return line
        }
        if found.count > cap {
            lines.append("  …and \(found.count - cap) more (narrow the query to see fewer)")
        }
        let header =
            query.isEmpty
            ? "Installed applications (\(found.count)):"
            : "Applications matching '\(query)' (\(found.count)):"
        return header + "\n" + lines.joined(separator: "\n")
    }

    private static func appVersion(at bundleURL: URL) -> String? {
        let plist = bundleURL.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist) as? [String: Any] else { return nil }
        return info["CFBundleShortVersionString"] as? String
            ?? info["CFBundleVersion"] as? String
    }

    // MARK: - Processes

    static func runningProcesses(limit: Int?) throws -> String {
        let cap = min(max(limit ?? 20, 1), 50)
        let output = runProcess("/bin/ps", ["-axo", "pid,%cpu,%mem,comm", "-r"])
        let lines = output.split(separator: "\n", omittingEmptySubsequences: true)

        var rows: [String] = []
        for line in lines.dropFirst() {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4 else { continue }
            let name = (String(parts[3]) as NSString).lastPathComponent
            rows.append("  pid \(parts[0]) — \(name) — CPU \(parts[1])% — MEM \(parts[2])%")
            if rows.count >= cap { break }
        }
        guard !rows.isEmpty else { throw fail("Couldn't list processes.") }
        return "Top processes by CPU:\n" + rows.joined(separator: "\n")
    }

    // MARK: - Battery & network

    static func batteryInfo() throws -> String {
        let pmset = runProcess("/usr/bin/pmset", ["-g", "batt"])
        var lines = pmset.split(separator: "\n", omittingEmptySubsequences: true)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        if lines.contains(where: { $0.localizedCaseInsensitiveContains("No batteries") }) {
            return "This Mac has no battery (desktop machine)."
        }
        // Keep the status line ("Now drawing from...") and the charge line.
        lines = lines.filter {
            $0.localizedCaseInsensitiveContains("drawing from")
                || $0.contains("%")
        }

        if let cycleLine = runProcess(
            "/usr/sbin/ioreg", ["-r", "-c", "AppleSmartBattery", "-w0"]
        ).split(
            separator: "\n", omittingEmptySubsequences: true
        )
        .first(where: { $0.contains("CycleCount") }),
            let equals = cycleLine.firstIndex(of: "=")
        {
            let value = cycleLine[cycleLine.index(after: equals)...]
                .trimmingCharacters(in: .whitespaces)
            lines.append("Cycle count: \(value)")
        }

        guard !lines.isEmpty else { throw fail("Couldn't read the battery status.") }
        return lines.joined(separator: "\n")
    }

    static func networkInfo() throws -> String {
        var lines: [String] = []

        let route = runProcess("/sbin/route", ["-n", "get", "default"])
        if let ifaceLine = route.split(separator: "\n").first(where: { $0.contains("interface:") }) {
            let iface =
                ifaceLine
                .replacingOccurrences(of: "interface:", with: "")
                .trimmingCharacters(in: .whitespaces)
            lines.append("Default interface: \(iface)")
        }

        for iface in ["en0", "en1", "en2"] {
            let address = runProcess("/usr/sbin/ipconfig", ["getifaddr", iface])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !address.isEmpty {
                lines.append("\(iface): \(address)")
            }
        }

        let airport = runProcess("/usr/sbin/networksetup", ["-getairportnetwork", "en0"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let colon = airport.firstIndex(of: ":") {
            let ssid = airport[airport.index(after: colon)...]
                .trimmingCharacters(in: .whitespaces)
            if !ssid.isEmpty, ssid != "<redacted>" {
                lines.append("Wi-Fi network: \(ssid)")
            } else if !airport.localizedCaseInsensitiveContains("not associated") {
                lines.append("Wi-Fi network: (name hidden by macOS)")
            }
        }

        guard !lines.isEmpty else { throw fail("Couldn't read network information.") }
        return lines.joined(separator: "\n")
    }

    // MARK: - Spotlight

    static func spotlightSearch(query: String, limit: Int?) throws -> String {
        let cap = min(max(limit ?? 30, 1), 100)
        let output = runProcess("/usr/bin/mdfind", [query], timeout: 20)
        let paths = output.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        guard !paths.isEmpty else {
            return "No Spotlight results for '\(query)'."
        }
        var lines = paths.prefix(cap).map { "  \($0)" }
        if paths.count > cap {
            lines.append("  …and \(paths.count - cap) more results")
        }
        return "Spotlight results for '\(query)' (\(paths.count)):\n"
            + lines.joined(separator: "\n")
    }

    // MARK: - Calendar & reminders (EventKit)

    /// Parses model-supplied dates: ISO 8601 (with or without a
    /// timezone/Z, fractional seconds tolerated) or a plain local
    /// "yyyy-MM-dd HH:mm[:ss]" / "yyyy-MM-ddTHH:mm[:ss]" clock time.
    /// The system prompt pins "now" for the model, so local clock
    /// times computed from it land correctly.
    static func parseFlexibleDate(_ value: String) -> Date? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        let isoFractional = ISO8601DateFormatter()
        isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = isoFractional.date(from: text) { return date }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }

        let localFormats = [
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
        ]
        for format in localFormats {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone.current
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    /// Resolves a relative (in_minutes/in_seconds) or absolute
    /// (due_at) timing argument into a concrete date. Relative wins
    /// because it never depends on the model's clock arithmetic.
    static func resolveDueDate(inMinutes: Int?, inSeconds: Int?, dueAt: String) throws -> Date {
        if let inSeconds, inSeconds > 0 {
            return Date().addingTimeInterval(TimeInterval(inSeconds))
        }
        if let inMinutes, inMinutes > 0 {
            return Date().addingTimeInterval(TimeInterval(inMinutes * 60))
        }
        let trimmed = dueAt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            guard let date = parseFlexibleDate(trimmed) else {
                throw fail(
                    "Couldn't understand due_at '\(dueAt)'. Use ISO 8601 like '2026-12-13T14:30:00' (local time) or with a Z/offset."
                )
            }
            return date
        }
        throw fail(
            "Missing timing: provide in_minutes or in_seconds for a relative time (e.g. 'in 2 minutes' → in_minutes=2), or due_at as ISO 8601 for a clock time."
        )
    }

    private static func ensureCalendarAccess(_ store: EKEventStore) async throws {
        guard #available(macOS 14.0, *) else {
            throw fail("Calendar access requires macOS 14 or newer.")
        }
        let granted: Bool = try await withCheckedThrowingContinuation { continuation in
            store.requestFullAccessToEvents { granted, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: granted)
                }
            }
        }
        guard granted else {
            throw fail(
                "Calendar access is denied. Allow Raf in System Settings → Privacy & Security → Calendars.")
        }
    }

    private static func ensureRemindersAccess(_ store: EKEventStore) async throws {
        guard #available(macOS 14.0, *) else {
            throw fail("Reminders access requires macOS 14 or newer.")
        }
        let granted: Bool = try await withCheckedThrowingContinuation { continuation in
            store.requestFullAccessToReminders { granted, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: granted)
                }
            }
        }
        guard granted else {
            throw fail(
                "Reminders access is denied. Allow Raf in System Settings → Privacy & Security → Reminders.")
        }
    }

    static func calendarEvents(days: Int?) async throws -> String {
        let store = EKEventStore()
        try await ensureCalendarAccess(store)

        let span = min(max(days ?? 7, 1), 31)
        let start = Date()
        let end = start.addingTimeInterval(TimeInterval(span * 24 * 60 * 60))
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        guard !events.isEmpty else {
            return "No events in the next \(span) day(s)."
        }

        let cap = 50
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM HH:mm"
        var lines = events.prefix(cap).map { event -> String in
            var parts = ["  \(formatter.string(from: event.startDate))"]
            if !event.isAllDay {
                parts.append("– \(formatter.string(from: event.endDate))")
            }
            parts.append(event.title ?? "(untitled event)")
            if let location = event.location, !location.isEmpty {
                parts.append("@ \(location)")
            }
            if let calendar = event.calendar?.title {
                parts.append("[\(calendar)]")
            }
            return parts.joined(separator: " ")
        }
        if events.count > cap {
            lines.append("  …and \(events.count - cap) more events")
        }
        return "Upcoming events (\(events.count) in the next \(span) day(s)):\n"
            + lines.joined(separator: "\n")
    }

    static func remindersList() async throws -> String {
        let store = EKEventStore()
        try await ensureRemindersAccess(store)

        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: nil)
        // EKReminder is not Sendable, so distill the fields we print
        // into plain values inside the callback before resuming.
        struct Summary: Sendable {
            var identifier: String
            var title: String
            var due: Date?
            var priority: Int
        }
        let summaries: [Summary] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let summaries = (reminders ?? []).map { reminder in
                    Summary(
                        identifier: reminder.calendarItemIdentifier,
                        title: reminder.title ?? "(untitled reminder)",
                        due: reminder.dueDateComponents?.date,
                        priority: reminder.priority)
                }
                continuation.resume(returning: summaries)
            }
        }
        let pending = summaries.sorted {
            ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture)
        }
        guard !pending.isEmpty else { return "No incomplete reminders." }

        let cap = 50
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM HH:mm"
        var lines = pending.prefix(cap).map { reminder -> String in
            // The identifier lets complete_reminder/delete_reminder
            // target this exact reminder instead of guessing by title.
            var line =
                reminder.identifier.isEmpty ? "  \(reminder.title)" : "  [id: \(reminder.identifier)] \(reminder.title)"
            if let due = reminder.due {
                line += " — due \(formatter.string(from: due))"
            }
            if reminder.priority > 0 {
                line += " — priority \(reminder.priority)"
            }
            return line
        }
        if pending.count > cap {
            lines.append("  …and \(pending.count - cap) more reminders")
        }
        return "Incomplete reminders (\(pending.count)):\n" + lines.joined(separator: "\n")
    }

    static func createReminder(
        title: String,
        notes: String,
        inMinutes: Int?,
        inSeconds: Int?,
        dueAt: String
    ) async throws -> String {
        let due = try resolveDueDate(inMinutes: inMinutes, inSeconds: inSeconds, dueAt: dueAt)
        guard due > Date() else {
            throw fail(
                "That time is already in the past. Use a future time: in_minutes/in_seconds from now, or a future due_at computed from the current time in the context."
            )
        }
        let store = EKEventStore()
        try await ensureRemindersAccess(store)

        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        if !notes.isEmpty { reminder.notes = notes }
        reminder.dueDateComponents = Calendar.current.dateComponents(
            [.year, .month, .day, .hour, .minute, .second], from: due)
        if let calendar = store.defaultCalendarForNewReminders() {
            reminder.calendar = calendar
        }
        do {
            try store.save(reminder, commit: true)
        } catch {
            throw fail("Couldn't create the reminder: \(error.localizedDescription)")
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM HH:mm:ss"
        return "Created reminder '\(title)' due \(formatter.string(from: due)). Tell the user it is set."
    }

    static func completeReminder(identifier: String, titleQuery: String) async throws -> String {
        try await actOnReminder(identifier: identifier, titleQuery: titleQuery, action: "complete")
    }

    static func deleteReminder(identifier: String, titleQuery: String) async throws -> String {
        try await actOnReminder(identifier: identifier, titleQuery: titleQuery, action: "delete")
    }

    /// Finds one incomplete reminder (by identifier from
    /// `reminders_list`, else by title) and completes or deletes it.
    /// The lookup and the mutation both happen inside the fetch
    /// callback, so no non-Sendable EKReminder crosses an await.
    private static func actOnReminder(
        identifier: String,
        titleQuery: String,
        action: String
    ) async throws -> String {
        let wantedID = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let wantedTitle = titleQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wantedID.isEmpty || !wantedTitle.isEmpty else {
            throw fail(
                "Missing target: provide the reminder's identifier (from reminders_list) or title_query with its title."
            )
        }
        let store = EKEventStore()
        try await ensureRemindersAccess(store)

        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: nil)
        let outcome: String = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let all = reminders ?? []
                let match: EKReminder?
                if !wantedID.isEmpty {
                    match = all.first(where: { $0.calendarItemIdentifier == wantedID })
                } else {
                    let exact = all.filter {
                        ($0.title ?? "").localizedCaseInsensitiveCompare(wantedTitle) == .orderedSame
                    }
                    let pool =
                        exact.isEmpty
                        ? all.filter { ($0.title ?? "").localizedCaseInsensitiveContains(wantedTitle) }
                        : exact
                    match =
                        pool.sorted {
                            ($0.dueDateComponents?.date ?? .distantFuture)
                                < ($1.dueDateComponents?.date ?? .distantFuture)
                        }.first
                }
                guard let match else {
                    continuation.resume(
                        returning:
                            "ERROR: No incomplete reminder matches. Call reminders_list to see the current reminders and their identifiers, then retry."
                    )
                    return
                }
                let title = match.title ?? "(untitled reminder)"
                do {
                    if action == "complete" {
                        match.isCompleted = true
                        try store.save(match, commit: true)
                        continuation.resume(returning: "Completed reminder '\(title)'. Tell the user it is done.")
                    } else {
                        try store.remove(match, commit: true)
                        continuation.resume(returning: "Deleted reminder '\(title)'. Tell the user it is removed.")
                    }
                } catch {
                    continuation.resume(
                        returning: "ERROR: Couldn't \(action) the reminder: \(error.localizedDescription)")
                }
            }
        }
        if outcome.hasPrefix("ERROR:") {
            throw fail(String(outcome.dropFirst("ERROR:".count)).trimmingCharacters(in: .whitespaces))
        }
        return outcome
    }

    static func createCalendarEvent(
        title: String,
        startAt: String,
        endAt: String,
        location: String,
        notes: String
    ) async throws -> String {
        guard let start = parseFlexibleDate(startAt) else {
            throw fail(
                "Couldn't understand start_at '\(startAt)'. Use ISO 8601 like '2026-12-13T14:30:00' (local time) or with a Z/offset, computed from the current time in the context."
            )
        }
        let trimmedEnd = endAt.trimmingCharacters(in: .whitespacesAndNewlines)
        let end: Date
        if trimmedEnd.isEmpty {
            end = start.addingTimeInterval(60 * 60)
        } else if let parsedEnd = parseFlexibleDate(trimmedEnd) {
            end = parsedEnd
        } else {
            throw fail(
                "Couldn't understand end_at '\(endAt)'. Use ISO 8601 like '2026-12-13T15:30:00' (local time) or with a Z/offset."
            )
        }
        guard end > start else {
            throw fail("The event end must be after its start. Fix end_at/start_at and retry.")
        }

        let store = EKEventStore()
        try await ensureCalendarAccess(store)

        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = start
        event.endDate = end
        if !location.isEmpty { event.location = location }
        if !notes.isEmpty { event.notes = notes }
        if let calendar = store.defaultCalendarForNewEvents {
            event.calendar = calendar
        }
        do {
            try store.save(event, span: .thisEvent, commit: true)
        } catch {
            throw fail("Couldn't create the calendar event: \(error.localizedDescription)")
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE d MMM HH:mm"
        return
            "Created calendar event '\(title)' on \(formatter.string(from: start)) – \(formatter.string(from: end)). Tell the user it is added."
    }
}
