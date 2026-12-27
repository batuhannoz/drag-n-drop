import Foundation

/// The locally installed Claude Code CLI: finding it, chatting through it
/// and noticing when one of the user's sessions is working.
enum ClaudeCode {
    static let modelAliases = ["sonnet", "opus", "haiku"]

    /// Where Raf's own chat runs `claude`: an empty folder, so no project
    /// settings or files are picked up by accident.
    static var chatWorkspace: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("raf-claude-chat", isDirectory: true)
    }

    /// GUI apps do not inherit the shell's PATH, so look in the usual
    /// install locations.
    static func executableURL() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/claude",
            "\(home)/.claude/local/claude",
            "/opt/homebrew/bin/claude",
            "/usr/local/bin/claude",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    enum StreamEvent: Equatable {
        case messageStart
        case text(String)
        case result(text: String, isError: Bool)
    }

    /// One line of `--output-format stream-json`.
    static func parse(line: String) -> StreamEvent? {
        guard let data = line.data(using: .utf8),
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        switch root["type"] as? String {
        case "stream_event":
            let event = root["event"] as? [String: Any]
            if event?["type"] as? String == "message_start" { return .messageStart }
            let delta = event?["delta"] as? [String: Any]
            guard delta?["type"] as? String == "text_delta", let text = delta?["text"] as? String
            else { return nil }
            return .text(text)
        case "result":
            return .result(
                text: root["result"] as? String ?? "",
                isError: root["is_error"] as? Bool ?? false)
        default:
            return nil
        }
    }

    /// Flattens the chat into one prompt; each run is a fresh session.
    static func prompt(for turns: [LLMChatTurn]) -> String {
        guard turns.count > 1 else { return "User: " + (turns.first?.content ?? "") }
        let transcript = turns.map { "\($0.role == "user" ? "User" : "Assistant"): \($0.content)" }
            .joined(separator: "\n\n")
        return "Continue this conversation by answering the last user message.\n\n" + transcript
    }

    /// Arguments for a chat run. No tools by default; attached folders add
    /// read-only ones. User settings, hooks and MCP servers stay out.
    static func arguments(model: String, systemPrompt: String, folders: [String]) -> [String] {
        var arguments = [
            "--print",
            "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            "--no-session-persistence",
            "--setting-sources", "",
            "--strict-mcp-config",
            "--system-prompt", systemPrompt,
            "--tools", folders.isEmpty ? "" : "Read,Glob,Grep",
        ]
        arguments += ["--model", model.isEmpty ? ChatBackend.claudeCode.defaultModelName : model]
        if !folders.isEmpty { arguments += ["--add-dir"] + folders }
        return arguments
    }

    /// Runs one reply, streaming it. Returns nil when the CLI is missing
    /// or reports an error (not signed in, unknown model, ...).
    static func reply(
        model: String,
        systemPrompt: String,
        turns: [LLMChatTurn],
        folders: [String],
        onChunk: @MainActor (String) -> Void
    ) async -> String? {
        guard let executable = executableURL() else { return nil }
        try? FileManager.default.createDirectory(at: chatWorkspace, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments(model: model, systemPrompt: systemPrompt, folders: folders)
        process.currentDirectoryURL = chatWorkspace
        // A Raf launched from inside a Claude session must not inherit it.
        process.environment = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix("CLAUDE")
        }

        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // A child that exits early must not take Raf down with SIGPIPE.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        do { try process.run() } catch { return nil }
        let running = RunningProcess(process)
        let timeout = Task.detached {
            try? await Task.sleep(for: .seconds(300))
            if !Task.isCancelled { running.terminate() }
        }
        defer { timeout.cancel() }

        let writer = input.fileHandleForWriting
        let prompt = Data(Self.prompt(for: turns).utf8)
        Task.detached {
            try? writer.write(contentsOf: prompt)
            try? writer.close()
        }

        var accumulated = ""
        var failed = false
        var fallback = ""
        do {
            for try await line in output.fileHandleForReading.bytes.lines {
                switch parse(line: line) {
                case .messageStart:
                    if !accumulated.isEmpty { accumulated += "\n\n" }
                case .text(let piece):
                    accumulated += piece
                    await onChunk(accumulated)
                case .result(let text, let isError):
                    fallback = text
                    failed = isError
                case nil:
                    break
                }
            }
        } catch {
            running.terminate()
            return nil
        }

        let reply = (accumulated.isEmpty ? fallback : accumulated)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return failed || reply.isEmpty ? nil : reply
    }

    private struct RunningProcess: @unchecked Sendable {
        let process: Process
        init(_ process: Process) { self.process = process }
        func terminate() {
            if process.isRunning { process.terminate() }
        }
    }

    // MARK: - Activity

    static var sessionsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/sessions")
    }

    /// Claude Code keeps one `<pid>.json` per live session with a
    /// `status` of "busy" or "idle". Raf's own chat runs are skipped;
    /// stale files of dead processes are ignored.
    static func hasBusySession(
        in directory: URL = sessionsDirectory,
        isAlive: (pid_t) -> Bool = { kill($0, 0) == 0 }
    ) -> Bool {
        let files =
            (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.contains { file in
            guard file.pathExtension == "json",
                let data = try? Data(contentsOf: file),
                let session = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                session["status"] as? String == "busy",
                let pid = session["pid"] as? Int
            else { return false }
            if let cwd = session["cwd"] as? String, cwd.hasSuffix("/raf-claude-chat") { return false }
            return isAlive(pid_t(pid))
        }
    }
}
