import Foundation

/// One recorded tool invocation made by the model while producing an
/// assistant reply. Persisted on the assistant message so the chat can
/// show exactly what the model called, with what arguments, and what
/// came back — each in its own collapsible row above the bubble.
struct ChatToolCallRecord: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    let name: String
    /// Arguments detail (pretty-printed JSON), shown in the dropdown.
    var argumentsDetail: String
    /// Tool output detail; nil while the call is still running.
    var resultDetail: String?
    var isError = false
    var durationMilliseconds: Int?

    var isRunning: Bool { resultDetail == nil && !isError }

    /// Short one-line summary for the collapsed row: the salient
    /// argument (path, then query/pattern) from the arguments JSON.
    var summary: String {
        guard let data = argumentsDetail.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return "" }

        for key in ["path", "query", "pattern", "name", "url", "title"] {
            if let value = object[key] as? String, !value.isEmpty {
                return "\(key) = \(value)"
            }
        }
        return ""
    }
}

/// Collects tool-call records for one reply and broadcasts updates so
/// the UI can show them live while the model works.
@MainActor
final class ChatToolCallRecorder {
    private(set) var records: [ChatToolCallRecord] = []
    var onRecordsChanged: (([ChatToolCallRecord]) -> Void)?

    func begin(name: String, argumentsDetail: String) -> UUID {
        let record = ChatToolCallRecord(name: name, argumentsDetail: argumentsDetail)
        records.append(record)
        onRecordsChanged?(records)
        return record.id
    }

    func finish(id: UUID, result: String, isError: Bool, durationMilliseconds: Int) {
        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        records[index].resultDetail = result
        records[index].isError = isError
        records[index].durationMilliseconds = durationMilliseconds
        onRecordsChanged?(records)
    }

    /// Runs one tool execution between begin/finish bookkeeping.
    func execute(
        name: String,
        argumentsDetail: String,
        operation: () async -> (result: String, isError: Bool)
    ) async -> String {
        let id = begin(name: name, argumentsDetail: argumentsDetail)
        let started = Date()
        let (result, isError) = await operation()
        let elapsed = Int(Date().timeIntervalSince(started) * 1000)
        finish(id: id, result: result, isError: isError, durationMilliseconds: elapsed)
        return result
    }
}

/// The read-only folder-research tools the chat model can call. Every
/// path is confined to the folders the user attached to the
/// conversation (`allowedRoots`); anything outside is rejected before
/// it touches the disk.
enum ChatFolderTools {
    static let toolNames = [
        "list_directory",
        "read_file",
        "search_files",
        "search_content",
        "grep_search",
        "file_info",
    ]

    /// Every chat tool across both sets (folder research + computer).
    /// The user can disable individual tools in Settings; disabled
    /// ones are neither advertised to the model nor executed.
    static var allToolNames: [String] {
        toolNames + ChatComputerTools.toolNames
    }

    /// Upper bound on tool output fed back to the model (and stored in
    /// the record the UI displays).
    static let maximumResultCharacters = 12_000

    // MARK: - Definitions (for local/OpenAI-compatible backends)

    /// Every enabled tool the model can call: the folder-research set
    /// above plus the computer set (`ChatComputerTools`), filtered to
    /// the tools the user left enabled in Settings.
    static func definitions(enabledTools: Set<String> = Set(allToolNames)) -> [[String: Any]] {
        let allSchemas = schemas()
        let folderDefinitions = toolNames.filter(enabledTools.contains).map { name in
            [
                "type": "function",
                "function": [
                    "name": name,
                    "description": descriptions[name] ?? "",
                    "parameters": allSchemas[name] ?? [:],
                ] as [String: Any],
            ]
        }
        return folderDefinitions + ChatComputerTools.definitions(enabledTools: enabledTools)
    }

