import Foundation
import Testing

@testable import Raf

struct ClaudeCodeTests {
    @Test("Stream lines yield text deltas and the final result")
    func parsesStream() {
        #expect(
            ClaudeCode.parse(
                line: #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"hi"}}}"#
            ) == .text("hi"))
        #expect(
            ClaudeCode.parse(line: #"{"type":"result","is_error":true,"result":"Not logged in"}"#)
                == .result(text: "Not logged in", isError: true))
        #expect(ClaudeCode.parse(line: "not json") == nil)
    }

    @Test("Chat runs get no tools unless a folder is attached, and then only read-only ones")
    func arguments() {
        let plain = ClaudeCode.arguments(model: "", systemPrompt: "s", folders: [])
        #expect(plain[plain.firstIndex(of: "--tools")! + 1] == "")
        #expect(plain[plain.firstIndex(of: "--model")! + 1] == "haiku")
        let folder = ClaudeCode.arguments(model: "haiku", systemPrompt: "s", folders: ["/tmp/x"])
        #expect(folder[folder.firstIndex(of: "--tools")! + 1] == "Read,Glob,Grep")
    }

    @Test("Only a live, busy session that is not Raf's own chat counts as working")
    func busySessions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func write(_ json: String) throws {
            try Data(json.utf8).write(to: dir.appendingPathComponent("1.json"))
        }

        try write(#"{"pid":1,"status":"idle"}"#)
        #expect(!ClaudeCode.hasBusySession(in: dir, isAlive: { _ in true }))
        try write(#"{"pid":1,"status":"busy","cwd":"/tmp/raf-claude-chat"}"#)
        #expect(!ClaudeCode.hasBusySession(in: dir, isAlive: { _ in true }))
        try write(#"{"pid":1,"status":"busy","cwd":"/tmp/project"}"#)
        #expect(ClaudeCode.hasBusySession(in: dir, isAlive: { _ in true }))
        #expect(!ClaudeCode.hasBusySession(in: dir, isAlive: { _ in false }))
    }

    @Test("The cat keeps working until both the chat and Claude Code are done")
    @MainActor
    func wingActivity() {
        let suite = "raf.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = ShelfModel(defaults: defaults)

        model.setClaudeCodeBusy(true)
        model.beginIntelligenceRequest()
        model.finishIntelligenceRequest(succeeded: true)
        #expect(model.intelligenceWingActivity == .working)
        #expect(model.setClaudeCodeBusy(false))
        #expect(model.intelligenceWingActivity == .finished(succeeded: true))

        model.setClaudeCodeActivityEnabled(false)
        model.setClaudeCodeBusy(true)
        #expect(model.intelligenceWingActivity != .working)
    }
}
