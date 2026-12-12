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
        "file_info",
    ]

    /// Upper bound on tool output fed back to the model (and stored in
    /// the record the UI displays).
    static let maximumResultCharacters = 12_000

    // MARK: - Definitions (for local/OpenAI-compatible backends)

    /// Every tool the model can call: the folder-research set above
    /// plus the computer set (`ChatComputerTools`).
    static func definitions() -> [[String: Any]] {
        let allSchemas = schemas()
        let folderDefinitions = toolNames.map { name in
            [
                "type": "function",
                "function": [
                    "name": name,
                    "description": descriptions[name] ?? "",
                    "parameters": allSchemas[name] ?? [:],
                ] as [String: Any],
            ]
        }
        return folderDefinitions + ChatComputerTools.definitions()
    }

    static let descriptions: [String: String] = [
        "list_directory":
            "List the contents of a directory inside an attached folder: names, sizes, and whether entries are files or folders.",
        "read_file":
            "Read the text content of a file inside an attached folder (text files, PDFs, and images via OCR). Output is truncated if very long.",
        "search_files":
            "Recursively find files and folders by name inside an attached folder. The query matches file names case-insensitively.",
        "search_content":
            "Search the contents of text files inside an attached folder for a plain-text pattern. Returns matching file paths with line numbers.",
        "file_info":
            "Show metadata for a path inside an attached folder: type, size, and modification date.",
    ]

    private static func schemas() -> [String: [String: Any]] {
        [
            "list_directory": objectSchema(
                properties: [
                    "path":
                        "Directory path, absolute, relative to an attached folder, or a home folder name such as just Desktop or Documents/Downloads (resolved from the home folder)"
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
        allowedRoots: [String]
    ) async -> (result: String, isError: Bool) {
        // Computer tools need no attached folder; route them to their
        // own executor (same recorder bookkeeping in the caller).
        if ChatComputerTools.toolNames.contains(name) {
            return await ChatComputerTools.execute(name: name, argumentsJSON: argumentsJSON)
        }

        let arguments = parseArguments(argumentsJSON)

        switch name {
        case "list_directory":
            return run { try listDirectory(pathArg: stringArg("path", in: arguments), roots: allowedRoots) }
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
        guard !pathArg.isEmpty else { throw fail("Missing required 'path' argument.") }

        let expanded = (pathArg as NSString).expandingTildeInPath
        let firstComponent = expanded.split(separator: "/").first.map(String.init) ?? ""
        let escapesViaDotDot = expanded.split(separator: "/").contains("..")
        let homeBase = NSHomeDirectory()

        let candidate: String
        if expanded.hasPrefix("/") {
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

    /// True when `canonicalPath` lies inside `~/<well-known folder>`.
    private static func isInsideHomeFolder(_ canonicalPath: String, homeBase: String) -> Bool {
        let home = canonical(homeBase)
        guard canonicalPath.hasPrefix(home + "/") else { return false }
        let remainder = canonicalPath.dropFirst(home.count + 1)
        guard let first = remainder.split(separator: "/").first else { return false }
        return homeFolderNames.contains {
            $0.caseInsensitiveCompare(String(first)) == .orderedSame
        }
    }

    // MARK: - Tools

    private static func listDirectory(pathArg: String, roots: [String]) throws -> String {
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
        let visible = names.filter { !$0.hasPrefix(".") }.sorted()
        guard !visible.isEmpty else { return "Empty directory: \(path)" }

        let cap = 200
        var lines = visible.prefix(cap).map { name in
            let full = (path as NSString).appendingPathComponent(name)
            return "  " + describe(path: full, name: name)
        }
        if visible.count > cap {
            lines.append("  …and \(visible.count - cap) more entries")
        }
        return "Contents of \(path) (\(visible.count) entries):\n" + lines.joined(separator: "\n")
    }

    /// One-line description: `name/ (folder)` or `name — 1.2 KB — 2026-01-01`.
    private static func describe(path: String, name: String? = nil) -> String {
        let label = name ?? (path as NSString).lastPathComponent
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else {
            return "\(label) (missing)"
        }
        guard !isDirectory.boolValue else { return "\(label)/ (folder)" }

        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        let modified = attributes?[.modificationDate] as? Date
        var parts = ["\(label) — \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))"]
        if let modified {
            parts.append(modified.formatted(date: .abbreviated, time: .omitted))
        }
        return parts.joined(separator: " — ")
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

    /// All regular files under `root`, hidden entries skipped.
    private static func filesUnder(_ root: String) -> [String] {
        guard let enumerator = FileManager.default.enumerator(atPath: root) else { return [] }

        var files: [String] = []
        while let entry = enumerator.nextObject() as? String {
            if entry.split(separator: "/").contains(where: { $0.hasPrefix(".") }) {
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
                    if entry.split(separator: "/").contains(where: { $0.hasPrefix(".") }) {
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
