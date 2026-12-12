import AppKit
import SwiftUI

/// Chat panel for talking directly to Apple Intelligence from inside Raf.
struct IntelligenceChatView: View {
    @ObservedObject var chat: IntelligenceChatController
    let strings: AppStrings
    let onCopied: () -> Void

    @State private var draft = ""
    @FocusState private var inputFocused: Bool

    private var canSend: Bool {
        AppleIntelligence.isAvailable
            && !chat.isResponding
            && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 10) {
            header

            if !AppleIntelligence.isAvailable {
                unavailableState
            } else if chat.messages.isEmpty {
                emptyState
            } else {
                messageList
            }

            inputRow
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(height: ShelfLayout.intelligenceChatHeight)
        .onAppear {
            if AppleIntelligence.isAvailable {
                inputFocused = true
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "sparkles")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(intelligenceGradient)
                }

            Text(strings.intelligenceChatTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)

            Spacer(minLength: 4)

            if !chat.messages.isEmpty {
                Button {
                    chat.clear()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.65))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help(strings.intelligenceChatClear)
            }
        }
    }

    private var intelligenceGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.62, green: 0.35, blue: 0.98),
                Color(red: 0.20, green: 0.55, blue: 1.0),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    // MARK: - States

    private var unavailableState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles.slash")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.4))
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.06)))

            Text(strings.intelligenceChatUnavailable)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(Circle().fill(intelligenceGradient))

            Text(strings.intelligenceChatTitle)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(.white)

            Text(strings.intelligenceChatEmptyHint)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.55))
                .multilineTextAlignment(.center)

            HStack(spacing: 6) {
                ForEach(strings.intelligenceChatSuggestions, id: \.self) { suggestion in
                    Button(suggestion) {
                        sendText(suggestion)
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background {
                        Capsule().fill(Color.white.opacity(0.07))
                    }
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(chat.isResponding)
                }
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Messages

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(chat.messages) { message in
                        messageRow(message)
                            .id(message.id)
                    }

                    if chat.isResponding {
                        thinkingRow
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("chat-bottom")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            .onChange(of: chat.messages.count) { _, _ in
                scrollToBottom(proxy)
            }
            .onChange(of: chat.isResponding) { _, responding in
                if responding {
                    scrollToBottom(proxy)
                }
            }
            .onAppear {
                scrollToBottom(proxy)
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("chat-bottom", anchor: .bottom)
        }
    }

    @ViewBuilder
    private func messageRow(_ message: IntelligenceChatMessage) -> some View {
        let isError = message.text == "__chat_error__"
        let text = isError ? strings.intelligenceChatError : message.text

        if message.isUser {
            // Right-aligned: a single leading spacer pushes the bubble to
            // the trailing edge. (A spacer on both sides would center it.)
            HStack(alignment: .top, spacing: 6) {
                Spacer(minLength: 32)

                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 16,
                            bottomLeadingRadius: 16,
                            bottomTrailingRadius: 4,
                            topTrailingRadius: 16,
                            style: .continuous
                        )
                        .fill(Color.accentColor)
                    }
                    .frame(maxWidth: 290, alignment: .trailing)
            }
        } else {
            HStack(alignment: .top, spacing: 6) {
                Text(text)
                    .font(.system(size: 11.5))
                    .foregroundStyle(
                        isError
                            ? Color(red: 1.0, green: 0.5, blue: 0.5)
                            : Color.white.opacity(0.92)
                    )
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 16,
                            bottomLeadingRadius: 4,
                            bottomTrailingRadius: 16,
                            topTrailingRadius: 16,
                            style: .continuous
                        )
                        .fill(isError ? Color.red.opacity(0.16) : Color.white.opacity(0.08))
                    }
                    .frame(maxWidth: 290, alignment: .leading)

                if !isError {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        onCopied()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.6))
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Color.white.opacity(0.07)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(strings.copy)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private var thinkingRow: some View {
        HStack(spacing: 7) {
            ProgressView()
                .controlSize(.small)
                .tint(.white)

            Text(strings.intelligenceChatThinking)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.65))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: 16,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 16,
                topTrailingRadius: 16,
                style: .continuous
            )
            .fill(Color.white.opacity(0.08))
        }
    }

    // MARK: - Input

    private var inputRow: some View {
        HStack(spacing: 6) {
            TextField(strings.intelligenceChatPlaceholder, text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.white)
                .focused($inputFocused)
                .disabled(!AppleIntelligence.isAvailable || chat.isResponding)
                .onSubmit(sendDraft)

            sendButton
        }
        .padding(.leading, 13)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .fill(Color.white.opacity(0.07))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 17, style: .continuous)
                .strokeBorder(Color.white.opacity(inputFocused ? 0.28 : 0.12), lineWidth: 1)
        }
    }

    private var sendButton: some View {
        Button {
            sendDraft()
        } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(Circle().fill(intelligenceGradient))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(canSend ? 1 : 0.35)
        .disabled(!canSend)
        .help(strings.intelligenceChatSend)
        .accessibilityLabel(strings.intelligenceChatSend)
    }

    // MARK: - Actions

    private func sendDraft() {
        let text = draft
        draft = ""
        sendText(text)
    }

    private func sendText(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task { @MainActor in
            await chat.send(trimmed)
        }
    }
}
