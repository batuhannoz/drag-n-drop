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

    static func calendarEvents(days: Int?) async throws -> String {
        guard #available(macOS 14.0, *) else {
            throw fail("Calendar access requires macOS 14 or newer.")
        }
        let store = EKEventStore()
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
        guard #available(macOS 14.0, *) else {
            throw fail("Reminders access requires macOS 14 or newer.")
        }
        let store = EKEventStore()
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

        let predicate = store.predicateForIncompleteReminders(
            withDueDateStarting: nil, ending: nil, calendars: nil)
        // EKReminder is not Sendable, so distill the fields we print
        // into plain values inside the callback before resuming.
        struct Summary: Sendable {
            var title: String
            var due: Date?
            var priority: Int
        }
        let summaries: [Summary] = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: predicate) { reminders in
                let summaries = (reminders ?? []).map { reminder in
                    Summary(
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
            var line = "  \(reminder.title)"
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
}
