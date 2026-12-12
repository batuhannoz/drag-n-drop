import AppKit
import SwiftUI

/// Chat panel for talking directly to Apple Intelligence from inside Raf.
struct IntelligenceChatView: View {
    @ObservedObject var chat: IntelligenceChatController
    let strings: AppStrings
    let onCopied: () -> Void

    @State private var draft = ""

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text(strings.intelligenceChatTitle)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer(minLength: 4)

                if !chat.messages.isEmpty {
                    Button(strings.intelligenceChatClear) {
                        chat.clear()
                    }
                    .font(.system(size: 10.5))
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.white.opacity(0.65))
                }
            }

            if !AppleIntelligence.isAvailable {
                Text(strings.intelligenceChatUnavailable)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if chat.messages.isEmpty {
                Text(strings.intelligenceChatPlaceholder)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 7) {
                        ForEach(chat.messages) { message in
                            messageRow(message)
                        }

                        if chat.isResponding {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.small)
                                Text(strings.intelligenceChatThinking)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(Color.white.opacity(0.6))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            }

            HStack(spacing: 6) {
                TextField(strings.intelligenceChatPlaceholder, text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!AppleIntelligence.isAvailable || chat.isResponding)
                    .onSubmit(send)

                Button(strings.intelligenceChatSend) {
                    send()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(
                    !AppleIntelligence.isAvailable
                        || chat.isResponding
                        || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(height: ShelfLayout.intelligenceChatHeight)
    }

    @ViewBuilder
    private func messageRow(_ message: IntelligenceChatMessage) -> some View {
        let text =
            message.text == "__chat_error__"
            ? strings.intelligenceChatError
            : message.text

        HStack(alignment: .top, spacing: 6) {
            if message.isUser { Spacer(minLength: 24) }

            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(.white)
                .textSelection(.enabled)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    Color.accentColor.opacity(message.isUser ? 0.28 : 0.14),
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )

            if !message.isUser {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                    onCopied()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.white.opacity(0.55))
                .help(strings.copy)
            }

            if message.isUser { Spacer(minLength: 0) }
        }
    }

    private func send() {
        let text = draft
        draft = ""
        Task { @MainActor in
            await chat.send(text)
        }
    }
}
