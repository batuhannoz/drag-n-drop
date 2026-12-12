import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Chat panel inside Raf. Talks to Apple Intelligence or a local LLM
/// server (see `LLMConfiguration`), supports file attachments whose text
/// is extracted for the model, and keeps a persistent, groupable,
/// forkable chat history.
struct IntelligenceChatView: View {
    @ObservedObject var chat: IntelligenceChatController
    let strings: AppStrings
    let configuration: LLMConfiguration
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
        .padding(.vertical, 10)
        .frame(height: ShelfLayout.intelligenceChatHeight)
        .overlay { chatDropOverlay }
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
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(intelligenceGradient)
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
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(isActive ? 1 : 0.65))
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill(
                        Color.white.opacity(isActive ? 0.22 : 0.07)
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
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
                .buttonStyle(.plain)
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
        // Local backends also show the model picker row, so the empty
        // state compacts to fit the fixed chat height without clipping.
        let compact = !configuration.usesAppleIntelligence

        return VStack(spacing: compact ? 4 : 8) {
            Image(systemName: "sparkles")
                .font(.system(size: compact ? 12 : 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: compact ? 30 : 42, height: compact ? 30 : 42)
                .background(Circle().fill(intelligenceGradient))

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
                        Capsule().fill(Color.white.opacity(0.07))
                    }
                    .overlay {
                        Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                    }
                    .buttonStyle(.plain)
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
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.4))
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.06)))

                    Text(strings.chatNoHistory)
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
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
                            .contentShape(Rectangle())
                            .onDrop(
                                of: [Self.chatDragType],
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

    private static let chatDragTypeIdentifier = "com.batuhanoz.raf.chat-id"
    private static let chatDragType = UTType(exportedAs: chatDragTypeIdentifier)

    private func dragProvider(for conversation: ChatConversation) -> NSItemProvider {
        let exportURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(ChatHistoryStore.exportFilename(conversation))
        let markdown = ChatHistoryStore.exportMarkdown(conversation)
        try? markdown.write(to: exportURL, atomically: true, encoding: .utf8)

        let provider = NSItemProvider(object: exportURL as NSURL)
        provider.registerDataRepresentation(
            forTypeIdentifier: Self.chatDragTypeIdentifier,
            visibility: .ownProcess
        ) { completion in
            completion(Data(conversation.id.uuidString.utf8), nil)
            return nil
        }
        return provider
    }

    private func handleGroupDrop(providers: [NSItemProvider], targetGroup: String) -> Bool {
        guard
            let provider = providers.first(where: {
                $0.hasItemConformingToTypeIdentifier(Self.chatDragTypeIdentifier)
            })
        else {
            return false
        }
        provider.loadDataRepresentation(forTypeIdentifier: Self.chatDragTypeIdentifier) { data, _ in
            guard let data,
                let raw = String(data: data, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                let id = UUID(uuidString: raw)
            else { return }
            DispatchQueue.main.async {
                chat.setConversationGroup(id: id, group: targetGroup)
            }
        }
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
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(isActive ? 0.11 : 0.05))
        }
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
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

                VStack(alignment: .trailing, spacing: 4) {
                    Text(text)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.white)
                        .textSelection(.enabled)

                    if !message.attachmentNames.isEmpty {
                        ForEach(message.attachmentNames, id: \.self) { name in
                            Label(name, systemImage: "paperclip")
                                .font(.system(size: 9.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .lineLimit(1)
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
                    .fill(Color.accentColor)
                }
                .frame(maxWidth: 320, alignment: .trailing)
            }
            .contextMenu {
                forkHereButton(message)
            }
        } else {
            HStack(alignment: .top, spacing: 6) {
                markdownText(text)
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
                    .frame(maxWidth: 320, alignment: .leading)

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
            .contextMenu {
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
            .fill(Color.white.opacity(0.08))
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
            Image(systemName: attachment.isImage ? "photo" : "doc")
                .font(.system(size: 9.5, weight: .semibold))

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
                .buttonStyle(.plain)
                .help(strings.chatRemoveAttachment)
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Color.white.opacity(0.9))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill(Color.white.opacity(0.09)))
        .overlay {
            Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        }
    }

    @ViewBuilder
    private var chatDropOverlay: some View {
        if isChatDropTargeted {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))

                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(0.75), lineWidth: 1.5)

                Label(strings.chatDropToAttach, systemImage: "tray.and.arrow.down")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
            }
            .padding(4)
            .allowsHitTesting(false)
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
                    let url = FileManager.default.temporaryDirectory
                        .appendingPathComponent("RafChatDrop-\(UUID().uuidString).png")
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
        panel.canChooseDirectories = false
        panel.resolvesAliases = true

        guard panel.runModal() == .OK else { return }

        for url in panel.urls {
            addAttachment(url)
        }
        inputFocused = true
    }

    private func addAttachment(_ url: URL) {
        // One shared extraction task: the chip spinner, and the send
        // queue if the user sends before it finishes, await the same work.
        let extraction = Task { await ChatAttachmentExtractor.extractText(from: url) }
        var attachment = ChatAttachment(url: url)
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
            .buttonStyle(.plain)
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

    private func resetDraft() {
        draft = ""
        attachments = []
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