    static let descriptions: [String: String] = [
        "list_directory":
            "List the contents of a directory: names, sizes, modification dates, and whether entries are files or folders. sort_by=modified lists newest first — use it for 'most recently updated' questions. Works without an attachment for home folders (just pass Desktop) and attached folders.",
        "read_file":
            "Read the text content of a file inside an attached folder or a standard home folder (Desktop, Documents, Downloads…; pass a plain name like Desktop). Text files, PDFs, and images via OCR. Output is truncated if very long.",
        "search_files":
            "Recursively find files and folders by name inside an attached folder or a standard home folder (pass Desktop to search the desktop without attaching it). The query matches file names case-insensitively.",
        "search_content":
            "Search the contents of text files inside an attached folder or a standard home folder for a plain-text pattern. Returns matching file paths with line numbers.",
        "grep_search":
            "grep-style content search: find lines matching a REGULAR EXPRESSION inside text files (like Unix grep -E), returning file:line:content. Use an optional glob (e.g. *.swift) to limit file types. Prefer this over search_content when the pattern is a regex or has alternatives like foo|bar.",
        "file_info":
            "Show metadata for a path inside an attached folder or a standard home folder: type, size, and modification date.",
    ]

    private static func schemas() -> [String: [String: Any]] {
        [
            "list_directory": objectSchema(
                properties: [
                    "path":
                        "Directory path, absolute, relative to an attached folder, or a home folder name such as just Desktop or Documents/Downloads (resolved from the home folder)",
                    "sort_by":
                        "Optional sort: name (default, A-Z), modified (newest first — use for 'most recently updated'), or size (largest first)",
                ], required: ["path"]),
            "read_file": objectSchema(
                properties: [
                    "path":
                        "File path, absolute, relative to an attached folder, or a home folder name such as just Desktop or Documents/Downloads (resolved from the home folder)"
                ], required: ["path"]),
            "search_files": objectSchema(
                properties: [
                    "path":
                        "Folder to search in, absolute, relative to an attached folder, or a home folder name such as just Desktop or Documents/Downloads (resolved from the home folder)",
                    "query": "File-name text to look for (case-insensitive substring)",
                ], required: ["path", "query"]),
            "search_content": objectSchema(
                properties: [
                    "path":
                        "Folder to search in, absolute, relative to an attached folder, or a home folder name such as just Desktop or Documents/Downloads (resolved from the home folder)",
                    "pattern": "Plain text to look for inside files (case-insensitive)",
                ], required: ["path", "pattern"]),
            "grep_search": [
                "type": "object",
                "properties": [
                    "path": [
                        "type": "string",
                        "description":
                            "Folder or file to search, absolute, relative to an attached folder, or a home folder name such as just Desktop (no attachment needed for home folders)",
                    ] as [String: Any],
                    "pattern": [
                        "type": "string",
                        "description":
                            "Regular expression to search for, like grep -E (e.g. func\\s+\\w+ or foo|bar). Plain text also works.",
                    ] as [String: Any],
                    "glob": [
                        "type": "string",
                        "description":
                            "Optional file-name filter such as *.swift or *.md. Omit to search all text files.",
                    ] as [String: Any],
                    "case_sensitive": [
                        "type": "boolean",
                        "description": "Match case-sensitively (default false).",
                    ] as [String: Any],
                ] as [String: Any],
                "required": ["path", "pattern"],
            ],
            "file_info": objectSchema(
                properties: [
                    "path":
                        "Path, absolute, relative to an attached folder, or a home folder name such as just Desktop or Documents/Downloads (resolved from the home folder)"
                ], required: ["path"]),
        ]
    }

    private static func objectSchema(properties: [String: String], required: [String]) -> [String: Any] {
        var props: [String: Any] = [:]
        for (key, help) in properties {
            props[key] = ["type": "string", "description": help]
        }
        return ["type": "object", "properties": props, "required": required]
    }

    // MARK: - Execution

