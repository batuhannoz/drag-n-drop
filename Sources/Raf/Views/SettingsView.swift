import AppKit
import SwiftUI

/// Settings window content. Everything that used to crowd the status item
/// menu lives here, grouped by topic in tabs.
struct SettingsView: View {
    @ObservedObject var model: ShelfModel
    @ObservedObject var clipboard: ClipboardHistoryController
    let onClearClipboardHistory: () -> Void
    let onCheckForUpdates: () -> Void
    let onShowHelp: () -> Void
    let onShowOnboarding: () -> Void

    @State private var isTestingLLMConnection = false
    @State private var llmConnectionStatus: Bool?

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label(model.strings.generalSettingsTitle, systemImage: "gearshape")
                }

            appearanceTab
                .tabItem {
                    Label(model.strings.appearanceSettingsTitle, systemImage: "paintpalette")
                }

            musicTab
                .tabItem {
                    Label(model.strings.musicSettingsTitle, systemImage: "music.note")
                }

            clipboardTab
                .tabItem {
                    Label(model.strings.clipboardSettingsTitle, systemImage: "list.clipboard")
                }

            intelligenceTab
                .tabItem {
                    Label(model.strings.intelligenceSettingsTitle, systemImage: "sparkles")
                }

            aboutTab
                .tabItem {
                    Label(model.strings.aboutSettingsTitle, systemImage: "info.circle")
                }
        }
        .frame(width: 560, height: 420)
        .tint(Color.accentColor)
    }

    // MARK: - Tabs

    private var generalTab: some View {
        Form {
            Section {
                Picker(model.strings.languageSetting, selection: languageBinding) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                Toggle(
                    model.strings.launchAtLoginMenuTitle,
                    isOn: Binding(
                        get: { model.launchAtLoginEnabled },
                        set: { model.setLaunchAtLoginEnabled($0) }
                    )
                )
            }

            Section {
                Toggle(
                    model.strings.globalHotkeyMenuTitle,
                    isOn: Binding(
                        get: { model.globalHotkeyEnabled },
                        set: { model.setGlobalHotkeyEnabled($0) }
                    )
                )
                Toggle(
                    model.strings.quickPasteMenuTitle,
                    isOn: Binding(
                        get: { model.quickPasteEnabled },
                        set: { model.setQuickPasteEnabled($0) }
                    )
                )
                Toggle(
                    model.strings.hideDuringPresentationMenuTitle,
                    isOn: Binding(
                        get: { model.hideDuringPresentation },
                        set: { model.setHideDuringPresentation($0) }
                    )
                )
                Toggle(
                    model.strings.dropRingToggleTitle,
                    isOn: Binding(
                        get: { model.dropRingEnabled },
                        set: { model.setDropRingEnabled($0) }
                    )
                )
                Picker(model.strings.multiMonitorMenuTitle, selection: multiMonitorBinding) {
                    Text(model.strings.followCursorScreen).tag(MultiMonitorBehavior.followCursor)
                    Text(model.strings.primaryScreenOnly).tag(MultiMonitorBehavior.primaryOnly)
                }
            }

            Section(model.strings.headerToolsSectionTitle) {
                ForEach(HeaderTool.allCases.filter { $0 != .dropArea }, id: \.self) { tool in
                    Toggle(
                        tool.title(strings: model.strings),
                        isOn: Binding(
                            get: { model.isHeaderToolEnabled(tool) },
                            set: { model.setHeaderToolEnabled(tool, enabled: $0) }
                        )
                    )
                }
            }
        }
        .formStyle(.grouped)
    }

    private var appearanceTab: some View {
        Form {
            Section {
                Picker(model.strings.appearanceSettingsTitle, selection: appearanceBinding) {
                    Text(model.strings.pureBlack).tag(IslandAppearance.pureBlack)
                    Text(model.strings.frostedGlass).tag(IslandAppearance.frostedGlass)
                    if #available(macOS 26.0, *) {
                        Text(model.strings.liquidGlass).tag(IslandAppearance.liquidGlass)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            } header: {
                Text(model.strings.appearanceSettingsTitle)
            }

            Section {
                Picker(model.strings.layoutModeTitle, selection: layoutModeBinding) {
                    Text(model.strings.layoutAuto).tag(ClosedIslandLayoutMode.auto)
                    Text(model.strings.layoutCustom).tag(ClosedIslandLayoutMode.custom)
                }
                .pickerStyle(.segmented)

                if model.closedIslandLayoutMode == .auto {
                    let geometry = model.closedIslandGeometry
                    Text(
                        model.strings.autoLayoutValuesText(
                            width: Int(geometry.wingWidth.rounded()),
                            inset: Int(geometry.outerInset.rounded()),
                            spacing: Int(geometry.widgetSpacing.rounded())
                        )
                    )
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                } else {
                    NumericFieldRow(
                        title: model.strings.wingWidthTitle,
                        unit: "pt",
                        range: 0...160,
                        value: Binding(
                            get: { model.closedWingWidth },
                            set: { model.setClosedWingWidth($0) }
                        )
                    )

                    NumericFieldRow(
                        title: model.strings.wingOuterInsetTitle,
                        unit: "pt",
                        range: 0...28,
                        value: Binding(
                            get: { model.closedWingPadding },
                            set: { model.setClosedWingPadding($0) }
                        )
                    )

                    NumericFieldRow(
                        title: model.strings.widgetSpacingTitle,
                        unit: "pt",
                        range: 0...24,
                        value: Binding(
                            get: { model.closedWidgetSpacing },
                            set: { model.setClosedWidgetSpacing($0) }
                        )
                    )

                    NumericFieldRow(
                        title: model.strings.closedIslandHeightTitle,
                        unit: "pt",
                        range: 0...96,
                        value: Binding(
                            get: { model.closedIslandHeight },
                            set: { model.setClosedIslandHeight($0) }
                        )
                    )
                }
            } header: {
                Text(model.strings.layoutModeTitle)
            } footer: {
                Text(
                    model.closedIslandLayoutMode == .auto
                        ? model.strings.layoutAutoDescription
                        : model.strings.layoutCustomDescription
                )
            }
        }
        .formStyle(.grouped)
    }

    private var musicTab: some View {
        Form {
            Toggle(
                model.strings.animateMusicMenuTitle,
                isOn: Binding(
                    get: { model.animateMusicVisualizer },
                    set: { model.setAnimateMusicVisualizer($0) }
                )
            )
            Toggle(
                model.strings.showMusicWhenClosedMenuTitle,
                isOn: Binding(
                    get: { model.showMusicWhenClosed },
                    set: { model.setShowMusicWhenClosed($0) }
                )
            )
            Toggle(
                model.strings.hideWhenFullScreenMenuTitle,
                isOn: Binding(
                    get: { model.hideWhenFullScreen },
                    set: { model.setHideWhenFullScreen($0) }
                )
            )

            Section(model.strings.closedIslandSettingsTitle) {
                Toggle(
                    model.strings.islandCatToggleTitle,
                    isOn: Binding(
                        get: { model.closedIslandCatEnabled },
                        set: { model.setClosedIslandCatEnabled($0) }
                    )
                )

                Picker(
                    model.strings.catColorTitle,
                    selection: Binding(
                        get: { model.catFurColor },
                        set: { model.setCatFurColor($0) }
                    )
                ) {
                    ForEach(CatFurColor.allCases, id: \.self) { color in
                        Text(color.title(strings: model.strings)).tag(color)
                    }
                }
                .disabled(!model.closedIslandCatEnabled)

                Picker(
                    model.strings.catOutfitTitle,
                    selection: Binding(
                        get: { model.catOutfitPreference },
                        set: { model.setCatOutfitPreference($0) }
                    )
                ) {
                    ForEach(CatOutfitPreference.allCases, id: \.self) { preference in
                        Text(preference.title(strings: model.strings)).tag(preference)
                    }
                }
                .disabled(!model.closedIslandCatEnabled)

                Toggle(
                    model.strings.catAmbientToggleTitle,
                    isOn: Binding(
                        get: { model.catAmbientEnabled },
                        set: { model.setCatAmbientEnabled($0) }
                    )
                )
                .disabled(!model.closedIslandCatEnabled)

                Picker(
                    model.strings.catAnimationIntensityTitle,
                    selection: Binding(
                        get: { model.catAnimationIntensity },
                        set: { model.setCatAnimationIntensity($0) }
                    )
                ) {
                    ForEach(CatAnimationIntensity.allCases, id: \.self) { intensity in
                        Text(intensity.title(strings: model.strings)).tag(intensity)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(!model.closedIslandCatEnabled)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(model.strings.islandCatTestButton)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(model.language == .turkish ? "Yürü" : "Walk") {
                            NotificationCenter.default.post(
                                name: .rafTriggerIslandCat,
                                object: IslandCatController.Action.walking
                            )
                        }
                        Button(model.language == .turkish ? "Yemek" : "Eat") {
                            NotificationCenter.default.post(
                                name: .rafTriggerIslandCat,
                                object: IslandCatController.Action.eating
                            )
                        }
                        Button(model.language == .turkish ? "Uyu" : "Sleep") {
                            NotificationCenter.default.post(
                                name: .rafTriggerIslandCat,
                                object: IslandCatController.Action.sleeping
                            )
                        }
                        Button(model.language == .turkish ? "Esne" : "Stretch") {
                            NotificationCenter.default.post(
                                name: .rafTriggerIslandCat,
                                object: IslandCatController.Action.stretching
                            )
                        }
                        Button(model.language == .turkish ? "Oyna" : "Play") {
                            NotificationCenter.default.post(
                                name: .rafTriggerIslandCat,
                                object: IslandCatController.Action.playing
                            )
                        }
                        Button(model.language == .turkish ? "Temizlen" : "Groom") {
                            NotificationCenter.default.post(
                                name: .rafTriggerIslandCat,
                                object: IslandCatController.Action.grooming
                            )
                        }
                    }

                    HStack(spacing: 6) {
                        Text(model.language == .turkish ? "Yeni Özellikler (Test)" : "New Features (Test)")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(model.language == .turkish ? "Dans" : "Dance") {
                            NotificationCenter.default.post(name: .rafTriggerIslandCatDance, object: nil)
                        }
                        Button(model.language == .turkish ? "Sev" : "Pet") {
                            NotificationCenter.default.post(name: .rafTriggerIslandCatPet, object: nil)
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!model.closedIslandCatEnabled)

                ForEach(Array(model.closedWidgetOrder.enumerated()), id: \.element) { index, widget in
                    let isEnabled = model.isClosedWidgetEnabled(widget)

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Toggle(
                                widget.title(strings: model.strings),
                                isOn: closedWidgetBinding(widget)
                            )

                            HStack(spacing: 4) {
                                Button {
                                    model.moveClosedWidget(widget, by: -1)
                                } label: {
                                    Image(systemName: "chevron.up")
                                }
                                .buttonStyle(.borderless)
                                .disabled(index == 0)
                                .help(model.strings.moveWidgetUp)

                                Button {
                                    model.moveClosedWidget(widget, by: 1)
                                } label: {
                                    Image(systemName: "chevron.down")
                                }
                                .buttonStyle(.borderless)
                                .disabled(index == model.closedWidgetOrder.count - 1)
                                .help(model.strings.moveWidgetDown)
                            }
                        }

                        Spacer(minLength: 8)

                        Picker(
                            model.strings.closedWingPlacement,
                            selection: closedWingBinding(widget)
                        ) {
                            Text(model.strings.closedWingLeft).tag(ClosedIslandWing.left)
                            Text(model.strings.closedWingRight).tag(ClosedIslandWing.right)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 170)
                        .disabled(!isEnabled)
                    }
                }

                Toggle(
                    model.strings.closedActivitiesCanOpenPeek,
                    isOn: Binding(
                        get: { model.closedActivitiesCanOpenPeek },
                        set: { model.setClosedActivitiesCanOpenPeek($0) }
                    )
                )

                Toggle(
                    model.strings.batteryOnlyWhenChargingOrLow,
                    isOn: Binding(
                        get: { model.batteryOnlyWhenChargingOrLow },
                        set: { model.setBatteryOnlyWhenChargingOrLow($0) }
                    )
                )
                .disabled(!model.isClosedWidgetEnabled(.battery))

                NumericFieldRow(
                    title: model.strings.batteryThresholdTitle,
                    unit: "%",
                    range: 5...90,
                    value: Binding(
                        get: { model.batteryLowThreshold },
                        set: { model.setBatteryLowThreshold($0) }
                    )
                )
                .disabled(
                    !model.isClosedWidgetEnabled(.battery)
                        || !model.batteryOnlyWhenChargingOrLow
                )

                Toggle(
                    model.strings.batteryShowPercentText,
                    isOn: Binding(
                        get: { model.batteryShowPercentText },
                        set: { model.setBatteryShowPercentText($0) }
                    )
                )
                .disabled(!model.isClosedWidgetEnabled(.battery))

                Picker(
                    model.strings.calendarLookaheadText(model.calendarLookaheadMinutes),
                    selection: Binding(
                        get: { model.calendarLookaheadMinutes },
                        set: { model.setCalendarLookaheadMinutes($0) }
                    )
                ) {
                    ForEach([30, 60, 120, 240, 720, 1440], id: \.self) { minutes in
                        Text(model.strings.calendarLookaheadText(minutes)).tag(minutes)
                    }
                }
                .disabled(!model.isClosedWidgetEnabled(.calendar))

                Picker(
                    model.strings.systemStatsRefreshInterval,
                    selection: Binding(
                        get: { model.systemStatsRefreshInterval },
                        set: { model.setSystemStatsRefreshInterval($0) }
                    )
                ) {
                    ForEach(SystemStatsRefreshInterval.allCases, id: \.self) { interval in
                        Text(interval.title(strings: model.strings)).tag(interval)
                    }
                }
                .disabled(
                    !model.isClosedWidgetEnabled(.cpu)
                        && !model.isClosedWidgetEnabled(.memory)
                        && !model.isClosedWidgetEnabled(.network))

                Text(model.strings.closedIslandNeedsPeekHint)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private var clipboardTab: some View {
        Form {
            LabeledContent(model.strings.clipboardHistoryTitle) {
                Text("\(clipboard.entries.count)")
            }
            Button(model.strings.clearClipboardHistoryMenuTitle) {
                onClearClipboardHistory()
            }
            .disabled(clipboard.entries.isEmpty)
        }
        .formStyle(.grouped)
    }

    private var intelligenceTab: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    Picker(model.strings.chatBackend, selection: chatBackendBinding) {
                        ForEach(ChatBackend.allCases, id: \.self) { backend in
                            Text(model.strings.chatBackendTitle(backend)).tag(backend)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    HStack(spacing: 12) {
                        backendIcon

                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.strings.chatBackendTitle(model.chatBackend))
                                .font(.system(size: 13, weight: .semibold))

                            Text(model.strings.chatBackendHint(model.chatBackend))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        if model.chatBackend == .appleIntelligence {
                            appleAvailabilityPill
                        }
                    }

                    if model.chatBackend == .appleIntelligence {
                        Text(model.strings.intelligenceDescription)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text(model.strings.chatBackend)
            }

            Section(model.strings.intelligenceNotificationsSectionTitle) {
                Toggle(
                    model.strings.claudeCodeActivityToggle,
                    isOn: Binding(
                        get: { model.claudeCodeActivityEnabled },
                        set: { model.setClaudeCodeActivityEnabled($0) }
                    )
                )

                Toggle(
                    model.strings.intelligenceCompletionSound,
                    isOn: Binding(
                        get: { model.intelligenceCompletionSoundEnabled },
                        set: { model.setIntelligenceCompletionSoundEnabled($0) }
                    )
                )
            }

            if model.chatBackend == .claudeCode {
                Section {
                    TextField(
                        model.strings.chatModelName,
                        text: llmModelNameBinding,
                        prompt: Text(model.strings.chatModelAutoPlaceholder)
                    )
                    .autocorrectionDisabled(true)

                    if let path = ClaudeCode.executableURL()?.path {
                        Text(path)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                    } else {
                        Label(model.strings.claudeCodeMissing, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Label("Claude Code", systemImage: "terminal")
                }
            }

            if model.chatBackend.isLocalServer {
                Section {
                    TextField(
                        model.strings.chatBaseURL,
                        text: llmBaseURLBinding,
                        prompt: Text(model.chatBackend.defaultBaseURL)
                    )
                    .autocorrectionDisabled(true)

                    TextField(
                        model.strings.chatModelName,
                        text: llmModelNameBinding,
                        prompt: Text(model.strings.chatModelAutoPlaceholder)
                    )
                    .autocorrectionDisabled(true)

                    HStack(spacing: 8) {
                        Button {
                            testLLMConnection()
                        } label: {
                            HStack(spacing: 6) {
                                if isTestingLLMConnection {
                                    ProgressView()
                                        .controlSize(.small)
                                } else {
                                    Image(systemName: "network")
                                }
                                Text(
                                    isTestingLLMConnection
                                        ? model.strings.llmTesting
                                        : model.strings.llmTestConnection
                                )
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(isTestingLLMConnection)

                        Button(model.strings.llmResetPreset) {
                            model.setLLMBaseURL(model.chatBackend.defaultBaseURL)
                            model.setLLMModelName(model.chatBackend.defaultModelName)
                        }
                        .buttonStyle(.bordered)
                        .disabled(isTestingLLMConnection)

                        Spacer(minLength: 8)

                        if let llmConnectionStatus {
                            llmStatusPill(connected: llmConnectionStatus)
                        }
                    }
                    .padding(.top, 2)
                } header: {
                    Label(model.strings.chatLocalServerTitle, systemImage: "server.rack")
                } footer: {
                    Text(model.strings.chatLocalLLMDescription)
                }
            }

            Section(model.strings.chatToolsFolderSectionTitle) {
                HStack(spacing: 8) {
                    Button(model.strings.chatToolsEnableAll) {
                        model.setAllChatToolsEnabled(true)
                    }
                    Button(model.strings.chatToolsDisableAll) {
                        model.setAllChatToolsEnabled(false)
                    }
                    Spacer(minLength: 8)
                }
                .controlSize(.small)

                ForEach(ChatFolderTools.toolNames, id: \.self) { name in
                    chatToolRow(name: name, description: ChatFolderTools.descriptions[name] ?? "")
                }
            }

            Section {
                ForEach(ChatComputerTools.toolNames, id: \.self) { name in
                    chatToolRow(
                        name: name, description: ChatComputerTools.descriptions[name] ?? "")
                }
            } header: {
                Text(model.strings.chatToolsComputerSectionTitle)
            } footer: {
                Text(model.strings.chatToolsFooter)
            }
        }
        .formStyle(.grouped)
        .onChange(of: model.chatBackend) { _, _ in
            llmConnectionStatus = nil
        }
        .onChange(of: model.llmBaseURL) { _, _ in
            llmConnectionStatus = nil
        }
        .onChange(of: model.llmModelName) { _, _ in
            llmConnectionStatus = nil
        }
    }

    /// One toggleable chat tool in the Intelligence settings: the
    /// tool's model-facing name plus its description (the same texts
    /// the model sees), so it is obvious what enabling it allows.
    private func chatToolRow(name: String, description: String) -> some View {
        Toggle(
            isOn: Binding(
                get: { model.isChatToolEnabled(name) },
                set: { model.setChatToolEnabled(name, enabled: $0) }
            )
        ) {
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                if !description.isEmpty {
                    Text(description)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .toggleStyle(.switch)
    }

    private var backendIcon: some View {
        Image(systemName: backendSymbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(backendTileColor)
                    .shadow(color: .black.opacity(0.18), radius: 5, y: 2)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            }
    }

    private var backendSymbol: String {
        switch model.chatBackend {
        case .appleIntelligence: return "sparkles"
        case .ollama: return "terminal"
        case .lmStudio: return "cpu"
        case .openAICompatible: return "network"
        case .claudeCode: return "asterisk"
        }
    }

    private var backendTileColor: Color {
        switch model.chatBackend {
        case .appleIntelligence: return Color(red: 0.45, green: 0.32, blue: 0.95)
        case .ollama: return Color(red: 0.16, green: 0.55, blue: 0.38)
        case .lmStudio: return Color(red: 0.20, green: 0.45, blue: 0.85)
        case .openAICompatible: return Color.secondary
        case .claudeCode: return Color(red: 0.85, green: 0.47, blue: 0.34)
        }
    }

    private var appleAvailabilityPill: some View {
        let isAvailable = AppleIntelligence.isAvailable
        return HStack(spacing: 5) {
            Circle()
                .fill(isAvailable ? Color.green : Color.red)
                .frame(width: 7, height: 7)

            Text(
                isAvailable
                    ? model.strings.intelligenceAvailable
                    : model.strings.intelligenceUnavailable
            )
            .font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(isAvailable ? Color.green : Color.red)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Capsule().fill((isAvailable ? Color.green : Color.red).opacity(0.12)))
    }

    private func llmStatusPill(connected: Bool) -> some View {
        let color = connected ? Color.green : Color.red
        return HStack(spacing: 5) {
            Image(
                systemName: connected
                    ? "checkmark.circle.fill"
                    : "xmark.octagon.fill"
            )
            Text(
                connected
                    ? model.strings.llmConnected
                    : model.strings.llmConnectionFailed
            )
            .lineLimit(2)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(color.opacity(0.12)))
    }

    private func testLLMConnection() {
        guard !isTestingLLMConnection else { return }
        isTestingLLMConnection = true
        llmConnectionStatus = nil
        let configuration = model.llmConfiguration
        Task { @MainActor in
            let connected = await LocalLLMClient.testConnection(configuration: configuration)
            llmConnectionStatus = connected
            isTestingLLMConnection = false
        }
    }

    private var aboutTab: some View {
        Form {
            LabeledContent("Raf") {
                Text(UpdateChecker.currentVersion)
                    .foregroundStyle(.secondary)
            }
            Toggle(
                model.strings.autoUpdateTitle,
                isOn: Binding(
                    get: { model.autoUpdateEnabled },
                    set: { model.setAutoUpdateEnabled($0) }
                )
            )
            Button(model.strings.checkForUpdates) {
                onCheckForUpdates()
            }
            Button(model.strings.howToUse) {
                onShowHelp()
            }
            Button(model.strings.showOnboardingAgain) {
                onShowOnboarding()
            }
            Button(model.strings.quit) {
                NSApp.terminate(nil)
            }

            // Developer credits, pinned to the bottom of About.
            LabeledContent(model.strings.developerTitle) {
                Text("Batuhan Özdemir")
                    .foregroundStyle(.secondary)
            }
            Button("github.com/batuhannoz") {
                if let url = URL(string: "https://github.com/batuhannoz") {
                    NSWorkspace.shared.open(url)
                }
            }
            Button("b.ozdmr23@gmail.com") {
                if let url = URL(string: "mailto:b.ozdmr23@gmail.com") {
                    NSWorkspace.shared.open(url)
                }
            }
            Text("© 2026 Batuhan Özdemir")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .formStyle(.grouped)
    }

    // MARK: - Bindings

    private var languageBinding: Binding<AppLanguage> {
        Binding(get: { model.language }, set: { model.setLanguage($0) })
    }

    private var appearanceBinding: Binding<IslandAppearance> {
        Binding(get: { model.appearance }, set: { model.setAppearance($0) })
    }

    private func closedWidgetBinding(_ widget: ClosedIslandWidget) -> Binding<Bool> {
        Binding(
            get: { model.isClosedWidgetEnabled(widget) },
            set: { model.setClosedWidgetEnabled(widget, enabled: $0) }
        )
    }

    private func closedWingBinding(_ widget: ClosedIslandWidget) -> Binding<ClosedIslandWing> {
        Binding(
            get: { model.closedWing(for: widget) },
            set: { model.setClosedWidgetWing(widget, wing: $0) }
        )
    }

    private var multiMonitorBinding: Binding<MultiMonitorBehavior> {
        Binding(get: { model.multiMonitorBehavior }, set: { model.setMultiMonitorBehavior($0) })
    }

    private var layoutModeBinding: Binding<ClosedIslandLayoutMode> {
        Binding(
            get: { model.closedIslandLayoutMode },
            set: { model.setClosedIslandLayoutMode($0) }
        )
    }

    private var chatBackendBinding: Binding<ChatBackend> {
        Binding(
            get: { model.chatBackend },
            set: { model.setChatBackend($0) }
        )
    }

    private var llmBaseURLBinding: Binding<String> {
        Binding(
            get: { model.llmBaseURL },
            set: { model.setLLMBaseURL($0) }
        )
    }

    private var llmModelNameBinding: Binding<String> {
        Binding(
            get: { model.llmModelName },
            set: { model.setLLMModelName($0) }
        )
    }
}

/// Numeric setting you type a value into (negatives accepted and clamped
/// to the allowed range) instead of using stepper arrows. Shared with the
/// onboarding flow.
struct NumericFieldRow: View {
    let title: String
    let unit: String
    let range: ClosedRange<Int>
    @Binding var value: Int

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack {
            Text(title)

            Spacer(minLength: 12)

            TextField("", text: $text)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.trailing)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 76)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background {
                    RoundedRectangle(cornerRadius: RafRadius.chip, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: RafRadius.chip, style: .continuous)
                        .strokeBorder(
                            focused ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.25),
                            lineWidth: focused ? 1.25 : 1)
                }
                .animation(RafAnimation.snappy, value: focused)
                .focused($focused)
                .onSubmit(commit)
                // Live-apply every valid keystroke so the change is visible
                // immediately, without waiting for Enter/focus loss. Invalid
                // partial input ("-", "") is ignored until a number forms;
                // the model setter clamps it to the allowed range.
                .onChange(of: text) { _, newText in
                    guard focused,
                        let parsed = Int(newText.trimmingCharacters(in: .whitespaces))
                    else { return }
                    value = min(range.upperBound, max(range.lowerBound, parsed))
                }
                .onChange(of: focused) { _, isFocused in
                    if !isFocused { commit() }
                }

            Text(unit)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .onAppear { text = String(value) }
        .onChange(of: value) { _, newValue in
            if !focused { text = String(newValue) }
        }
    }

    private func commit() {
        let parsed = Int(text.trimmingCharacters(in: .whitespaces)) ?? value
        let clamped = min(range.upperBound, max(range.lowerBound, parsed))
        value = clamped
        text = String(clamped)
    }
}
