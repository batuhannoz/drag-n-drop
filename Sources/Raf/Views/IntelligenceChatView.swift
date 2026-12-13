import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One chunk of an assistant message: plain Markdown text or a fenced
/// code block (rendered monospaced with its own copy button).
enum ChatMarkdownSegment: Equatable {
    case text(String)
    case code(language: String, code: String)
}

/// Reports whether the chat's bottom sentinel is (nearly) in view, used
/// to show/hide the floating scroll-to-bottom button.
private struct ChatBottomSentinelKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// Chat panel inside Raf. Talks to Apple Intelligence or a local LLM
/// server (see `LLMConfiguration`), supports file attachments whose text
/// is extracted for the model, and keeps a persistent, groupable,
/// forkable chat history.
struct IntelligenceChatView: View {
    @ObservedObject var chat: IntelligenceChatController
    let strings: AppStrings
    let configuration: LLMConfiguration
    /// Current panel height; the user resizes it by dragging the
    /// grip at the bottom edge (reported through `onHeightChange`).
    let height: CGFloat
    let onHeightChange: (CGFloat) -> Void
    let onCopied: () -> Void
    let onSelectModel: (String) -> Void

    @State private var draft = ""
    @State private var attachments: [ChatAttachment] = []
    @State private var availableModels: [String] = []
    @State private var isLoadingModels = false
    @State private var modelsLoadFailed = false
    @State private var modelsRefreshCounter = 0
    @State private var modelsFetchGeneration = 0
    @State private var showingHistory = false
    @State private var renameTargetID: UUID?
    @State private var renameText = ""
    @State private var newGroupTargetID: UUID?
    @State private var newGroupText = ""
    @State private var isChatDropTargeted = false
    @State private var targetedHistoryGroup: String?
    @State private var draggingConversationID: UUID?
    /// Whether the message list is scrolled to (near) the bottom;
    /// drives the floating scroll-to-bottom button and auto-follow.
    @State private var isNearBottom = true
    /// Assistant message whose copy button currently shows a checkmark.
    @State private var copiedMessageID: UUID?
    /// Tool-call records whose detail dropdown is currently expanded.
    @State private var expandedToolCallIDs: Set<UUID> = []
    /// Assistant messages whose tool-call dropdown is currently open.
    /// Closed by default, so tool invocations stay out of the chat
    /// until the user asks to see them.
    @State private var expandedToolSectionIDs: Set<UUID> = []
    /// User message currently being edited inline (its bubble is
    /// replaced by a text field until saved/cancelled).
    @State private var editingMessageID: UUID?
    @State private var editingText = ""
    @FocusState private var editingFocused: Bool
    /// Chat height captured when a bottom-edge drag begins.
    @State private var dragStartHeight: CGFloat?
    @FocusState private var inputFocused: Bool

    private var appleUnavailable: Bool {
        configuration.usesAppleIntelligence && !AppleIntelligence.isAvailable
    }

    /// The model persisted for the active backend ("" = auto: first
    /// model the server advertises).
    private var configuredModelName: String {
        configuration.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var currentModelLabel: String {
        configuredModelName.isEmpty ? strings.chatModelAuto : configuredModelName
    }

    /// Refetch key for the model list: backend + server identity plus a
    /// manual-refresh counter. Deliberately excludes the selected model
    /// name so picking a model doesn't trigger a refetch.
    private var modelListFetchID: String {
        "\(configuration.backend.rawValue)|\(configuration.normalizedBaseURL)|\(modelsRefreshCounter)"
    }

    private var canSend: Bool {
        // Attachments may still be extracting: Send queues the message
        // and the controller waits for extraction before answering.
        !appleUnavailable
            && !chat.isResponding
            && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !attachments.isEmpty)
    }

    private var inputPlaceholder: String {
        configuration.usesAppleIntelligence
            ? strings.intelligenceChatPlaceholder
            : strings.chatLocalPlaceholder
    }