    static func execute(
        name: String,
        argumentsJSON: String,
        allowedRoots: [String],
        enabledTools: Set<String>? = nil
    ) async -> (result: String, isError: Bool) {
        // Defense in depth for the Settings toggles: a disabled tool
        // is not advertised, and if the model calls it anyway (stale
        // context, hallucination) refuse here instead of running it.
        if let enabledTools, allToolNames.contains(name), !enabledTools.contains(name) {
            return (
                "Tool '\(name)' is disabled in Raf Settings → Intelligence → Chat tools. Do not retry it; answer without it or use another enabled tool.",
                true
            )
        }

        // Computer tools need no attached folder; route them to their
        // own executor (same recorder bookkeeping in the caller).
        if ChatComputerTools.toolNames.contains(name) {
            return await ChatComputerTools.execute(
                name: name, argumentsJSON: argumentsJSON, enabledTools: enabledTools)
        }

        let arguments = parseArguments(argumentsJSON)

        switch name {
        case "list_directory":
            return run {
                try listDirectory(
                    pathArg: stringArg("path", in: arguments),
                    sortBy: stringArg("sort_by", in: arguments),
                    roots: allowedRoots)
            }
        case "read_file":
            let pathArg = stringArg("path", in: arguments)
            return await runAsync {
                try await readFile(pathArg: pathArg, roots: allowedRoots)
            }
        case "search_files":
            return run {
                try searchFiles(
                    pathArg: stringArg("path", in: arguments),
                    query: stringArg("query", in: arguments),
                    roots: allowedRoots
                )
            }
        case "search_content":
            return run {
                try searchContent(
                    pathArg: stringArg("path", in: arguments),
                    pattern: stringArg("pattern", in: arguments),
                    roots: allowedRoots
                )
            }
        case "grep_search":
            return run {
                try grepSearch(
                    pathArg: stringArg("path", in: arguments),
                    pattern: stringArg("pattern", in: arguments),
                    glob: stringArg("glob", in: arguments),
                    caseSensitive: boolArg("case_sensitive", in: arguments),
                    roots: allowedRoots
                )
            }
        case "file_info":
            return run { try fileInfo(pathArg: stringArg("path", in: arguments), roots: allowedRoots) }
        default:
            return ("Unknown tool '\(name)'. Available tools: \(toolNames.joined(separator: ", ")).", true)
        }
    }

    private static func run(_ body: () throws -> String) -> (result: String, isError: Bool) {
        do {
            return (truncate(try body()), false)
        } catch {
            return (error.localizedDescription, true)
        }
    }

    private static func runAsync(
        _ body: () async throws -> String
    ) async -> (result: String, isError: Bool) {
        do {
            return (truncate(try await body()), false)
        } catch {
            return (error.localizedDescription, true)
        }
    }

    private struct ToolError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private static func fail(_ message: String) -> ToolError { ToolError(message: message) }

    private static func parseArguments(_ json: String) -> [String: Any] {
        guard let data = json.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return object
    }

