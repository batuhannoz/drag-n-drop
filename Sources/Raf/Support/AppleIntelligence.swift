import Foundation
import FoundationModels

/// Thin wrapper around Apple's on-device Foundation Models (macOS 26+).
///
/// Everything runs locally through `SystemLanguageModel`; nothing leaves
/// the Mac. When the framework or device is unavailable, calls return nil
/// and the UI hides the actions.
enum AppleIntelligence {
    static var isAvailable: Bool {
        guard #available(macOS 26.0, *) else { return false }
        return SystemLanguageModel.default.availability == .available
    }

    /// Summarizes text in its own language with a fresh session.
    @MainActor
    static func summarize(_ text: String) async -> String? {
        guard isAvailable, #available(macOS 26.0, *) else { return nil }

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let session = LanguageModelSession(
            instructions:
                "Summarize the user's text concisely, in the same language as the input. Reply with the summary only."
        )

        do {
            let response = try await session.respond(to: trimmed)
            let summary = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
            return summary.isEmpty ? nil : summary
        } catch {
            return nil
        }
    }
}