    /// Header/empty-state heading: the active chat's title when there is
    /// one (replies keep the conversation recognizable), else the backend.
    private var chatHeading: String {
        if let title = chat.activeConversation?.title,
            !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return title
        }
        return configuration.usesAppleIntelligence
            ? strings.intelligenceChatTitle
            : strings.chatTitle
    }

    var body: some View {
        VStack(spacing: 10) {
            header

            if showingHistory {
                historyList
            } else {
                if !configuration.usesAppleIntelligence {
                    modelPickerRow
                }

                if appleUnavailable {
                    unavailableState
                } else if chat.messages.isEmpty {
                    emptyState
                } else {
                    messageList
                }

                if !attachments.isEmpty {
                    attachmentRow
                }

                inputRow
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        // Extra room below the input row: the resize grip overlays
        // this bottom strip, so it sits clear under the input field
        // instead of overlapping its lower edge.
        .padding(.bottom, 18)
        .frame(height: height)
        .overlay { chatDropOverlay }
        .animation(RafAnimation.snappy, value: isChatDropTargeted)
        .overlay(alignment: .bottom) { resizeHandle }
        .onDrop(
            of: [UTType.fileURL, UTType.image],
            isTargeted: $isChatDropTargeted,
            perform: handleChatDrop(providers:)
        )
        .onAppear {
            if !appleUnavailable {
                inputFocused = true
            }
        }
        .task(id: modelListFetchID) {
            await loadAvailableModels()
        }
        .alert(strings.chatRename, isPresented: renameAlertBinding) {
            TextField(strings.chatRenamePrompt, text: $renameText)
            Button(strings.chatSave) {
                if let renameTargetID {
                    let title = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !title.isEmpty {
                        chat.renameConversation(id: renameTargetID, title: title)
                    }
                }
                renameTargetID = nil
            }
            Button(strings.chatCancel, role: .cancel) {
                renameTargetID = nil
            }
        }
        .alert(strings.chatNewGroup, isPresented: newGroupAlertBinding) {
            TextField(strings.chatNewGroupPrompt, text: $newGroupText)
            Button(strings.chatSave) {
                if let newGroupTargetID {
                    let group = newGroupText.trimmingCharacters(in: .whitespacesAndNewlines)
                    chat.setConversationGroup(id: newGroupTargetID, group: group)
                }
                newGroupTargetID = nil
            }
            Button(strings.chatCancel, role: .cancel) {
                newGroupTargetID = nil
            }
        }
    }

    /// Grip at the chat's bottom edge: dragging it resizes the whole
    /// intelligence area (the model clamps and persists the height;
    /// the controller resizes the window in-step, without animation).
    private var resizeHandle: some View {
        ZStack(alignment: .bottom) {
            Capsule()
                .fill(Color.white.opacity(0.25))
                .frame(width: 36, height: 4)
                .padding(.bottom, 3)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 16)
        .contentShape(Rectangle())
        .gesture(
            // Global coordinates: the handle itself moves as the panel
            // grows, so measuring in its local (moving) space made the
            // translation shrink as the view chased the finger — a
            // feedback loop that showed up as trembling while dragging.
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    // Keep the resize cursor up for the whole drag;
                    // cursor-rect evaluation can flicker mid-drag as
                    // the panel itself resizes under the pointer.
                    NSCursor.resizeUpDown.set()
                    let start = dragStartHeight ?? height
                    if dragStartHeight == nil {
                        dragStartHeight = height
                    }
                    onHeightChange(start + value.translation.height)
                }
                .onEnded { _ in
                    dragStartHeight = nil
                }
        )
        // Belt and suspenders for the cursor: SwiftUI's onHover on
        // enter, plus the AppKit tracking view behind the grip (see
        // ResizeCursorView) whose cursor rect also covers the case
        // where the panel resizes under a stationary cursor.
        .onHover { hovering in
            if hovering {
                NSCursor.resizeUpDown.set()
            }
        }
        .background { ResizeCursorView() }
        .help(strings.chatResizeHelp)
    }

    private var renameAlertBinding: Binding<Bool> {
        Binding(
            get: { renameTargetID != nil },
            set: {
                if !$0 { renameTargetID = nil }
            }
        )
    }

    private var newGroupAlertBinding: Binding<Bool> {
        Binding(
            get: { newGroupTargetID != nil },
            set: {
                if !$0 { newGroupTargetID = nil }
            }
        )
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 7) {
            Image(systemName: "sparkles")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(intelligenceGradient)
                        .shadow(color: Color(red: 0.45, green: 0.35, blue: 0.98).opacity(0.4), radius: 6, y: 2)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                }

            Text(showingHistory ? strings.chatHistoryTitle : chatHeading)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Spacer(minLength: 4)

            headerButton(symbol: "square.and.pencil", help: strings.chatNewChat) {
                startNewChat()
            }

            headerButton(
                symbol: "clock.arrow.circlepath",
                help: strings.chatHistoryTitle,
                isActive: showingHistory
            ) {
                showingHistory.toggle()
                if !showingHistory {
                    inputFocused = true
                }
            }

            if !showingHistory, chat.activeConversation != nil {
                headerButton(symbol: "trash", help: strings.chatDeleteCurrent) {
                    chat.clear()
                    resetDraft()
                }
            }
        }
    }

    private func headerButton(
        symbol: String,
        help: String,
        isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        RafIconButton(
            systemImage: symbol,
            size: 22,
            iconSize: 10,
            isActive: isActive,
            tint: Color.white.opacity(0.7),
            activeGradientColors: [
                Color(red: 0.62, green: 0.35, blue: 0.98),
                Color(red: 0.20, green: 0.55, blue: 1.0),
            ],
            help: help,
            action: action
        )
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

    // MARK: - Model picker (local backends)

    /// Lets the user pick any model the local server advertises, right
    /// from the chat screen. Hidden for Apple Intelligence (nothing to
    /// pick there) and in history mode.
    private var modelPickerRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "cpu")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.55))

            Text(strings.chatModelName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.55))

            Menu {
                modelMenuContent
            } label: {
                HStack(spacing: 4) {
                    Text(currentModelLabel)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: 170, alignment: .leading)

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.09)))
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                }
                .contentShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .help(strings.chatModelName)
            .accessibilityLabel(strings.chatModelName)

            if isLoadingModels {
                ProgressView()
                    .controlSize(.mini)
                    .tint(.white.opacity(0.7))
            } else {
                Button {
                    modelsRefreshCounter += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.6))
                        .frame(width: 20, height: 20)
                        .contentShape(Circle())
                }
                .buttonStyle(RafPressButtonStyle(scale: 0.9))
                .help(strings.chatRefreshModels)
                .accessibilityLabel(strings.chatRefreshModels)
            }

            Spacer(minLength: 4)

            Text(strings.chatBackendTitle(configuration.backend))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.45))
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var modelMenuContent: some View {
        let configured = configuredModelName

        Button {
            selectModel("")
        } label: {
            if configured.isEmpty {
                Label(strings.chatModelAuto, systemImage: "checkmark")
            } else {
                Text(strings.chatModelAuto)
            }
        }

        // A manually typed model that the server doesn't (currently)
        // list — e.g. while it's offline — still shows as selected.
        if !configured.isEmpty, !availableModels.contains(configured) {
            Button {
                selectModel(configured)
            } label: {
                Label(configured, systemImage: "checkmark")
            }
        }

        if !availableModels.isEmpty {
            Divider()

            ForEach(availableModels, id: \.self) { name in
                Button {
                    selectModel(name)
                } label: {
                    if name == configured {
                        Label(name, systemImage: "checkmark")
                    } else {
                        Text(name)
                    }
                }
            }
        } else if isLoadingModels {
            Divider()

            Text(strings.chatModelsLoading)
                .disabled(true)
        } else if modelsLoadFailed {
            Divider()

            Text(strings.chatModelsUnavailable)
                .disabled(true)
        }
    }

    private func selectModel(_ name: String) {
        onSelectModel(name)
        inputFocused = true
    }

    @MainActor
    private func loadAvailableModels() async {
        guard !configuration.usesAppleIntelligence else { return }

        let snapshot = configuration
        modelsFetchGeneration += 1
        let generation = modelsFetchGeneration

        availableModels = []
        modelsLoadFailed = false
        isLoadingModels = true

        let models = await LocalLLMClient.availableModels(configuration: snapshot)

        // A newer fetch (backend/server change or manual refresh) owns
        // the state now; cancelled tasks must not clear its spinner.
        guard !Task.isCancelled, generation == modelsFetchGeneration else { return }

        availableModels = models
        modelsLoadFailed = models.isEmpty
        isLoadingModels = false
    }

    // MARK: - States

    private var unavailableState: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles.slash")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.55))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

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
        // Local backends also show the model picker row, so the empty
        // state compacts to fit the fixed chat height without clipping.
        let compact = !configuration.usesAppleIntelligence

        return VStack(spacing: compact ? 4 : 8) {
            Image(systemName: "sparkles")
                .font(.system(size: compact ? 12 : 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: compact ? 30 : 42, height: compact ? 30 : 42)
                .background(
                    Circle()
                        .fill(LinearGradient.rafIntelligence)
                        .shadow(
                            color: Color(red: 0.45, green: 0.35, blue: 0.98).opacity(0.45), radius: compact ? 6 : 10,
                            y: 3)
                )
                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))

            Text(configuration.usesAppleIntelligence ? strings.intelligenceChatTitle : strings.chatTitle)
                .font(.system(size: compact ? 11.5 : 12.5, weight: .semibold))
                .foregroundStyle(.white)

            Text(
                configuration.usesAppleIntelligence
                    ? strings.intelligenceChatEmptyHint
                    : strings.chatLocalEmptyHint
            )
            .font(.system(size: 11))
            .foregroundStyle(Color.white.opacity(0.55))
            .multilineTextAlignment(.center)

            HStack(spacing: 6) {
                ForEach(strings.intelligenceChatSuggestions, id: \.self) { suggestion in
                    Button(suggestion) {
                        startSend(suggestion)
                    }
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background {
                        Capsule().fill(
                            LinearGradient(
                                colors: [Color.white.opacity(0.10), Color.white.opacity(0.05)], startPoint: .topLeading,
                                endPoint: .bottomTrailing)
                        )
                    }
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
                    }
                    .buttonStyle(RafPressButtonStyle(scale: 0.94))
                    .disabled(chat.isResponding || appleUnavailable)
                }
            }
            .padding(.top, compact ? 0 : 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - History

    private var historyList: some View {
        Group {
            if chat.conversations.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))

                    Text(strings.chatNoHistory)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(
                            Array(chat.groupedConversations.enumerated()),
                            id: \.offset
                        ) { _, section in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(section.group.isEmpty ? strings.chatUngrouped : section.group)
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.45))
                                    .textCase(.uppercase)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 2)

                                ForEach(section.items) { conversation in
                                    historyRow(conversation)
                                        .onDrag {
                                            dragProvider(for: conversation)
                                        }
                                }
                            }
                            .padding(4)
                            .background {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(
                                        targetedHistoryGroup == section.group
                                            ? Color.accentColor.opacity(0.14)
                                            : Color.clear
                                    )
                            }
                            .overlay {
                                if targetedHistoryGroup == section.group {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(Color.accentColor.opacity(0.65), lineWidth: 1)
                                }
                            }
                            .animation(RafAnimation.snappy, value: targetedHistoryGroup)
                            .contentShape(Rectangle())
                            .onDrop(
                                of: [UTType.fileURL],
                                isTargeted: Binding(
                                    get: { targetedHistoryGroup == section.group },
                                    set: { targeted in
                                        if targeted {
                                            targetedHistoryGroup = section.group
                                        } else if targetedHistoryGroup == section.group {
                                            targetedHistoryGroup = nil
                                        }
                                    }
                                )
                            ) { providers in
                                handleGroupDrop(providers: providers, targetGroup: section.group)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }

    private func dragProvider(for conversation: ChatConversation) -> NSItemProvider {
        draggingConversationID = conversation.id

        let exportURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(ChatHistoryStore.exportFilename(conversation))
        let markdown = ChatHistoryStore.exportMarkdown(conversation)
        try? markdown.write(to: exportURL, atomically: true, encoding: .utf8)

        return NSItemProvider(object: exportURL as NSURL)
    }

    private func handleGroupDrop(providers _: [NSItemProvider], targetGroup: String) -> Bool {
        guard let id = draggingConversationID else { return false }
        draggingConversationID = nil
        chat.setConversationGroup(id: id, group: targetGroup)
        return true
    }

    private func historyRow(_ conversation: ChatConversation) -> some View {
        let isActive = conversation.id == chat.activeConversationID
        let title =
            conversation.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? strings.chatUntitled
            : conversation.title
        let subtitleDate = conversation.updatedAt.formatted(date: .abbreviated, time: .shortened)

        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)

                Text("\(subtitleDate) · \(conversation.messages.count)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(Color.white.opacity(0.5))
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isActive {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }

            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.35))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .rafGlassCard(cornerRadius: RafRadius.inner, highlighted: isActive)
        .contentShape(RoundedRectangle(cornerRadius: RafRadius.inner, style: .continuous))
        .onTapGesture {
            openConversation(conversation.id)
        }
        .contextMenu {
            conversationMenu(conversation)
        }
    }

    @ViewBuilder
    private func conversationMenu(_ conversation: ChatConversation) -> some View {
        Button {
            openConversation(conversation.id)
        } label: {
            Label(strings.open, systemImage: "arrow.up.forward.square")
        }

        Button {
            forkConversation(conversation.id)
        } label: {
            Label(strings.chatFork, systemImage: "arrow.branch")
        }

        Button {
            beginRename(conversation)
        } label: {
            Label(strings.chatRename, systemImage: "pencil")
        }

        Menu {
            groupMenuItems(conversation)
        } label: {
            Label(strings.chatMoveToGroup, systemImage: "folder")
        }

        Divider()

        Button(role: .destructive) {
            chat.deleteConversation(id: conversation.id)
            if conversation.id == chat.activeConversationID {
                resetDraft()
            }
        } label: {
            Label(strings.chatDelete, systemImage: "trash")
        }
    }

    @ViewBuilder
    private func groupMenuItems(_ conversation: ChatConversation) -> some View {
        ForEach(chat.groupNames.filter { $0 != conversation.group }, id: \.self) { name in
            Button(name) {
                chat.setConversationGroup(id: conversation.id, group: name)
            }
        }

        Button {
            beginNewGroup(conversation)
        } label: {
            Label(strings.chatNewGroup, systemImage: "plus")
        }

        if !conversation.group.isEmpty {
            Button(strings.chatUngrouped) {
                chat.setConversationGroup(id: conversation.id, group: "")
            }
        }
    }

    // MARK: - Messages

    private var lastAssistantMessageID: UUID? {
        chat.messages.last(where: { !$0.isUser })?.id
    }

    private var messageList: some View {
        GeometryReader { viewport in
            let viewportFrame = viewport.frame(in: .global)

            ScrollViewReader { proxy in
                ZStack(alignment: .bottom) {
                    // No scroll indicators: the overlay scroller drew
                    // wide on the trailing edge, right over the action
                    // row under the last bubble (retry/copy buttons).
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(chat.messages) { message in
                                messageRow(
                                    message,
                                    isLastAssistant: message.id == lastAssistantMessageID
                                )
                                .id(message.id)
                            }

                            if chat.isResponding {
                                thinkingRow
                            }

                            // Bottom sentinel: reports (via preference)
                            // whether the end of the list is in view.
                            // A small tolerance keeps the button hidden
                            // while a streaming reply grows the content.
                            Color.clear
                                .frame(height: 1)
                                .id("chat-bottom")
                                .background {
                                    GeometryReader { geo in
                                        let frame = geo.frame(in: .global)
                                        let visible =
                                            frame.minY <= viewportFrame.maxY + 24
                                            && frame.maxY >= viewportFrame.minY
                                        Color.clear.preference(
                                            key: ChatBottomSentinelKey.self,
                                            value: visible
                                        )
                                    }
                                }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: .infinity)
                    .onChange(of: chat.messages.count) { _, _ in
                        // Follow new content only when already at the
                        // bottom or when the user just sent a message —
                        // don't yank someone reading older messages.
                        if isNearBottom || chat.messages.last?.isUser == true {
                            scrollToBottom(proxy)
                        }
                    }
                    .onChange(of: chat.isResponding) { _, responding in
                        if responding, isNearBottom {
                            scrollToBottom(proxy)
                        }
                    }
                    .onChange(of: chat.messages.last?.text ?? "") { _, _ in
                        if chat.isResponding, isNearBottom {
                            scrollToBottom(proxy)
                        }
                    }
                    .onAppear {
                        scrollToBottom(proxy)
                    }

                    if !isNearBottom, !chat.messages.isEmpty {
                        Button {
                            isNearBottom = true
                            scrollToBottom(proxy)
                        } label: {
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(Circle().fill(.ultraThinMaterial))
                                .overlay {
                                    Circle().strokeBorder(
                                        Color.white.opacity(0.28), lineWidth: 1)
                                }
                                .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
                                .contentShape(Circle())
                        }
                        .buttonStyle(RafPressButtonStyle(scale: 0.9))
                        .help(strings.chatScrollToBottom)
                        .accessibilityLabel(strings.chatScrollToBottom)
                        .padding(.bottom, 10)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(RafAnimation.snappy, value: isNearBottom)
                .onPreferenceChange(ChatBottomSentinelKey.self) { visible in
                    isNearBottom = visible
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.2)) {
            proxy.scrollTo("chat-bottom", anchor: .bottom)
        }
    }

    @ViewBuilder
    private func messageRow(
        _ message: IntelligenceChatMessage,
        isLastAssistant: Bool = false
    ) -> some View {
        let isError = message.text == "__chat_error__"
        let text = isError ? strings.intelligenceChatError : message.text
        let isEditingUserMessage = message.isUser && editingMessageID == message.id

        if message.isUser {
            // Right-aligned: a single leading spacer pushes the bubble to
            // the trailing edge. (A spacer on both sides would center it.)
            // Under the bubble sits the action row (copy, edit, resend);
            // while editing, the bubble text becomes a field and the row
            // becomes Cancel / Send.
            VStack(alignment: .trailing, spacing: 5) {
                HStack(alignment: .top, spacing: 6) {
                    Spacer(minLength: 32)

                    VStack(alignment: .trailing, spacing: 4) {
                        if isEditingUserMessage {
                            TextField(strings.chatEditMessage, text: $editingText, axis: .vertical)
                                .textFieldStyle(.plain)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white)
                                .focused($editingFocused)
                                .onSubmit { saveEditing() }
                                .onExitCommand { cancelEditing() }
                                .onAppear { editingFocused = true }
                                .frame(minWidth: 140)
                        } else {
                            Text(text)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.white)
                                .textSelection(.enabled)
                        }

                        if !message.attachmentNames.isEmpty {
                            ForEach(message.attachmentNames, id: \.self) { name in
                                Label(name, systemImage: "paperclip")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .foregroundStyle(Color.white.opacity(0.9))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.white.opacity(0.18)))
                            }
                        }
                    }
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
                        .fill(intelligenceGradient)
                        .shadow(color: Color(red: 0.45, green: 0.35, blue: 0.98).opacity(0.35), radius: 8, y: 3)
                    }
                    .overlay {
                        UnevenRoundedRectangle(
                            topLeadingRadius: 16,
                            bottomLeadingRadius: 16,
                            bottomTrailingRadius: 4,
                            topTrailingRadius: 16,
                            style: .continuous
                        )
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                    }
                    .frame(maxWidth: 320, alignment: .trailing)
                }

                if isEditingUserMessage {
                    HStack(spacing: 6) {
                        Button(strings.chatCancel) {
                            cancelEditing()
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.white.opacity(0.10)))

                        Button {
                            saveEditing()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 9, weight: .bold))
                                Text(strings.intelligenceChatSend)
                            }
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(intelligenceGradient))
                        }
                        .buttonStyle(RafPressButtonStyle(scale: 0.92))
                        .disabled(
                            editingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || appleUnavailable || chat.isResponding)
                    }
                    .padding(.trailing, 2)
                } else {
                    HStack(spacing: 6) {
                        if !message.text.isEmpty {
                            messageActionButton(
                                systemImage: copiedMessageID == message.id ? "checkmark" : "doc.on.doc",
                                help: copiedMessageID == message.id ? strings.copied : strings.copy
                            ) {
                                copyMessage(message)
                            }
                        }

                        messageActionButton(
                            systemImage: "pencil",
                            help: strings.chatEdit
                        ) {
                            beginEditing(message)
                        }
                        .disabled(appleUnavailable || chat.isResponding)

                        messageActionButton(
                            systemImage: "arrow.clockwise",
                            help: strings.chatResend
                        ) {
                            retryUserMessage(message)
                        }
                        .disabled(appleUnavailable || chat.isResponding)
                    }
                    .padding(.trailing, 2)
                }
            }
            .contextMenu {
                Button {
                    copyMessage(message)
                } label: {
                    Label(strings.copy, systemImage: "doc.on.doc")
                }

                Button {
                    beginEditing(message)
                } label: {
                    Label(strings.chatEdit, systemImage: "pencil")
                }
                .disabled(appleUnavailable || chat.isResponding)

                Button {
                    retryUserMessage(message)
                } label: {
                    Label(strings.chatResend, systemImage: "arrow.clockwise")
                }
                .disabled(appleUnavailable || chat.isResponding)

                forkHereButton(message)
            }
        } else {
            HStack(alignment: .top, spacing: 6) {
                // Bubble with its action row underneath (copy, and
                // regenerate on the last reply).
                VStack(alignment: .leading, spacing: 5) {
                    if !message.toolCalls.isEmpty {
                        toolCallsSection(message.id, message.toolCalls)
                    }

                    if !message.text.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(
                                Array(Self.markdownSegments(text).enumerated()),
                                id: \.offset
                            ) { _, segment in
                                switch segment {
                                case .text(let segmentText):
                                    markdownText(segmentText)
                                        .textSelection(.enabled)

                                case .code(let language, let code):
                                    ChatCodeBlockView(
                                        language: language,
                                        code: code,
                                        copyTitle: strings.copy,
                                        onCopied: onCopied
                                    )
                                }
                            }
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(
                            isError
                                ? Color(red: 1.0, green: 0.5, blue: 0.5)
                                : Color.white.opacity(0.92)
                        )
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
                            .fill(
                                isError
                                    ? AnyShapeStyle(
                                        LinearGradient(
                                            colors: [Color.red.opacity(0.20), Color.red.opacity(0.10)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
                                    : AnyShapeStyle(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.10), Color.white.opacity(0.045)],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
                            )
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                        }
                        .overlay {
                            UnevenRoundedRectangle(
                                topLeadingRadius: 16,
                                bottomLeadingRadius: 4,
                                bottomTrailingRadius: 16,
                                topTrailingRadius: 16,
                                style: .continuous
                            )
                            .strokeBorder(isError ? Color.red.opacity(0.30) : Color.white.opacity(0.09), lineWidth: 1)
                        }
                        .frame(maxWidth: 320, alignment: .leading)
                    }

                    if !message.text.isEmpty {
                        HStack(spacing: 6) {
                            if !isError {
                                messageActionButton(
                                    systemImage: copiedMessageID == message.id ? "checkmark" : "doc.on.doc",
                                    help: copiedMessageID == message.id ? strings.copied : strings.copy
                                ) {
                                    copyMessage(message)
                                }
                            }

                            if isLastAssistant {
                                messageActionButton(
                                    systemImage: "arrow.clockwise",
                                    help: strings.chatRegenerate
                                ) {
                                    regenerateLastReply()
                                }
                                .disabled(appleUnavailable || chat.isResponding)
                            }
                        }
                        .padding(.leading, 2)
                    }
                }

                Spacer(minLength: 0)
            }
            .contextMenu {
                if !isError {
                    Button {
                        copyMessage(message)
                    } label: {
                        Label(strings.copy, systemImage: "doc.on.doc")
                    }
                }

                if isLastAssistant {
                    Button {
                        regenerateLastReply()
                    } label: {
                        Label(strings.chatRegenerate, systemImage: "arrow.clockwise")
                    }
                    .disabled(appleUnavailable || chat.isResponding)
                }

                forkHereButton(message)
            }
        }
    }

    private func markdownText(_ raw: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: raw,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(raw)
    }

    /// Splits a message into Markdown text and fenced code blocks
    /// (```lang … ```). An unclosed fence runs to the end of the text.
    static func markdownSegments(_ raw: String) -> [ChatMarkdownSegment] {
        var segments: [ChatMarkdownSegment] = []
        var pendingText: [String] = []

        func flushText() {
            let joined = pendingText.joined(separator: "\n")
            // Blank lines around a fence belong to neither segment.
            let trimmed = joined.trimmingCharacters(in: .newlines)
            if !trimmed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                segments.append(.text(trimmed))
            }
            pendingText = []
        }

        let lines = raw.components(separatedBy: "\n")
        var index = 0
        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("```") else {
                pendingText.append(line)
                index += 1
                continue
            }

            flushText()
            let language = String(trimmed.dropFirst(3))
                .trimmingCharacters(in: .whitespaces)
            index += 1

            var codeLines: [String] = []
            while index < lines.count {
                let codeLine = lines[index]
                index += 1
                if codeLine.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    break
                }
                codeLines.append(codeLine)
            }
            segments.append(.code(language: language, code: codeLines.joined(separator: "\n")))
        }
        flushText()

        return segments.isEmpty ? [.text(raw)] : segments
    }

    /// Small icon-only button in the action row under a response
    /// (the label lives in the tooltip only).
    private func messageActionButton(
        systemImage: String,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        RafIconButton(
            systemImage: systemImage,
            size: 20,
            iconSize: 9,
            isActive: systemImage == "checkmark",
            tint: Color.white.opacity(0.65),
            help: help,
            action: action
        )
    }

    // MARK: - Tool calls (above the bubble)

    /// The tool invocations behind this reply, hidden behind a single
    /// compact dropdown pill by default — the chat stays clean and
    /// the calls only appear when the user opens the dropdown. Inside,
    /// each call keeps its own collapsible arguments/result detail.
    @ViewBuilder
    private func toolCallsSection(_ messageID: UUID, _ records: [ChatToolCallRecord]) -> some View {
        let expanded = expandedToolSectionIDs.contains(messageID)
        let isRunning = records.contains(where: \.isRunning)

        VStack(alignment: .leading, spacing: 4) {
            Button {
                if expanded {
                    expandedToolSectionIDs.remove(messageID)
                } else {
                    expandedToolSectionIDs.insert(messageID)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wrench.and.screwdriver")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))

                    Text(strings.chatToolCalls(records.count))
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.55))

                    if isRunning {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white.opacity(0.6))
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background {
                    Capsule().fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.07), Color.white.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
                .overlay {
                    Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                }
                .contentShape(Capsule())
            }
            .buttonStyle(RafPressButtonStyle(scale: 0.97))

            if expanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(records) { record in
                        toolCallRow(record)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: 320, alignment: .leading)
        .animation(RafAnimation.snappy, value: expandedToolSectionIDs)
        .animation(RafAnimation.snappy, value: expandedToolCallIDs)
    }

    private func toolCallRow(_ record: ChatToolCallRecord) -> some View {
        let expanded = expandedToolCallIDs.contains(record.id)

        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if expanded {
                    expandedToolCallIDs.remove(record.id)
                } else {
                    expandedToolCallIDs.insert(record.id)
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "wrench.and.screwdriver")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.7))

                    Text(record.name)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.9))

                    if !record.summary.isEmpty {
                        Text(record.summary)
                            .font(.system(size: 9.5))
                            .foregroundStyle(Color.white.opacity(0.5))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 4)

                    if record.isRunning {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(.white.opacity(0.7))
                    } else if record.isError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Color(red: 1.0, green: 0.55, blue: 0.5))
                    } else {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color(red: 0.45, green: 0.85, blue: 0.5))
                    }

                    if let milliseconds = record.durationMilliseconds {
                        Text("\(milliseconds) ms")
                            .font(.system(size: 8.5))
                            .foregroundStyle(Color.white.opacity(0.35))
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                toolCallDetail(title: strings.chatToolArguments, body: record.argumentsDetail)
                toolCallDetail(
                    title: strings.chatToolResult,
                    body: record.resultDetail ?? strings.chatToolRunning
                )
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: RafRadius.chip, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.07), Color.white.opacity(0.03)], startPoint: .topLeading,
                        endPoint: .bottomTrailing)
                )
                .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: RafRadius.chip, style: .continuous)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
        }
        .frame(maxWidth: 320, alignment: .leading)
    }

    private func toolCallDetail(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.45))
                .textCase(.uppercase)

            ScrollView(.vertical, showsIndicators: false) {
                Text(body)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.8))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            // A ScrollView always fills the height it is offered, so a
            // plain maxHeight cap left a tall empty gap under short
            // bodies (the arguments block). Size the scroller to the
            // estimated wrapped line count instead, capped at 140pt.
            .frame(height: Self.toolCallDetailHeight(for: body))
        }
    }

    /// Estimated height of a monospaced detail body (~44 characters
    /// per wrapped line at the bubble width, ~13pt per line).
    static func toolCallDetailHeight(for body: String) -> CGFloat {
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
            .reduce(0) { total, line in
                total + max(1, Int(ceil(Double(max(line.count, 1)) / 44.0)))
            }
        return min(140, CGFloat(max(lines, 1)) * 13 + 2)
    }

    private func copyMessage(_ message: IntelligenceChatMessage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(message.text, forType: .string)
        onCopied()

        let messageID = message.id
        copiedMessageID = messageID
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if copiedMessageID == messageID {
                copiedMessageID = nil
            }
        }
    }

    private func regenerateLastReply() {
        guard !appleUnavailable, !chat.isResponding else { return }
        Task { @MainActor in
            await chat.regenerateLastReply(configuration: configuration)
        }
    }

    /// Re-sends one of the user's messages as-is (everything after it
    /// is discarded by the controller and it is answered fresh).
    private func retryUserMessage(_ message: IntelligenceChatMessage) {
        guard !appleUnavailable, !chat.isResponding else { return }
        let messageID = message.id
        Task { @MainActor in
            await chat.retryUserMessage(id: messageID, configuration: configuration)
        }
    }

    /// Opens the inline editor for a user message, prefilled with its
    /// current text.
    private func beginEditing(_ message: IntelligenceChatMessage) {
        guard !chat.isResponding else { return }
        editingMessageID = message.id
        editingText = message.text
        editingFocused = true
    }

    private func cancelEditing() {
        editingMessageID = nil
        editingText = ""
        editingFocused = false
    }

    /// Saves the edited text and re-sends the message: the controller
    /// swaps the text in place, drops everything after it, and asks
    /// the model again.
    private func saveEditing() {
        guard let messageID = editingMessageID,
            !appleUnavailable, !chat.isResponding,
            !editingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }
        let newText = editingText
        editingMessageID = nil
        editingText = ""
        editingFocused = false
        Task { @MainActor in
            await chat.editUserMessage(id: messageID, newText: newText, configuration: configuration)
        }
    }

    private func forkHereButton(_ message: IntelligenceChatMessage) -> some View {
        Button {
            chat.forkActiveConversation(atMessageID: message.id)
            resetDraft()
            showingHistory = false
            inputFocused = true
        } label: {
            Label(strings.chatForkHere, systemImage: "arrow.branch")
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
            .fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.10), Color.white.opacity(0.045)], startPoint: .topLeading,
                    endPoint: .bottomTrailing)
            )
            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
        }
        .overlay {
            UnevenRoundedRectangle(
                topLeadingRadius: 16,
                bottomLeadingRadius: 4,
                bottomTrailingRadius: 16,
                topTrailingRadius: 16,
                style: .continuous
            )
            .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
        }
    }

    // MARK: - Attachments

    private var attachmentRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(attachments) { attachment in
                    attachmentChip(attachment)
                }
            }
        }
        .frame(height: 26)
    }

    private func attachmentChip(_ attachment: ChatAttachment) -> some View {
        HStack(spacing: 5) {
            Image(
                systemName: attachment.isDirectory ? "folder" : (attachment.isImage ? "photo" : "doc")
            )
            .font(.system(size: 9.5, weight: .semibold))
            .foregroundStyle(Color.accentColor)

            Text(attachment.name)
                .lineLimit(1)
                .truncationMode(.middle)

            if attachment.isExtracting {
                ProgressView()
                    .controlSize(.mini)
                    .tint(.white)
            } else {
                Button {
                    attachments.removeAll { $0.id == attachment.id }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .contentShape(Rectangle())
                }
                .buttonStyle(RafPressButtonStyle(scale: 0.85))
                .help(strings.chatRemoveAttachment)
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Color.white.opacity(0.9))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background {
            Capsule().fill(
                LinearGradient(
                    colors: [Color.accentColor.opacity(0.18), Color.white.opacity(0.06)], startPoint: .topLeading,
                    endPoint: .bottomTrailing)
            )
        }
        .overlay {
            Capsule().strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var chatDropOverlay: some View {
        if isChatDropTargeted {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color.accentColor.opacity(0.10))

                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(LinearGradient.rafAccent, lineWidth: 1.5)
                    .shadow(color: Color.accentColor.opacity(0.4), radius: 10)

                Label(strings.chatDropToAttach, systemImage: "tray.and.arrow.down")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background {
                        Capsule().fill(
                            LinearGradient(
                                colors: [Color.black.opacity(0.65), Color.black.opacity(0.45)], startPoint: .topLeading,
                                endPoint: .bottomTrailing)
                        )
                    }
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                    }
            }
            .padding(4)
            .allowsHitTesting(false)
            .transition(.opacity.combined(with: .scale(scale: 0.97)))
        }
    }

    /// Files dropped straight onto the chat area become attachments —
    /// they never enter the shelf. (The shelf's own drop handles the rest
    /// of the island; this nested target only sees drops over the chat.)
    private func handleChatDrop(providers: [NSItemProvider]) -> Bool {
        guard !appleUnavailable else { return false }

        let fileProviders = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
        }
        if !fileProviders.isEmpty {
            for provider in fileProviders {
                provider.loadObject(ofClass: NSURL.self) { object, _ in
                    guard let url = object as? URL else { return }
                    DispatchQueue.main.async {
                        completeChatDrop(with: url)
                    }
                }
            }
            return true
        }

        if let imageProvider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(UTType.image.identifier)
        }) {
            imageProvider.loadDataRepresentation(
                forTypeIdentifier: UTType.image.identifier
            ) { data, _ in
                guard let data else { return }
                DispatchQueue.main.async {
                    let url = ChatAttachmentStore.droppedImageURL()
                    guard (try? data.write(to: url)) != nil else { return }
                    completeChatDrop(with: url)
                }
            }
            return true
        }

        return false
    }

    private func completeChatDrop(with url: URL) {
        if showingHistory {
            showingHistory = false
        }
        addAttachment(url)
        inputFocused = true
    }

    private func attachFiles() {
        let panel = NSOpenPanel()
        panel.title = strings.chatAttachFile
        panel.allowsMultipleSelection = true
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.resolvesAliases = true

        guard panel.runModal() == .OK else { return }

        for url in panel.urls {
            addAttachment(url)
        }
        inputFocused = true
    }

    private func addAttachment(_ url: URL) {
        var attachment = ChatAttachment(url: url)

        if attachment.isDirectory {
            // Folders are researched by the model with tools; there is
            // no upfront text extraction (or spinner) for them.
            attachment.isExtracting = false
            attachments.append(attachment)
            return
        }

        // One shared extraction task: the chip spinner, and the send
        // queue if the user sends before it finishes, await the same work.
        let extraction = Task { await ChatAttachmentExtractor.extractText(from: url) }
        attachment.extractionTask = extraction
        attachments.append(attachment)
        let attachmentID = attachment.id

        Task { @MainActor in
            let extracted = await extraction.value
            if let index = attachments.firstIndex(where: { $0.id == attachmentID }) {
                attachments[index].extractedText = extracted
                attachments[index].isExtracting = false
                attachments[index].extractionTask = nil
            }
        }
    }

    // MARK: - Input

    private var inputRow: some View {
        HStack(spacing: 6) {
            Button {
                attachFiles()
            } label: {
                Image(systemName: "paperclip")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.7))
                    .frame(width: 26, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(RafPressButtonStyle(scale: 0.9))
            .disabled(appleUnavailable || chat.isResponding)
            .help(strings.chatAttachFile)

            TextField(inputPlaceholder, text: $draft)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.white)
                .focused($inputFocused)
                .disabled(appleUnavailable || chat.isResponding)
                .onSubmit(sendDraft)

            sendButton
        }
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.09), Color.white.opacity(0.04)], startPoint: .topLeading,
                        endPoint: .bottomTrailing)
                )
                .shadow(color: .black.opacity(inputFocused ? 0.22 : 0.12), radius: inputFocused ? 10 : 6, y: 2)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 19, style: .continuous)
                .strokeBorder(
                    inputFocused ? Color.accentColor.opacity(0.55) : Color.white.opacity(0.12),
                    lineWidth: inputFocused ? 1.25 : 1)
        }
        .animation(RafAnimation.snappy, value: inputFocused)
    }

    private var sendButton: some View {
        Button {
            sendDraft()
        } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(
                    Circle()
                        .fill(intelligenceGradient)
                        .shadow(color: Color(red: 0.45, green: 0.35, blue: 0.98).opacity(0.4), radius: 6, y: 2)
                )
                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(RafPressButtonStyle(scale: 0.88))
        .opacity(canSend ? 1 : 0.35)
        .animation(RafAnimation.snappy, value: canSend)
        .disabled(!canSend)
        .help(strings.intelligenceChatSend)
        .accessibilityLabel(strings.intelligenceChatSend)
    }

    // MARK: - Actions

    private func resetDraft() {
        draft = ""
        attachments = []
        cancelEditing()
    }

    private func startNewChat() {
        chat.newChat()
        resetDraft()
        showingHistory = false
        inputFocused = true
    }

    private func openConversation(_ id: UUID) {
        chat.openConversation(id: id)
        resetDraft()
        showingHistory = false
        inputFocused = true
    }

    private func forkConversation(_ id: UUID) {
        chat.forkConversation(id: id)
        resetDraft()
        showingHistory = false
        inputFocused = true
    }

    private func beginRename(_ conversation: ChatConversation) {
        renameTargetID = conversation.id
        renameText = conversation.title
    }

    private func beginNewGroup(_ conversation: ChatConversation) {
        newGroupTargetID = conversation.id
        newGroupText = ""
    }

    private func sendDraft() {
        startSend(draft)
    }

    private func startSend(_ rawText: String) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = attachments
        let canStart =
            !appleUnavailable
            && !chat.isResponding
            && (!trimmed.isEmpty || !files.isEmpty)
        guard canStart else { return }

        draft = ""
        attachments = []
        Task { @MainActor in
            await chat.send(trimmed, attachments: files, configuration: configuration)
        }
    }
}