    private static func stringArg(_ key: String, in arguments: [String: Any]) -> String {
        (arguments[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func boolArg(_ key: String, in arguments: [String: Any]) -> Bool {
        if let number = arguments[key] as? NSNumber { return number.boolValue }
        if let string = arguments[key] as? String {
            return ["true", "yes", "1"].contains(string.lowercased())
        }
        return false
    }

    static func argumentsDetail(name: String, argumentsJSON: String) -> String {
        guard let data = argumentsJSON.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data),
            let pretty = try? JSONSerialization.data(
                withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
        else { return argumentsJSON }
        return String(data: pretty, encoding: .utf8) ?? argumentsJSON
    }

    static func truncate(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maximumResultCharacters else { return trimmed }
        return String(trimmed.prefix(maximumResultCharacters))
            + "\n…[truncated at \(maximumResultCharacters) characters]"
    }

    // MARK: - Path confinement

    static func canonical(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }

    /// Well-known home folders the model may reach by plain name
    /// ("Desktop", "Documents", …) even when it is not attached —
    /// models naturally ask for these instead of absolute paths.
    static let homeFolderNames = [
        "Desktop", "Documents", "Downloads", "Pictures", "Movies", "Music", "Applications",
    ]

    /// Resolves a model-supplied path (absolute, `~`-based, relative to
    /// an attached folder, or a plain home-folder name like "Desktop")
    /// and guarantees the result stays inside an attached folder or
    /// one of the well-known home folders above.
    static func resolve(pathArg: String, roots: [String]) throws -> String {
        // An omitted path means "here": the attached folder when one
        // exists, otherwise the home folder. Models routinely omit
        // `path` for searches, and "no folder attached" should not
        // dead-end them when home-folder search is available.
        let effectivePath = pathArg.isEmpty ? "." : pathArg
        let expanded = (effectivePath as NSString).expandingTildeInPath
        let firstComponent = expanded.split(separator: "/").first.map(String.init) ?? ""
        let escapesViaDotDot = expanded.split(separator: "/").contains("..")
        let homeBase = NSHomeDirectory()

        let candidate: String
        if expanded == "." || expanded == "./" {
            candidate = roots.first ?? homeBase
        } else if expanded.hasPrefix("/") {
            candidate = expanded
        } else {
            var candidates: [String] = []
            // A bare well-known name means the home folder (matching
            // is case-insensitive, and the canonical spelling is used
            // in the path), so it outranks a same-named subfolder of
            // an attached root — `./Desktop` stays available for that.
            if !escapesViaDotDot,
                let homeName = homeFolderNames.first(where: {
                    $0.caseInsensitiveCompare(firstComponent) == .orderedSame
                })
            {
                let suffix = expanded.dropFirst(firstComponent.count)
                candidates.append(
                    (homeBase as NSString).appendingPathComponent(homeName + suffix))
            }
            candidates.append(
                contentsOf: roots.map { ($0 as NSString).appendingPathComponent(expanded) })
            guard
                let resolved = candidates.first(where: { FileManager.default.fileExists(atPath: $0) })
                    ?? candidates.first
            else {
                throw fail(
                    "No folder is attached to this conversation, so relative path '\(pathArg)' can't be resolved. Use a plain home folder name (Desktop, Documents, Downloads…) or attach a folder."
                )
            }
            candidate = resolved
        }

        let canonicalCandidate = canonical(candidate)
        let insideRoot = roots.map(canonical).contains {
            canonicalCandidate == $0 || canonicalCandidate.hasPrefix($0 + "/")
        }
        let insideHomeFolder =
            !escapesViaDotDot && isInsideHomeFolder(canonicalCandidate, homeBase: homeBase)
        guard insideRoot || insideHomeFolder else {
            throw fail(
                "Path '\(pathArg)' is outside the folders attached to this conversation and outside the standard home folders (\(homeFolderNames.joined(separator: ", "))). Attach the folder or use a path inside it."
            )
        }
        return canonicalCandidate
    }

    /// True when `canonicalPath` is the home folder itself or lies
    /// inside `~/<well-known folder>`. The home root itself is
    /// allowed (top-level listing/discovery via `~` or `.`); its
    /// other children stay confined to the standard folders above.
    private static func isInsideHomeFolder(_ canonicalPath: String, homeBase: String) -> Bool {
        let home = canonical(homeBase)
        if canonicalPath == home { return true }
        guard canonicalPath.hasPrefix(home + "/") else { return false }
        let remainder = canonicalPath.dropFirst(home.count + 1)
        guard let first = remainder.split(separator: "/").first else { return false }
        return homeFolderNames.contains {
            $0.caseInsensitiveCompare(String(first)) == .orderedSame
        }
    }

    // MARK: - Tools

    /// Deterministic `yyyy-MM-dd HH:mm` for tool output, so the model
    /// can compare timestamps (including same-day times) reliably.
    private static func toolDateString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    private static func listDirectory(pathArg: String, sortBy: String = "", roots: [String]) throws -> String {
        let path = try resolve(pathArg: pathArg, roots: roots)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw fail(
                "No such path: \(pathArg) (resolved to \(path)). Hint: paths may be relative to an attached folder, or plain home folder names like Desktop, Documents, Downloads. If unsure, list the parent folder first, then drill in."
            )
        }
        guard isDirectory.boolValue else {
            return describe(path: path)
        }

        let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
        let visible = names.filter { !$0.hasPrefix(".") }
        guard !visible.isEmpty else { return "Empty directory: \(path)" }

        // Gather metadata once so every sort order (and the folder
        // lines themselves) can use size/modification uniformly.
        struct Entry {
            var name: String
            var size: Int64
            var modified: Date?
        }
        let entries = visible.map { name -> Entry in
            let full = (path as NSString).appendingPathComponent(name)
            let attributes = try? FileManager.default.attributesOfItem(atPath: full)
            return Entry(
                name: name,
                size: (attributes?[.size] as? NSNumber)?.int64Value ?? 0,
                modified: attributes?[.modificationDate] as? Date)
        }

        let mode = sortBy.lowercased()
        let sorted: [Entry]
        let sortNote: String
        switch mode {
        case "modified", "date", "newest":
            // Newest first (missing dates last): answers "most
            // recently updated" from this single listing — folders
            // included, whose lines now carry their dates too.
            sorted = entries.sorted {
                switch ($0.modified, $1.modified) {
                case (let a?, let b?): return a != b ? a > b : $0.name < $1.name
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return $0.name < $1.name
                }
            }
            sortNote = ", sorted by modification date (newest first)"
        case "size", "largest":
            sorted = entries.sorted {
                $0.size != $1.size ? $0.size > $1.size : $0.name < $1.name
            }
            sortNote = ", sorted by size (largest first)"
        default:
            sorted = entries.sorted { $0.name < $1.name }
            sortNote = ""
        }

        let cap = 200
        var lines = sorted.prefix(cap).map { entry in
            let full = (path as NSString).appendingPathComponent(entry.name)
            return "  " + describe(path: full, name: entry.name)
        }
        if sorted.count > cap {
            lines.append("  …and \(sorted.count - cap) more entries")
        }
        return "Contents of \(path) (\(sorted.count) entries\(sortNote)):\n"
            + lines.joined(separator: "\n")
    }

    /// One-line description: `name/ (folder) — 2026-01-01 09:30` or
    /// `name — 1.2 KB — 2026-01-01 09:30`. Folders carry their
    /// modification date too, so recency questions work on folders.
    private static func describe(path: String, name: String? = nil) -> String {
        let label = name ?? (path as NSString).lastPathComponent
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return "\(label) (missing)"
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let modified = attributes?[.modificationDate] as? Date
        let modifiedPart = modified.map { " — \(toolDateString($0))" } ?? ""

        guard !isDirectory.boolValue else {
            return "\(label)/ (folder)\(modifiedPart)"
        }

        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return "\(label) — \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))\(modifiedPart)"
    }

    private static func readFile(pathArg: String, roots: [String]) async throws -> String {
        let path = try resolve(pathArg: pathArg, roots: roots)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw fail("No such file: \(pathArg)")
        }
        guard !isDirectory.boolValue else {
            throw fail("'\(pathArg)' is a folder. Use list_directory to see its contents.")
        }

        let text = await ChatAttachmentExtractor.extractText(from: URL(fileURLWithPath: path))
        guard !text.isEmpty else {
            throw fail("No readable text could be extracted from '\(pathArg)' (unsupported or binary file).")
        }
        return text
    }

    /// Directory names recursive search never descends into: huge or
    /// generated trees that would only slow a content/name search
    /// (notably when the model searches the home folder without an
    /// attachment). Matched against any path component, except that
    /// `Library` only counts as the searched root's first component,
    /// so an explicitly attached Library folder still searches.
    private static func isSkippedSearchPath(_ relativePath: String) -> Bool {
        let components = relativePath.split(separator: "/").map(String.init)
        if components.first?.caseInsensitiveCompare("Library") == .orderedSame {
            return true
        }
        let heavy: Set<String> = ["node_modules", "Pods", "DerivedData", ".build", ".git"]
        return components.contains { heavy.contains($0) }
    }

    /// All regular files under `root`, hidden entries skipped.
    private static func filesUnder(_ root: String) -> [String] {
        guard let enumerator = FileManager.default.enumerator(atPath: root) else { return [] }

        var files: [String] = []
        while let entry = enumerator.nextObject() as? String {
            if entry.split(separator: "/").contains(where: { $0.hasPrefix(".") })
                || isSkippedSearchPath(entry)
            {
                enumerator.skipDescendants()
                continue
            }
            let full = (root as NSString).appendingPathComponent(entry)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: full, isDirectory: &isDirectory),
                !isDirectory.boolValue
            {
                files.append(full)
            }
        }
        return files.sorted()
    }