/// Invisible AppKit view behind the chat resize grip that owns the
/// up/down cursor. SwiftUI's `onHover` was unreliable here: when the
/// panel height changed (open/close animation, or the drag itself
/// moving the grip under a stationary cursor) the enter event could
/// be missed and the cursor stayed an arrow. A tracking area plus a
/// cursor rect is recomputed by AppKit whenever bounds change, so
/// the resize cursor shows whenever the pointer is over the grip.
private struct ResizeCursorView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        ResizeTrackingView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    /// Take the full proposed size (the grip's bounds). The default
    /// implementation reports the plain NSView's fitting size —
    /// zero — which left the tracking view 0×0: no tracking area, no
    /// cursor rect, and the resize cursor never appeared at all.
    func sizeThatFits(
        _ proposal: ProposedViewSize,
        in nsView: NSView,
        context: Context
    ) -> CGSize? {
        CGSize(width: proposal.width ?? 0, height: proposal.height ?? 0)
    }

    private final class ResizeTrackingView: NSView {
        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            for area in trackingAreas { removeTrackingArea(area) }
            addTrackingArea(
                NSTrackingArea(
                    rect: bounds,
                    options: [.mouseEnteredAndExited, .mouseMoved, .cursorUpdate, .activeAlways],
                    owner: self,
                    userInfo: nil))
            window?.invalidateCursorRects(for: self)
        }

        override func resetCursorRects() {
            super.resetCursorRects()
            addCursorRect(bounds, cursor: .resizeUpDown)
        }

        override func mouseEntered(with event: NSEvent) {
            NSCursor.resizeUpDown.set()
        }

        override func mouseMoved(with event: NSEvent) {
            NSCursor.resizeUpDown.set()
        }

        override func cursorUpdate(with event: NSEvent) {
            NSCursor.resizeUpDown.set()
        }

        override func mouseExited(with event: NSEvent) {
            NSCursor.arrow.set()
        }
    }
}

/// A fenced code block inside an assistant bubble: language label,
/// one-tap copy button (with a brief checkmark), and horizontally
/// scrollable monospaced code.
private struct ChatCodeBlockView: View {
    let language: String
    let code: String
    let copyTitle: String
    let onCopied: () -> Void

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                if !language.isEmpty {
                    Text(language)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                    onCopied()
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 1_400_000_000)
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(copied ? 1 : 0.6))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(RafPressButtonStyle(scale: 0.9))
                .help(copyTitle)
                .accessibilityLabel(copyTitle)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.95))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: RafRadius.chip, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color.black.opacity(0.45), Color.black.opacity(0.28)], startPoint: .topLeading,
                        endPoint: .bottomTrailing)
                )
        }
        .overlay {
            RoundedRectangle(cornerRadius: RafRadius.chip, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