    private static func relative(to base: String, path: String) -> String {
        let prefix = base.hasSuffix("/") ? base : base + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
    }

    private static func searchFiles(pathArg: String, query: String, roots: [String]) throws -> String {
        let path = try resolve(pathArg: pathArg, roots: roots)
        guard !query.isEmpty else { throw fail("Missing required 'query' argument.") }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw fail("No such path: \(pathArg)")
        }

        let matches: [String]
        if !isDirectory.boolValue {
            matches = [
                (path as NSString).lastPathComponent
                    .localizedCaseInsensitiveContains(query) ? path : ""
            ].filter { !$0.isEmpty }
        } else {
            var found: [String] = []
            if let enumerator = FileManager.default.enumerator(atPath: path) {
                while let entry = enumerator.nextObject() as? String {
                    if entry.split(separator: "/").contains(where: { $0.hasPrefix(".") })
                        || isSkippedSearchPath(entry)
                    {
                        enumerator.skipDescendants()
                        continue
                    }
                    if entry.localizedCaseInsensitiveContains(query) {
                        found.append((path as NSString).appendingPathComponent(entry))
                    }
                }
            }
            matches = found.sorted()
        }

        guard !matches.isEmpty else {
            return "No file or folder name matches '\(query)' under \(path)."
        }
        let cap = 100
        var lines = matches.prefix(cap).map { "  " + relative(to: path, path: $0) }
        if matches.count > cap { lines.append("  …and \(matches.count - cap) more matches") }
        return "Matches for '\(query)' under \(path) (\(matches.count)):\n" + lines.joined(separator: "\n")
    }

    private static func searchContent(pathArg: String, pattern: String, roots: [String]) throws -> String {
        let path = try resolve(pathArg: pathArg, roots: roots)
        guard !pattern.isEmpty else { throw fail("Missing required 'pattern' argument.") }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw fail("No such path: \(pathArg)")
        }

        let needle = pattern.lowercased()
        let files = isDirectory.boolValue ? filesUnder(path) : [path]
        var hits: [String] = []
        var totalHits = 0

        for file in files {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: file)),
                data.count <= 1_000_000,
                let content = String(data: data, encoding: .utf8)
            else { continue }

            let lines = content.components(separatedBy: "\n")
            for (offset, line) in lines.enumerated() where line.lowercased().contains(needle) {
                totalHits += 1
                if hits.count < 100 {
                    let snippet = String(line.trimmingCharacters(in: .whitespaces).prefix(240))
                    hits.append("\(relative(to: path, path: file)):\(offset + 1): \(snippet)")
                }
            }
        }

        guard totalHits > 0 else {
            return "No matches for '\(pattern)' in text files under \(path)."
        }
        var lines = hits.map { "  " + $0 }
        if totalHits > hits.count {
            lines.append("  …and \(totalHits - hits.count) more matches (capped at 100 shown)")
        }
        return "Matches for '\(pattern)' (\(totalHits)):\n" + lines.joined(separator: "\n")
    }

    /// grep-style search: `pattern` is a regular expression matched
    /// line by line against text files under `path` (like `grep -E`),
    /// optionally narrowed by a filename `glob` such as `*.swift`.
    private static func grepSearch(
        pathArg: String,
        pattern: String,
        glob: String,
        caseSensitive: Bool,
        roots: [String]
    ) throws -> String {
        let path = try resolve(pathArg: pathArg, roots: roots)
        guard !pattern.isEmpty else { throw fail("Missing required 'pattern' argument.") }

        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw fail("No such path: \(pathArg)")
        }

        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(
                pattern: pattern, options: caseSensitive ? [] : [.caseInsensitive])
        } catch {
            throw fail(
                "Invalid regular expression '\(pattern)': \(error.localizedDescription). Hint: escape backslashes or use search_content for a plain-text search."
            )
        }

        let allFiles = isDirectory.boolValue ? filesUnder(path) : [path]
        let files = allFiles.filter { matchesGlob($0, glob: glob) }

        var hits: [String] = []
        var totalHits = 0
        for file in files {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: file)),
                data.count <= 1_000_000,
                !data.contains(0),
                let content = String(data: data, encoding: .utf8)
            else { continue }

            let lines = content.components(separatedBy: "\n")
            for (offset, line) in lines.enumerated() {
                let range = NSRange(line.startIndex..<line.endIndex, in: line)
                guard regex.firstMatch(in: line, range: range) != nil else { continue }
                totalHits += 1
                if hits.count < 100 {
                    let snippet = String(line.trimmingCharacters(in: .whitespaces).prefix(240))
                    hits.append("\(relative(to: path, path: file)):\(offset + 1): \(snippet)")
                }
            }
        }

        guard totalHits > 0 else {
            return "No matches for grep pattern '\(pattern)' under \(path)."
        }
        var lines = hits.map { "  " + $0 }
        if totalHits > hits.count {
            lines.append("  …and \(totalHits - hits.count) more matches (capped at 100 shown)")
        }
        return "grep '\(pattern)' under \(path) (\(totalHits) matches):\n"
            + lines.joined(separator: "\n")
    }

    /// Filename filter for grep: `*.ext` matches that extension,
    /// anything else is a case-insensitive substring of the filename.
    private static func matchesGlob(_ filePath: String, glob: String) -> Bool {
        let pattern = glob.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !pattern.isEmpty else { return true }
        let filename = (filePath as NSString).lastPathComponent
        if pattern.hasPrefix("*.") {
            let ext = String(pattern.dropFirst(2))
            return (filename as NSString).pathExtension.caseInsensitiveCompare(ext) == .orderedSame
        }
        return filename.localizedCaseInsensitiveContains(pattern)
    }

    private static func fileInfo(pathArg: String, roots: [String]) throws -> String {
        let path = try resolve(pathArg: pathArg, roots: roots)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            throw fail("No such path: \(pathArg)")
        }

        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        var lines = ["Path: \(path)"]
        lines.append(isDirectory.boolValue ? "Type: folder" : "Type: file")
        if let size = (attributes?[.size] as? NSNumber)?.int64Value {
            lines.append("Size: \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file)) (\(size) bytes)")
        }
        if let modified = attributes?[.modificationDate] as? Date {
            lines.append("Modified: \(modified.formatted(date: .abbreviated, time: .shortened))")
        }
        if let created = attributes?[.creationDate] as? Date {
            lines.append("Created: \(created.formatted(date: .abbreviated, time: .shortened))")
        }
        let ext = (path as NSString).pathExtension
        if !ext.isEmpty { lines.append("Extension: .\(ext)") }
        return lines.joined(separator: "\n")
    }

    // MARK: - Folder attachment context

    /// Shallow top-level listing put into the first user message's
    /// context, so the model knows the folder's shape before calling
    /// tools (and non-tool-capable models still see something).
    static func quickListing(at folderPath: String) -> String {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folderPath)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
        guard !names.isEmpty else { return "(empty folder)" }
        let cap = 100
        var lines = names.prefix(cap).map { name -> String in
            let full = (folderPath as NSString).appendingPathComponent(name)
            var isDirectory: ObjCBool = false
            let folder =
                FileManager.default.fileExists(atPath: full, isDirectory: &isDirectory)
                && isDirectory.boolValue
            return folder ? "\(name)/" : name
        }
        if names.count > cap { lines.append("…and \(names.count - cap) more entries") }
        return lines.joined(separator: "\n")
    }
}
