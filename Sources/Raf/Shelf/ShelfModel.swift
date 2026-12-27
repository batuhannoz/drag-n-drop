import AppKit
import Combine
import Foundation

/// A titled slice of the displayed shelf items (one group, or everything
/// when grouping is off). An empty title means "no header row".
struct ShelfDisplaySection: Identifiable {
    let id: String
    let title: String
    let items: [ShelfItem]
}

/// Transient confirmation shown at the bottom of the shelf.
struct ShelfToast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let symbol: String
}

/// What the intelligence wing indicator is doing right now: a request
/// is in flight, or one just finished (shown briefly through the
/// mini cat's hearts/sleep so the user notices without opening the
/// island).
enum IntelligenceWingActivity: Equatable, Sendable {
    case none
    case working
    case finished(succeeded: Bool)
}

/// The data model behind the shelf.
///
/// All mutations happen on the main actor because they build AppKit icons and
/// persist immediately. File contents are never copied or moved: the shelf is
/// a lightweight, non-destructive staging area.
@MainActor
final class ShelfModel: ObservableObject {
    @Published private(set) var items: [ShelfItem] = []
    @Published private(set) var selectedIDs: Set<String> = []
    @Published var isDropTargeted = false
    @Published var isExpanded = false
    @Published var isMediaBarVisible = true
    @Published var isClipboardHistoryVisible = false
    @Published var topInset: CGFloat = ShelfLayout.minimumTopInset
    @Published var compactSize = CGSize(
        width: ShelfLayout.fallbackCompactWidth,
        height: ShelfLayout.minimumCompactHeight
    )
    @Published private(set) var toast: ShelfToast?

    /// The UI language. English by default; changeable from the status menu.
    @Published private(set) var language: AppLanguage
    @Published private(set) var appearance: IslandAppearance
    @Published private(set) var multiMonitorBehavior: MultiMonitorBehavior
    @Published private(set) var globalHotkeyEnabled: Bool
    @Published var launchAtLoginEnabled: Bool
    @Published private(set) var animateMusicVisualizer: Bool
    @Published private(set) var showMusicWhenClosed: Bool
    @Published private(set) var closedIslandCatEnabled: Bool
    /// Show the flipfile-style action ring after a drag dwells over
    /// the island instead of dropping right away.
    @Published private(set) var dropRingEnabled: Bool
    /// When on, periodic update checks install a found update
    /// silently (download, swap the bundle, relaunch) instead of
    /// asking first. Turned on from the update prompt's opt-in
    /// checkbox or in Settings → About.
    @Published private(set) var autoUpdateEnabled: Bool
    @Published private(set) var catFurColor: CatFurColor
    /// Seasonal/event outfit choice for the island cat (auto by default).
    @Published private(set) var catOutfitPreference: CatOutfitPreference
    /// Seasonal particles (snow, leaves, petals…) around the walking cat.
    @Published private(set) var catAmbientEnabled: Bool
    @Published private(set) var catAnimationIntensity: CatAnimationIntensity
    @Published private(set) var enabledHeaderTools: Set<HeaderTool>
    @Published private(set) var hideWhenFullScreen: Bool
    @Published private(set) var quickPasteEnabled: Bool

    /// How items render in the expanded island: list rows or a grid.
    @Published private(set) var shelfViewMode: ShelfViewMode
    /// Display order of items (the stored order stays untouched).
    @Published private(set) var shelfSortMode: ShelfSortMode
    /// Optional sectioning of the displayed items.
    @Published private(set) var shelfGroupMode: ShelfGroupMode

    /// Whether the island hides itself automatically while the display is
    /// mirrored / a presentation or screen-share session is running.
    @Published private(set) var hideDuringPresentation: Bool
    /// Live presentation state, driven by ShelfController's detector
    /// (and the manual status-menu override).
    @Published private(set) var isPresentationActive = false

    /// True while there is a removal available for Cmd+Z undo.
    @Published private(set) var canUndoRemoval = false

    /// Whether the Apple Intelligence chat bar is open inside the island.
    @Published var isIntelligenceChatVisible = false

    /// Whether the notepad panel is open inside the island.
    @Published var isNotepadVisible = false

    /// Whether the drop files area (shelf list) is shown inside the
    /// island. Persisted; adding a file reopens it automatically.
    @Published private(set) var isDropAreaVisible: Bool

    /// Height of the intelligence chat area, resized by dragging its
    /// bottom edge. Persisted, clamped to the layout bounds.
    @Published private(set) var intelligenceChatHeight: CGFloat

    // MARK: Intelligence chat backend

    /// Which model answers the intelligence chat: Apple's on-device model
    /// or a local LLM server (Ollama, LM Studio, OpenAI-compatible).
    @Published private(set) var chatBackend: ChatBackend
    /// Server address for the selected local backend (preset fallback).
    @Published private(set) var llmBaseURL: String
    /// Model name for the selected local backend; empty = first advertised.
    @Published private(set) var llmModelName: String

    /// Chat tools the user disabled in Settings. Stored as a disabled
    /// set (rather than enabled) so tools added by later updates
    /// start out available instead of silently off.
    @Published private(set) var disabledChatTools: Set<String>

    /// Live intelligence request state for the closed-island wing
    /// indicator, driven by `ShelfController` from the chat's
    /// `isResponding` transitions: the mini cat bats yarn while a
    /// request runs and celebrates (or falls asleep) when it ends.
    @Published private(set) var intelligenceWingActivity: IntelligenceWingActivity = .none
    /// Whether a working Claude Code session puts the cat in the wing.
    @Published private(set) var claudeCodeActivityEnabled = true
    private var isClaudeCodeBusy = false
    private var isChatRequestActive = false

    /// Whether a tiny completion sound plays when an intelligence
    /// response finishes. Persisted, off by default.
    @Published private(set) var intelligenceCompletionSoundEnabled: Bool

    // MARK: Closed-island personalization

    /// Auto (derived from the notch size) or custom (manual fields) layout.
    @Published private(set) var closedIslandLayoutMode: ClosedIslandLayoutMode
    /// Whether the first-launch onboarding has been finished or skipped.
    @Published private(set) var hasCompletedOnboarding: Bool
    @Published private(set) var closedWidgetsEnabled: Set<ClosedIslandWidget>
    @Published private(set) var closedWidgetWings: [ClosedIslandWidget: ClosedIslandWing]
    @Published private(set) var closedWidgetOrder: [ClosedIslandWidget]
    @Published private(set) var closedWingWidth: Int
    @Published private(set) var closedWingPadding: Int
    @Published private(set) var closedWidgetSpacing: Int
    @Published private(set) var closedIslandHeight: Int
    @Published private(set) var batteryLowThreshold: Int
    @Published private(set) var batteryOnlyWhenChargingOrLow: Bool
    @Published private(set) var batteryShowPercentText: Bool
    @Published private(set) var calendarLookaheadMinutes: Int
    @Published private(set) var closedActivitiesCanOpenPeek: Bool
    @Published private(set) var systemStatsRefreshInterval: SystemStatsRefreshInterval

    private static let storageKey = "raf.shelf.paths.v1"
    private static let pinnedKey = "raf.shelf.pinned.v1"
    private static let languageKey = "raf.language.v1"
    private static let appearanceKey = "raf.appearance.v1"
    private static let multiMonitorKey = "raf.multiMonitor.v1"
    private static let hotkeyKey = "raf.globalHotkey.v1"
    private static let animateMusicVisualizerKey = "raf.animateMusicVisualizer.v1"
    private static let showMusicWhenClosedKey = "raf.showMusicWhenClosed.v1"
    private static let closedIslandCatKey = "raf.closedIslandCat.v1"
    private static let dropRingKey = "raf.dropRing.v1"
    private static let autoUpdateKey = "raf.autoUpdate.v1"
    private static let catFurColorKey = "raf.catFurColor.v1"
    private static let catOutfitKey = "raf.catOutfit.v1"
    private static let catAmbientKey = "raf.catAmbient.v1"
    private static let catAnimationIntensityKey = "raf.catAnimationIntensity.v1"
    private static let enabledHeaderToolsKey = "raf.enabledHeaderTools.v1"
    private static let hideWhenFullScreenKey = "raf.hideWhenFullScreen.v1"
    private static let quickPasteKey = "raf.quickPaste.v1"
    private static let shelfViewModeKey = "raf.shelf.viewMode.v1"
    private static let shelfSortModeKey = "raf.shelf.sortMode.v1"
    private static let shelfGroupModeKey = "raf.shelf.groupMode.v1"
    private static let hideDuringPresentationKey = "raf.hideDuringPresentation.v1"
    private static let closedWidgetsEnabledKey = "raf.closedWidgets.enabled.v1"
    private static let closedWidgetOrderKey = "raf.closedWidgets.order.v1"
    private static let closedWingWidthKey = "raf.closedWingWidth.v1"
    private static let closedWingPaddingKey = "raf.closedWingPadding.v1"
    private static let closedWidgetSpacingKey = "raf.closedWidgetSpacing.v1"
    private static let closedIslandHeightKey = "raf.closedIslandHeight.v1"
    private static let batteryLowThresholdKey = "raf.batteryThreshold.v1"
    private static let batteryOnlyWhenChargingOrLowKey = "raf.batteryOnlyWhenChargingOrLow.v1"
    private static let batteryShowPercentTextKey = "raf.batteryShowPercentText.v1"
    private static let calendarLookaheadKey = "raf.calendarLookaheadMinutes.v1"
    private static let closedActivitiesCanOpenPeekKey = "raf.closedActivitiesCanOpenPeek.v1"
    private static let systemStatsRefreshIntervalKey = "raf.systemStatsRefreshInterval.v1"
    private static let closedIslandLayoutModeKey = "raf.closedIslandLayoutMode.v1"
    private static let onboardingCompletedKey = "raf.onboardingCompleted.v1"
    private static let chatBackendKey = "raf.chatBackend.v1"
    private static let dropAreaVisibleKey = "raf.dropAreaVisible.v1"
    private static let intelligenceChatHeightKey = "raf.intelligenceChatHeight.v1"
    private static let disabledChatToolsKey = "raf.chatTools.disabled.v1"
    private static let claudeCodeActivityKey = "raf.claudeCodeActivity.v1"
    private static let intelligenceCompletionSoundKey = "raf.intelligenceCompletionSound.v1"
    /// One-time migration so existing installs gain the intelligence
    /// wing widget without losing the widgets they already chose.
    private static let closedWidgetsIntelligenceMigrationKey =
        "raf.closedWidgets.intelligenceMigrated.v1"
    /// One-time migration so existing users gain the newer header tools
    /// (drop area / notepad) without losing their other tool choices.
    private static let headerToolsV2MigrationKey = "raf.headerTools.v2Migrated.v1"

    private static func llmBaseURLKey(for backend: ChatBackend) -> String {
        "raf.llm.baseURL.\(backend.rawValue)"
    }

    private static func llmModelKey(for backend: ChatBackend) -> String {
        "raf.llm.model.\(backend.rawValue)"
    }

    private static func closedWingKey(for widget: ClosedIslandWidget) -> String {
        "raf.closedWing.\(widget.rawValue).v1"
    }

    private let defaults: UserDefaults
    private var lastSelectedID: String?
    private var toastTask: Task<Void, Never>?
    private var intelligenceFinishID = UUID()

    /// One removed item together with where it used to sit, so undo can
    /// restore the exact previous order.
    private struct RemovedItemEntry {
        let index: Int
        let item: ShelfItem
    }

    /// Stack of removal batches (single remove, remove-selected, clear).
    private var removalUndoStack: [[RemovedItemEntry]] = []

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        claudeCodeActivityEnabled = defaults.object(forKey: Self.claudeCodeActivityKey) as? Bool ?? true
        let storedLanguage = defaults.string(forKey: Self.languageKey)
        self.language = storedLanguage.flatMap(AppLanguage.init(rawValue:)) ?? .english

        let storedAppearance = defaults.string(forKey: Self.appearanceKey)
        let parsedAppearance = storedAppearance.flatMap(IslandAppearance.init(rawValue:)) ?? .pureBlack
        if #unavailable(macOS 26.0), parsedAppearance == .liquidGlass {
            self.appearance = .pureBlack
        } else {
            self.appearance = parsedAppearance
        }

        let storedMultiMonitor = defaults.string(forKey: Self.multiMonitorKey)
        self.multiMonitorBehavior =
            storedMultiMonitor.flatMap(MultiMonitorBehavior.init(rawValue:)) ?? .followCursor
        if defaults.object(forKey: Self.animateMusicVisualizerKey) == nil {
            self.animateMusicVisualizer = true
        } else {
            self.animateMusicVisualizer = defaults.bool(forKey: Self.animateMusicVisualizerKey)
        }

        if defaults.object(forKey: Self.showMusicWhenClosedKey) == nil {
            self.showMusicWhenClosed = false
        } else {
            self.showMusicWhenClosed = defaults.bool(forKey: Self.showMusicWhenClosedKey)
        }

        if defaults.object(forKey: Self.hideWhenFullScreenKey) == nil {
            self.hideWhenFullScreen = true
        } else {
            self.hideWhenFullScreen = defaults.bool(forKey: Self.hideWhenFullScreenKey)
        }

        if defaults.object(forKey: Self.quickPasteKey) == nil {
            self.quickPasteEnabled = true
        } else {
            self.quickPasteEnabled = defaults.bool(forKey: Self.quickPasteKey)
        }

        self.shelfViewMode =
            defaults.string(forKey: Self.shelfViewModeKey)
            .flatMap(ShelfViewMode.init(rawValue:)) ?? .list
        self.shelfSortMode =
            defaults.string(forKey: Self.shelfSortModeKey)
            .flatMap(ShelfSortMode.init(rawValue:)) ?? .manual
        self.shelfGroupMode =
            defaults.string(forKey: Self.shelfGroupModeKey)
            .flatMap(ShelfGroupMode.init(rawValue:)) ?? .none

        if defaults.object(forKey: Self.hideDuringPresentationKey) == nil {
            self.hideDuringPresentation = true
        } else {
            self.hideDuringPresentation = defaults.bool(forKey: Self.hideDuringPresentationKey)
        }

        let storedChatBackend = defaults.string(forKey: Self.chatBackendKey)
        let initialChatBackend =
            storedChatBackend.flatMap(ChatBackend.init(rawValue:)) ?? .appleIntelligence
        self.chatBackend = initialChatBackend
        self.llmBaseURL =
            defaults.string(forKey: Self.llmBaseURLKey(for: initialChatBackend))
            ?? initialChatBackend.defaultBaseURL
        self.llmModelName = Self.storedModelName(for: initialChatBackend, in: defaults)
        self.disabledChatTools = Set(
            (defaults.stringArray(forKey: Self.disabledChatToolsKey) ?? [])
                .filter { ChatFolderTools.allToolNames.contains($0) })
        self.intelligenceCompletionSoundEnabled =
            defaults.object(forKey: Self.intelligenceCompletionSoundKey) == nil
            ? false : defaults.bool(forKey: Self.intelligenceCompletionSoundKey)

        let storedClosedWidgets = (defaults.stringArray(forKey: Self.closedWidgetsEnabledKey) ?? [])
            .compactMap(ClosedIslandWidget.init(rawValue:))
        // No stored choice yet: the original widgets start enabled,
        // the opt-in system-stat widgets (CPU/memory/network) don't.
        var enabledClosedWidgets =
            storedClosedWidgets.isEmpty
            ? Set(ClosedIslandWidget.allCases.filter(\.isEnabledByDefault))
            : Set(storedClosedWidgets)
        if defaults.object(forKey: Self.closedWidgetsIntelligenceMigrationKey) == nil {
            enabledClosedWidgets.insert(.intelligence)
            defaults.set(
                enabledClosedWidgets.map(\.rawValue), forKey: Self.closedWidgetsEnabledKey)
            defaults.set(true, forKey: Self.closedWidgetsIntelligenceMigrationKey)
        }
        self.closedWidgetsEnabled = enabledClosedWidgets

        var wings: [ClosedIslandWidget: ClosedIslandWing] = [:]
        for widget in ClosedIslandWidget.allCases {
            let stored = defaults.string(forKey: Self.closedWingKey(for: widget))
            wings[widget] = stored.flatMap(ClosedIslandWing.init(rawValue:)) ?? widget.defaultWing
        }
        self.closedWidgetWings = wings

        let storedOrder = (defaults.stringArray(forKey: Self.closedWidgetOrderKey) ?? [])
            .compactMap(ClosedIslandWidget.init(rawValue:))
        var order: [ClosedIslandWidget] = []
        for widget in storedOrder + ClosedIslandWidget.defaultOrder where !order.contains(widget) {
            order.append(widget)
        }
        self.closedWidgetOrder = order.isEmpty ? ClosedIslandWidget.defaultOrder : order

        self.closedWingWidth =
            defaults.object(forKey: Self.closedWingWidthKey) == nil
            ? 54 : min(160, max(0, defaults.integer(forKey: Self.closedWingWidthKey)))
        self.closedWingPadding =
            defaults.object(forKey: Self.closedWingPaddingKey) == nil
            ? 0 : min(28, max(0, defaults.integer(forKey: Self.closedWingPaddingKey)))
        self.closedWidgetSpacing =
            defaults.object(forKey: Self.closedWidgetSpacingKey) == nil
            ? 8 : min(24, max(0, defaults.integer(forKey: Self.closedWidgetSpacingKey)))
        self.closedIslandHeight =
            defaults.object(forKey: Self.closedIslandHeightKey) == nil
            ? 0 : min(96, max(0, defaults.integer(forKey: Self.closedIslandHeightKey)))

        // Layout mode: stored choice wins. Without one, installs that
        // already hand-tuned the geometry stay custom; everyone else
        // (including fresh installs) gets the automatic layout.
        let storedLayoutMode = defaults.string(forKey: Self.closedIslandLayoutModeKey)
        if let storedLayoutMode, let parsedMode = ClosedIslandLayoutMode(rawValue: storedLayoutMode) {
            self.closedIslandLayoutMode = parsedMode
        } else {
            let manualKeys = [
                Self.closedWingWidthKey, Self.closedWingPaddingKey, Self.closedWidgetSpacingKey,
                Self.closedIslandHeightKey,
            ]
            let hadManualLayout = manualKeys.contains { defaults.object(forKey: $0) != nil }
            self.closedIslandLayoutMode = hadManualLayout ? .custom : .auto
        }

        self.hasCompletedOnboarding =
            defaults.object(forKey: Self.onboardingCompletedKey) == nil
            ? false : defaults.bool(forKey: Self.onboardingCompletedKey)

        self.batteryLowThreshold =
            defaults.object(forKey: Self.batteryLowThresholdKey) == nil
            ? 20 : min(90, max(5, defaults.integer(forKey: Self.batteryLowThresholdKey)))
        self.batteryOnlyWhenChargingOrLow =
            defaults.object(forKey: Self.batteryOnlyWhenChargingOrLowKey) == nil
            ? true : defaults.bool(forKey: Self.batteryOnlyWhenChargingOrLowKey)
        self.batteryShowPercentText =
            defaults.object(forKey: Self.batteryShowPercentTextKey) == nil
            ? true : defaults.bool(forKey: Self.batteryShowPercentTextKey)
        self.calendarLookaheadMinutes =
            defaults.object(forKey: Self.calendarLookaheadKey) == nil
            ? 120 : min(1440, max(15, defaults.integer(forKey: Self.calendarLookaheadKey)))
        self.closedActivitiesCanOpenPeek =
            defaults.object(forKey: Self.closedActivitiesCanOpenPeekKey) == nil
            ? false : defaults.bool(forKey: Self.closedActivitiesCanOpenPeekKey)
        self.systemStatsRefreshInterval =
            defaults.object(forKey: Self.systemStatsRefreshIntervalKey) == nil
            ? .twoSeconds
            : SystemStatsRefreshInterval(rawValue: defaults.integer(forKey: Self.systemStatsRefreshIntervalKey))
                ?? .twoSeconds

        self.closedIslandCatEnabled =
            defaults.object(forKey: Self.closedIslandCatKey) == nil
            ? true : defaults.bool(forKey: Self.closedIslandCatKey)

        self.dropRingEnabled =
            defaults.object(forKey: Self.dropRingKey) == nil
            ? true : defaults.bool(forKey: Self.dropRingKey)

        // Off until the user opts in (update prompt checkbox or
        // Settings); `bool(forKey:)` is false when unset.
        self.autoUpdateEnabled = defaults.bool(forKey: Self.autoUpdateKey)

        self.catFurColor =
            defaults.string(forKey: Self.catFurColorKey)
            .flatMap(CatFurColor.init(rawValue:)) ?? .white

        self.catOutfitPreference =
            defaults.string(forKey: Self.catOutfitKey)
            .flatMap(CatOutfitPreference.init(rawValue:)) ?? .auto

        self.catAmbientEnabled =
            defaults.object(forKey: Self.catAmbientKey) == nil
            ? true : defaults.bool(forKey: Self.catAmbientKey)

        self.catAnimationIntensity =
            defaults.string(forKey: Self.catAnimationIntensityKey)
            .flatMap(CatAnimationIntensity.init(rawValue:)) ?? .normal

        if let storedTools = defaults.stringArray(forKey: Self.enabledHeaderToolsKey) {
            var tools = Set(storedTools.compactMap(HeaderTool.init(rawValue:)))
            if defaults.object(forKey: Self.headerToolsV2MigrationKey) == nil {
                tools.formUnion([.dropArea, .notepad])
                defaults.set(tools.map(\.rawValue), forKey: Self.enabledHeaderToolsKey)
                defaults.set(true, forKey: Self.headerToolsV2MigrationKey)
            }
            self.enabledHeaderTools = tools
        } else {
            self.enabledHeaderTools = Set(HeaderTool.allCases)
            defaults.set(true, forKey: Self.headerToolsV2MigrationKey)
        }

        self.isDropAreaVisible =
            defaults.object(forKey: Self.dropAreaVisibleKey) == nil
            ? true : defaults.bool(forKey: Self.dropAreaVisibleKey)

        let storedChatHeight = defaults.double(forKey: Self.intelligenceChatHeightKey)
        self.intelligenceChatHeight =
            storedChatHeight > 0
            ? ShelfLayout.clampedIntelligenceChatHeight(CGFloat(storedChatHeight))
            : ShelfLayout.intelligenceChatHeight

        if defaults.object(forKey: Self.hotkeyKey) == nil {
            self.globalHotkeyEnabled = true
        } else {
            self.globalHotkeyEnabled = defaults.bool(forKey: Self.hotkeyKey)
        }

        self.launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
        restore()
    }

    /// All user-facing strings for the current language.
    var strings: AppStrings {
        AppStrings(language: language)
    }

    /// Switches the UI language and persists the choice. Rows are rebuilt so
    /// baked-in details such as "Folder" / "Klasör" follow the language too.
    func setLanguage(_ newLanguage: AppLanguage) {
        guard language != newLanguage else { return }

        language = newLanguage
        defaults.set(newLanguage.rawValue, forKey: Self.languageKey)
        items = items.compactMap {
            ShelfItem.make(url: $0.url, language: newLanguage, isPinned: $0.isPinned)
        }
    }

    func setAppearance(_ newAppearance: IslandAppearance) {
        guard appearance != newAppearance else { return }
        appearance = newAppearance
        defaults.set(newAppearance.rawValue, forKey: Self.appearanceKey)
    }

    func setMultiMonitorBehavior(_ newBehavior: MultiMonitorBehavior) {
        guard multiMonitorBehavior != newBehavior else { return }
        multiMonitorBehavior = newBehavior
        defaults.set(newBehavior.rawValue, forKey: Self.multiMonitorKey)
    }

    func setAnimateMusicVisualizer(_ enabled: Bool) {
        guard animateMusicVisualizer != enabled else { return }
        animateMusicVisualizer = enabled
        defaults.set(enabled, forKey: Self.animateMusicVisualizerKey)
    }

    func setShowMusicWhenClosed(_ enabled: Bool) {
        guard showMusicWhenClosed != enabled else { return }
        showMusicWhenClosed = enabled
        defaults.set(enabled, forKey: Self.showMusicWhenClosedKey)
    }

    func setHideWhenFullScreen(_ enabled: Bool) {
        guard hideWhenFullScreen != enabled else { return }
        hideWhenFullScreen = enabled
        defaults.set(enabled, forKey: Self.hideWhenFullScreenKey)
    }

    func setQuickPasteEnabled(_ enabled: Bool) {
        guard quickPasteEnabled != enabled else { return }
        quickPasteEnabled = enabled
        defaults.set(enabled, forKey: Self.quickPasteKey)
    }

    func setShelfViewMode(_ mode: ShelfViewMode) {
        guard shelfViewMode != mode else { return }
        shelfViewMode = mode
        defaults.set(mode.rawValue, forKey: Self.shelfViewModeKey)
    }

    func setShelfSortMode(_ mode: ShelfSortMode) {
        guard shelfSortMode != mode else { return }
        shelfSortMode = mode
        defaults.set(mode.rawValue, forKey: Self.shelfSortModeKey)
    }

    func setShelfGroupMode(_ mode: ShelfGroupMode) {
        guard shelfGroupMode != mode else { return }
        shelfGroupMode = mode
        defaults.set(mode.rawValue, forKey: Self.shelfGroupModeKey)
    }

    func setHideDuringPresentation(_ enabled: Bool) {
        guard hideDuringPresentation != enabled else { return }
        hideDuringPresentation = enabled
        defaults.set(enabled, forKey: Self.hideDuringPresentationKey)
    }

    /// Live presentation state, set by ShelfController's detector.
    func setPresentationActive(_ active: Bool) {
        guard isPresentationActive != active else { return }
        isPresentationActive = active
    }

    /// The full configuration for the currently selected chat backend.
    var llmConfiguration: LLMConfiguration {
        LLMConfiguration(
            backend: chatBackend, baseURL: llmBaseURL, modelName: llmModelName,
            enabledTools: enabledChatTools)
    }

    /// Every chat tool the user has *not* disabled in Settings. This
    /// is what gets advertised to the model (both backends).
    var enabledChatTools: Set<String> {
        Set(ChatFolderTools.allToolNames).subtracting(disabledChatTools)
    }

    func isChatToolEnabled(_ name: String) -> Bool {
        !disabledChatTools.contains(name)
    }

    func setChatToolEnabled(_ name: String, enabled: Bool) {
        var next = disabledChatTools
        if enabled { next.remove(name) } else { next.insert(name) }
        guard next != disabledChatTools else { return }
        disabledChatTools = next
        defaults.set(next.sorted(), forKey: Self.disabledChatToolsKey)
    }

    func setAllChatToolsEnabled(_ enabled: Bool) {
        let next: Set<String> = enabled ? [] : Set(ChatFolderTools.allToolNames)
        guard next != disabledChatTools else { return }
        disabledChatTools = next
        defaults.set(next.sorted(), forKey: Self.disabledChatToolsKey)
    }

    func setIntelligenceCompletionSoundEnabled(_ enabled: Bool) {
        guard intelligenceCompletionSoundEnabled != enabled else { return }
        intelligenceCompletionSoundEnabled = enabled
        defaults.set(enabled, forKey: Self.intelligenceCompletionSoundKey)
    }

    /// A chat request just started processing: the wing indicator
    /// switches to its working state. Cancels any pending "finished"
    /// flash from the previous request.
    func beginIntelligenceRequest() {
        isChatRequestActive = true
        showIntelligenceWorking()
    }

    /// Claude Code started or stopped working. Returns true when this
    /// ended the wing's work (so the caller may play the done sound).
    @discardableResult
    func setClaudeCodeBusy(_ busy: Bool) -> Bool {
        let busy = busy && claudeCodeActivityEnabled
        guard busy != isClaudeCodeBusy else { return false }
        isClaudeCodeBusy = busy
        if busy {
            showIntelligenceWorking()
            return false
        }
        guard !isChatRequestActive else { return false }
        flashIntelligenceFinished(succeeded: true)
        return true
    }

    func setClaudeCodeActivityEnabled(_ enabled: Bool) {
        guard claudeCodeActivityEnabled != enabled else { return }
        if !enabled { setClaudeCodeBusy(false) }
        claudeCodeActivityEnabled = enabled
        defaults.set(enabled, forKey: Self.claudeCodeActivityKey)
    }

    private func showIntelligenceWorking() {
        // Rotating the ID invalidates any pending finished-flash
        // expiry scheduled by `finishIntelligenceRequest`.
        intelligenceFinishID = UUID()
        guard intelligenceWingActivity != .working else { return }
        intelligenceWingActivity = .working
    }

    /// A chat request just ended: play the finished animation
    /// briefly (hearts on success, asleep on failure), then clear
    /// back to none so the indicator leaves the wing.
    func finishIntelligenceRequest(succeeded: Bool) {
        isChatRequestActive = false
        // Claude Code is still at it: the cat keeps working.
        guard !isClaudeCodeBusy else { return }
        flashIntelligenceFinished(succeeded: succeeded)
    }

    private func flashIntelligenceFinished(succeeded: Bool) {
        let finishID = UUID()
        intelligenceFinishID = finishID
        intelligenceWingActivity = .finished(succeeded: succeeded)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.intelligenceFinishID == finishID else { return }
                self.intelligenceWingActivity = self.isClaudeCodeBusy ? .working : .none
            }
        }
    }

    /// Switches the chat backend, loading that backend's stored server
    /// address/model (or its preset) — each backend keeps its own values.
    func setChatBackend(_ newBackend: ChatBackend) {
        guard chatBackend != newBackend else { return }

        // Persist what is currently on screen under the outgoing backend,
        // so no typed value is lost by switching away mid-edit.
        defaults.set(llmBaseURL, forKey: Self.llmBaseURLKey(for: chatBackend))
        defaults.set(llmModelName, forKey: Self.llmModelKey(for: chatBackend))

        chatBackend = newBackend
        defaults.set(newBackend.rawValue, forKey: Self.chatBackendKey)
        llmBaseURL =
            defaults.string(forKey: Self.llmBaseURLKey(for: newBackend))
            ?? newBackend.defaultBaseURL
        llmModelName = Self.storedModelName(for: newBackend, in: defaults)
    }

    func setLLMBaseURL(_ value: String) {
        guard llmBaseURL != value else { return }
        llmBaseURL = value
        defaults.set(value, forKey: Self.llmBaseURLKey(for: chatBackend))
    }

    /// The saved model, or the backend's default when none was picked.
    private static func storedModelName(for backend: ChatBackend, in defaults: UserDefaults) -> String {
        let stored = defaults.string(forKey: llmModelKey(for: backend)) ?? ""
        return stored.isEmpty ? backend.defaultModelName : stored
    }

    func setLLMModelName(_ value: String) {
        guard llmModelName != value else { return }
        llmModelName = value
        defaults.set(value, forKey: Self.llmModelKey(for: chatBackend))
    }

    func setClosedWidgetEnabled(_ widget: ClosedIslandWidget, enabled: Bool) {
        var next = closedWidgetsEnabled
        if enabled { next.insert(widget) } else { next.remove(widget) }
        guard next != closedWidgetsEnabled else { return }
        closedWidgetsEnabled = next
        defaults.set(next.map(\.rawValue), forKey: Self.closedWidgetsEnabledKey)
    }

    func isClosedWidgetEnabled(_ widget: ClosedIslandWidget) -> Bool {
        closedWidgetsEnabled.contains(widget)
    }

    func setClosedWidgetWing(_ widget: ClosedIslandWidget, wing: ClosedIslandWing) {
        guard closedWidgetWings[widget] != wing else { return }
        closedWidgetWings[widget] = wing
        defaults.set(wing.rawValue, forKey: Self.closedWingKey(for: widget))
    }

    func closedWing(for widget: ClosedIslandWidget) -> ClosedIslandWing {
        closedWidgetWings[widget] ?? widget.defaultWing
    }

    func moveClosedWidget(_ widget: ClosedIslandWidget, by offset: Int) {
        guard let index = closedWidgetOrder.firstIndex(of: widget) else { return }
        let target = index + offset
        guard closedWidgetOrder.indices.contains(target) else { return }
        closedWidgetOrder.swapAt(index, target)
        defaults.set(closedWidgetOrder.map(\.rawValue), forKey: Self.closedWidgetOrderKey)
    }

    func setClosedWingWidth(_ value: Int) {
        let clamped = min(160, max(0, value))
        guard closedWingWidth != clamped else { return }
        closedWingWidth = clamped
        defaults.set(clamped, forKey: Self.closedWingWidthKey)
    }

    func setClosedWingPadding(_ value: Int) {
        let clamped = min(28, max(0, value))
        guard closedWingPadding != clamped else { return }
        closedWingPadding = clamped
        defaults.set(clamped, forKey: Self.closedWingPaddingKey)
    }

    func setClosedWidgetSpacing(_ value: Int) {
        let clamped = min(24, max(0, value))
        guard closedWidgetSpacing != clamped else { return }
        closedWidgetSpacing = clamped
        defaults.set(clamped, forKey: Self.closedWidgetSpacingKey)
    }

    /// 0 means automatic: match the physical notch height.
    func setClosedIslandHeight(_ value: Int) {
        let clamped = min(96, max(0, value))
        guard closedIslandHeight != clamped else { return }
        closedIslandHeight = clamped
        defaults.set(clamped, forKey: Self.closedIslandHeightKey)
    }

    func setClosedIslandLayoutMode(_ mode: ClosedIslandLayoutMode) {
        guard closedIslandLayoutMode != mode else { return }

        if mode == .custom {
            // Seed the manual fields from the current automatic values
            // (derived from the notch size), not from whatever custom
            // values were saved before — switching to Custom starts from
            // the balanced auto layout.
            let seeded = closedIslandGeometry
            closedWingWidth = min(160, max(0, Int(seeded.wingWidth.rounded())))
            closedWingPadding = min(28, max(0, Int(seeded.outerInset.rounded())))
            closedWidgetSpacing = min(24, max(0, Int(seeded.widgetSpacing.rounded())))
            closedIslandHeight = min(96, max(0, Int(seeded.islandHeight.rounded())))
            defaults.set(closedWingWidth, forKey: Self.closedWingWidthKey)
            defaults.set(closedWingPadding, forKey: Self.closedWingPaddingKey)
            defaults.set(closedWidgetSpacing, forKey: Self.closedWidgetSpacingKey)
            defaults.set(closedIslandHeight, forKey: Self.closedIslandHeightKey)
        }

        closedIslandLayoutMode = mode
        defaults.set(mode.rawValue, forKey: Self.closedIslandLayoutModeKey)
    }

    /// Marks the first-launch onboarding as finished (also used for Skip).
    func completeOnboarding() {
        guard !hasCompletedOnboarding else { return }
        hasCompletedOnboarding = true
        defaults.set(true, forKey: Self.onboardingCompletedKey)
    }

    /// The geometry actually in effect: automatic values derived from the
    /// current compact (notch) size, or the stored manual values.
    var closedIslandGeometry: ClosedIslandGeometry {
        switch closedIslandLayoutMode {
        case .auto:
            // The auxiliary notch area can undershoot the menu-bar region
            // by a point or two (38pt notch vs 39pt menu bar on some Macs),
            // so the effective height covers the top inset as well.
            let effectiveSize = CGSize(
                width: compactSize.width,
                height: max(compactSize.height, topInset)
            )
            var geometry = ShelfLayout.autoClosedIslandGeometry(compactSize: effectiveSize)
            geometry.islandHeight = effectiveSize.height
            return geometry
        case .custom:
            return ClosedIslandGeometry(
                wingWidth: CGFloat(closedWingWidth),
                outerInset: CGFloat(closedWingPadding),
                widgetSpacing: CGFloat(closedWidgetSpacing),
                islandHeight: CGFloat(closedIslandHeight)
            )
        }
    }

    /// Effective height of the collapsed island. A custom height can grow
    /// the island below the notch but never shrinks it under the notch,
    /// which would misalign with the physical hardware.
    func closedDisplayHeight(compactHeight: CGFloat) -> CGFloat {
        let height = closedIslandGeometry.islandHeight
        return height > 0 ? max(compactHeight, height) : compactHeight
    }

    func setBatteryLowThreshold(_ value: Int) {
        let clamped = min(90, max(5, value))
        guard batteryLowThreshold != clamped else { return }
        batteryLowThreshold = clamped
        defaults.set(clamped, forKey: Self.batteryLowThresholdKey)
    }

    func setBatteryOnlyWhenChargingOrLow(_ enabled: Bool) {
        guard batteryOnlyWhenChargingOrLow != enabled else { return }
        batteryOnlyWhenChargingOrLow = enabled
        defaults.set(enabled, forKey: Self.batteryOnlyWhenChargingOrLowKey)
    }

    func setBatteryShowPercentText(_ enabled: Bool) {
        guard batteryShowPercentText != enabled else { return }
        batteryShowPercentText = enabled
        defaults.set(enabled, forKey: Self.batteryShowPercentTextKey)
    }

    func setCalendarLookaheadMinutes(_ value: Int) {
        let clamped = min(1440, max(15, value))
        guard calendarLookaheadMinutes != clamped else { return }
        calendarLookaheadMinutes = clamped
        defaults.set(clamped, forKey: Self.calendarLookaheadKey)
    }

    func setSystemStatsRefreshInterval(_ interval: SystemStatsRefreshInterval) {
        guard systemStatsRefreshInterval != interval else { return }
        systemStatsRefreshInterval = interval
        defaults.set(interval.rawValue, forKey: Self.systemStatsRefreshIntervalKey)
    }

    func setClosedActivitiesCanOpenPeek(_ enabled: Bool) {
        guard closedActivitiesCanOpenPeek != enabled else { return }
        closedActivitiesCanOpenPeek = enabled
        defaults.set(enabled, forKey: Self.closedActivitiesCanOpenPeekKey)
    }

    /// Whether the battery widget should be visible right now. By default it
    /// only appears while charging or at/below the low threshold.
    func shouldShowClosedBattery(percent: Int?, isCharging: Bool) -> Bool {
        guard let percent else { return false }
        guard batteryOnlyWhenChargingOrLow else { return true }
        return isCharging || percent <= batteryLowThreshold
    }

    /// True when an always-available primary widget (items/timer/music) is
    /// enabled and present, which lets calendar/battery join the wing even
    /// when they may not open the peek on their own.
    func closedPrimaryWidgetActive(
        hasItems: Bool,
        hasTimer: Bool,
        hasMusic: Bool
    ) -> Bool {
        (isClosedWidgetEnabled(.items) && hasItems)
            || (isClosedWidgetEnabled(.timer) && hasTimer)
            || (isClosedWidgetEnabled(.music) && hasMusic)
            || (isClosedWidgetEnabled(.intelligence) && intelligenceWingActivity != .none)
    }

    /// Enabled, available widgets for one wing, in the user's order.
    func closedWidgets(
        on wing: ClosedIslandWing,
        hasItems: Bool,
        hasTimer: Bool,
        hasMusic: Bool,
        hasCalendar: Bool,
        batteryPercent: Int?,
        isCharging: Bool,
        includeActivities: Bool
    ) -> [ClosedIslandWidget] {
        closedWidgetOrder.filter { widget in
            guard closedWing(for: widget) == wing, isClosedWidgetEnabled(widget) else { return false }

            switch widget {
            case .items: return hasItems
            case .timer: return hasTimer
            case .music: return hasMusic && showMusicWhenClosed
            // A request the user just sent is a primary activity: it
            // opens the peek on its own (like timer/music), unlike
            // the passive calendar/battery activities below.
            case .intelligence: return intelligenceWingActivity != .none
            case .calendar: return includeActivities && hasCalendar
            // System stats are passive readouts like the battery, but
            // unlike it they are not gated by `includeActivities`:
            // enabling one is an explicit request to see it on the
            // closed island at all times.
            case .cpu, .memory, .network: return true
            case .battery:
                return includeActivities && shouldShowClosedBattery(percent: batteryPercent, isCharging: isCharging)
            }
        }
    }

    /// Balances the two wings so their widget counts differ by at most
    /// one: while one wing is ahead by two or more, its notch-adjacent
    /// widget moves to the other wing. A 1-vs-3 island therefore opens
    /// as 2-vs-2 instead of leaving one side crowded and the other bare.
    func balancedClosedWidgets(
        hasItems: Bool,
        hasTimer: Bool,
        hasMusic: Bool,
        hasCalendar: Bool,
        batteryPercent: Int?,
        isCharging: Bool,
        includeActivities: Bool
    ) -> (left: [ClosedIslandWidget], right: [ClosedIslandWidget]) {
        var left = closedWidgets(
            on: .left,
            hasItems: hasItems,
            hasTimer: hasTimer,
            hasMusic: hasMusic,
            hasCalendar: hasCalendar,
            batteryPercent: batteryPercent,
            isCharging: isCharging,
            includeActivities: includeActivities
        )
        var right = closedWidgets(
            on: .right,
            hasItems: hasItems,
            hasTimer: hasTimer,
            hasMusic: hasMusic,
            hasCalendar: hasCalendar,
            batteryPercent: batteryPercent,
            isCharging: isCharging,
            includeActivities: includeActivities
        )

        while left.count > right.count + 1 {
            right.append(left.removeLast())
        }
        while right.count > left.count + 1 {
            left.append(right.removeFirst())
        }

        return (left, right)
    }

    func setClosedIslandCatEnabled(_ enabled: Bool) {
        guard closedIslandCatEnabled != enabled else { return }
        closedIslandCatEnabled = enabled
        defaults.set(enabled, forKey: Self.closedIslandCatKey)
    }

    func setDropRingEnabled(_ enabled: Bool) {
        guard dropRingEnabled != enabled else { return }
        dropRingEnabled = enabled
        defaults.set(enabled, forKey: Self.dropRingKey)
    }

    func setAutoUpdateEnabled(_ enabled: Bool) {
        guard autoUpdateEnabled != enabled else { return }
        autoUpdateEnabled = enabled
        defaults.set(enabled, forKey: Self.autoUpdateKey)
    }

    func setCatFurColor(_ color: CatFurColor) {
        guard catFurColor != color else { return }
        catFurColor = color
        defaults.set(color.rawValue, forKey: Self.catFurColorKey)
    }

    func setCatOutfitPreference(_ preference: CatOutfitPreference) {
        guard catOutfitPreference != preference else { return }
        catOutfitPreference = preference
        defaults.set(preference.rawValue, forKey: Self.catOutfitKey)
    }

    func setCatAmbientEnabled(_ enabled: Bool) {
        guard catAmbientEnabled != enabled else { return }
        catAmbientEnabled = enabled
        defaults.set(enabled, forKey: Self.catAmbientKey)
    }

    func setCatAnimationIntensity(_ intensity: CatAnimationIntensity) {
        guard catAnimationIntensity != intensity else { return }
        catAnimationIntensity = intensity
        defaults.set(intensity.rawValue, forKey: Self.catAnimationIntensityKey)
    }

    /// The one section the expanded island shows.
    var activeTab: ShelfTab {
        if isIntelligenceChatVisible { return .chat }
        if isNotepadVisible { return .notes }
        if isClipboardHistoryVisible { return .clipboard }
        return .files
    }

    func selectTab(_ tab: ShelfTab) {
        if isIntelligenceChatVisible != (tab == .chat) { isIntelligenceChatVisible = tab == .chat }
        if isNotepadVisible != (tab == .notes) { isNotepadVisible = tab == .notes }
        if isClipboardHistoryVisible != (tab == .clipboard) { isClipboardHistoryVisible = tab == .clipboard }
        if tab == .files { setDropAreaVisible(true) }
    }

    func isHeaderToolEnabled(_ tool: HeaderTool) -> Bool {
        enabledHeaderTools.contains(tool)
    }

    func setHeaderToolEnabled(_ tool: HeaderTool, enabled: Bool) {
        var next = enabledHeaderTools
        if enabled { next.insert(tool) } else { next.remove(tool) }
        guard next != enabledHeaderTools else { return }
        enabledHeaderTools = next
        defaults.set(next.map(\.rawValue), forKey: Self.enabledHeaderToolsKey)
    }

    func setDropAreaVisible(_ visible: Bool) {
        guard visible != isDropAreaVisible else { return }
        isDropAreaVisible = visible
        defaults.set(visible, forKey: Self.dropAreaVisibleKey)
    }

    /// Resizes the intelligence chat area (dragged from its bottom
    /// edge), clamped to the layout bounds and persisted.
    func setIntelligenceChatHeight(_ height: CGFloat) {
        let clamped = ShelfLayout.clampedIntelligenceChatHeight(height)
        guard abs(clamped - intelligenceChatHeight) > 0.5 else { return }
        intelligenceChatHeight = clamped
        defaults.set(Double(clamped), forKey: Self.intelligenceChatHeightKey)
    }

    func setGlobalHotkeyEnabled(_ enabled: Bool) {
        guard globalHotkeyEnabled != enabled else { return }
        globalHotkeyEnabled = enabled
        defaults.set(enabled, forKey: Self.hotkeyKey)
    }

    func setLaunchAtLoginEnabled(_ enabled: Bool) {
        if LaunchAtLoginManager.setEnabled(enabled) {
            launchAtLoginEnabled = enabled
        } else {
            launchAtLoginEnabled = LaunchAtLoginManager.isEnabled
        }
    }

    var isEmpty: Bool {
        items.isEmpty
    }

    var countText: String {
        strings.countText(items.count)
    }

    var selectedItems: [ShelfItem] {
        items.filter { selectedIDs.contains($0.id) }
    }

    var hasMultipleSelection: Bool {
        selectedIDs.count > 1
    }

    // MARK: - Display order & grouping

    /// Items in display order: the stored order permuted by the active
    /// sort mode. Grouping then slices this order into sections.
    var displaySections: [ShelfDisplaySection] {
        let sorted = sortedForDisplay(items)
        guard !sorted.isEmpty else { return [] }

        switch shelfGroupMode {
        case .none:
            return [ShelfDisplaySection(id: "all", title: "", items: sorted)]

        case .type:
            return ShelfItemCategory.allCases.compactMap { category in
                let group = sorted.filter { $0.category == category }
                guard !group.isEmpty else { return nil }
                return ShelfDisplaySection(
                    id: "type-\(category.rawValue)",
                    title: category.title(strings: strings),
                    items: group
                )
            }

        case .date:
            let buckets: [(id: String, title: String, predicate: (Date?) -> Bool)] = [
                ("today", strings.todayGroup, { Self.dateBucket($0) == .today }),
                ("yesterday", strings.yesterdayGroup, { Self.dateBucket($0) == .yesterday }),
                ("thisWeek", strings.thisWeekGroup, { Self.dateBucket($0) == .thisWeek }),
                ("older", strings.olderGroup, { Self.dateBucket($0) == .older }),
            ]
            return buckets.compactMap { bucket in
                let group = sorted.filter { bucket.predicate($0.modificationDate) }
                guard !group.isEmpty else { return nil }
                return ShelfDisplaySection(id: "date-\(bucket.id)", title: bucket.title, items: group)
            }
        }
    }

    /// Number of section header rows currently rendered (0 when ungrouped).
    var displayGroupHeaderCount: Int {
        shelfGroupMode == .none ? 0 : displaySections.count
    }

    /// Flat display-order ids, used for shift-range selection.
    var displayOrderIDs: [String] {
        displaySections.flatMap { $0.items.map(\.id) }
    }

    /// Changes whenever order, grouping, or view mode changes — drives the
    /// list's implicit animation so re-sorts slide instead of jumping.
    var displaySignature: String {
        let sections =
            displaySections
            .map { "\($0.id):\($0.items.map(\.id).joined(separator: ","))" }
            .joined(separator: "|")
        return "\(shelfViewMode.rawValue)/\(sections)"
    }

    private enum DateBucket {
        case today
        case yesterday
        case thisWeek
        case older
    }

    private static func dateBucket(_ date: Date?) -> DateBucket {
        guard let date else { return .older }
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return .today }
        if calendar.isDateInYesterday(date) { return .yesterday }
        let weekAgo =
            calendar.date(
                byAdding: .day, value: -7,
                to: calendar.startOfDay(for: Date())
            ) ?? .distantPast
        return date >= weekAgo ? .thisWeek : .older
    }

    private func sortedForDisplay(_ source: [ShelfItem]) -> [ShelfItem] {
        guard shelfSortMode != .manual else { return source }

        // Snapshot the file metrics once per derivation; sorting by the
        // computed properties directly would re-read resources per compare.
        struct Metrics {
            let size: Int64
            let date: Date?
            let category: ShelfItemCategory
        }
        var metrics: [String: Metrics] = [:]
        metrics.reserveCapacity(source.count)
        for item in source {
            metrics[item.id] = Metrics(
                size: item.fileSizeBytes,
                date: item.modificationDate,
                category: item.category
            )
        }

        func dateLess(_ a: Date?, _ b: Date?, ascending: Bool) -> Bool {
            switch (a, b) {
            case (nil, nil): return false
            case (nil, _): return false  // undated items always sort last
            case (_, nil): return true
            case (let a?, let b?): return ascending ? a < b : a > b
            }
        }

        return source.sorted { lhs, rhs in
            let lm = metrics[lhs.id]
            let rm = metrics[rhs.id]

            switch shelfSortMode {
            case .manual:
                return false
            case .name:
                let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
                if order != .orderedSame { return order == .orderedAscending }
                return dateLess(lm?.date, rm?.date, ascending: false)
            case .dateNewest:
                return dateLess(lm?.date, rm?.date, ascending: false)
            case .dateOldest:
                return dateLess(lm?.date, rm?.date, ascending: true)
            case .type:
                let lo = lm?.category.sortOrder ?? Int.max
                let ro = rm?.category.sortOrder ?? Int.max
                if lo != ro { return lo < ro }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .sizeLargest:
                let ls = lm?.size ?? 0
                let rs = rm?.size ?? 0
                if ls != rs { return ls > rs }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .sizeSmallest:
                let ls = lm?.size ?? 0
                let rs = rm?.size ?? 0
                if ls != rs { return ls < rs }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        }
    }

    // MARK: - Selection

    func select(_ item: ShelfItem, extending: Bool = false, range: Bool = false) {
        // Range selection follows the *displayed* order, so a re-sorted or
        // grouped list selects what the user actually sees between the two.
        let orderedIDs = displayOrderIDs
        if range, let anchorID = lastSelectedID,
            let anchorIndex = orderedIDs.firstIndex(of: anchorID),
            let targetIndex = orderedIDs.firstIndex(of: item.id)
        {
            let lower = min(anchorIndex, targetIndex)
            let upper = max(anchorIndex, targetIndex)
            let rangeIDs = orderedIDs[lower...upper]
            if extending {
                selectedIDs.formUnion(rangeIDs)
            } else {
                selectedIDs = Set(rangeIDs)
            }
        } else if extending {
            if selectedIDs.contains(item.id) {
                selectedIDs.remove(item.id)
            } else {
                selectedIDs.insert(item.id)
            }
            lastSelectedID = item.id
        } else {
            selectedIDs = [item.id]
            lastSelectedID = item.id
        }
    }

    func clearSelection() {
        selectedIDs.removeAll()
        lastSelectedID = nil
    }

    // MARK: - Adding, pinning, and removing

    func add(urls: [URL]) {
        guard !urls.isEmpty else { return }

        var knownPaths = Set(items.map(\.id))
        var newItems: [ShelfItem] = []

        for url in urls {
            guard
                let item = ShelfItem.make(url: url, language: language),
                !knownPaths.contains(item.id)
            else {
                continue
            }

            knownPaths.insert(item.id)
            newItems.append(item)
        }

        guard !newItems.isEmpty else {
            showToast(strings.itemAlreadyOnShelf, symbol: "info.circle.fill")
            return
        }

        items.insert(contentsOf: newItems, at: 0)
        // A file landing on the shelf belongs in view: reopen the drop
        // area if the user had closed it.
        selectTab(.files)
        persist()
        showToast(
            strings.itemsAddedText(newItems.count),
            symbol: "checkmark.circle.fill"
        )
    }

    func addDroppedImage(_ image: NSImage) {
        guard let url = SnippetStore.saveImage(image) else { return }
        add(urls: [url])
    }

    func addDroppedText(_ text: String) {
        guard let url = SnippetStore.saveText(text) else { return }
        add(urls: [url])
    }

    func togglePin(_ item: ShelfItem) {
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[index].isPinned.toggle()
        let isPinned = items[index].isPinned
        persist()
        showToast(
            isPinned ? strings.itemPinned : strings.itemUnpinned,
            symbol: isPinned ? "pin.fill" : "pin.slash"
        )
    }

    func remove(_ item: ShelfItem) {
        if let index = items.firstIndex(where: { $0.id == item.id }) {
            recordRemoval([RemovedItemEntry(index: index, item: items[index])])
        }
        items.removeAll { $0.id == item.id }
        selectedIDs.remove(item.id)
        if lastSelectedID == item.id {
            lastSelectedID = nil
        }
        persist()
        showToast(strings.removedFromShelf, symbol: "minus.circle.fill")
    }

    func removeSelected() {
        let targets = selectedIDs
        guard !targets.isEmpty else { return }
        let entries = items.enumerated().compactMap { index, item in
            targets.contains(item.id) ? RemovedItemEntry(index: index, item: item) : nil
        }
        recordRemoval(entries)
        items.removeAll { targets.contains($0.id) }
        clearSelection()
        persist()
        showToast(strings.removedFromShelf, symbol: "minus.circle.fill")
    }

    func clear() {
        guard !items.isEmpty else { return }

        let hasPinned = items.contains(where: \.isPinned)
        let entries = items.enumerated().compactMap { index, item in
            item.isPinned ? nil : RemovedItemEntry(index: index, item: item)
        }
        recordRemoval(entries)
        items.removeAll { !$0.isPinned }
        selectedIDs = selectedIDs.intersection(Set(items.map(\.id)))
        persist()

        if hasPinned && !items.isEmpty {
            showToast(strings.pinnedItemsKept, symbol: "pin.fill")
        } else {
            showToast(strings.shelfCleared, symbol: "trash.fill")
        }
    }

    // MARK: - Undo removal

    private func recordRemoval(_ entries: [RemovedItemEntry]) {
        guard !entries.isEmpty else { return }
        removalUndoStack.append(entries)
        if removalUndoStack.count > 20 {
            removalUndoStack.removeFirst(removalUndoStack.count - 20)
        }
        canUndoRemoval = true
    }

    /// Restores the most recently removed batch at its original positions.
    /// Wired to ⌘Z in ShelfController's key monitor.
    @discardableResult
    func undoLastRemoval() -> Bool {
        guard let batch = removalUndoStack.popLast() else {
            canUndoRemoval = false
            return false
        }
        canUndoRemoval = !removalUndoStack.isEmpty

        var restored = 0
        for entry in batch.sorted(by: { $0.index < $1.index }) {
            guard !items.contains(where: { $0.id == entry.item.id }) else { continue }
            items.insert(entry.item, at: min(entry.index, items.count))
            restored += 1
        }

        guard restored > 0 else { return false }
        persist()
        showToast(strings.undoDone, symbol: "arrow.uturn.backward.circle.fill")
        return true
    }

    func zipSelected() {
        let targets = selectedItems
        guard !targets.isEmpty else { return }

        let urls = targets.map(\.url)
        Task.detached(priority: .userInitiated) {
            let archiveURL = SnippetStore.createZipArchive(from: urls)
            await MainActor.run { [weak self] in
                guard let self else { return }
                if let archiveURL {
                    self.add(urls: [archiveURL])
                    self.showToast(self.strings.archiveCreated, symbol: "doc.zipper")
                } else {
                    self.showToast(self.strings.archiveFailed, symbol: "exclamationmark.triangle.fill")
                }
            }
        }
    }

    // MARK: - Clipboard

    func copy(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }

        guard writeToPasteboard(items) else {
            showToast(strings.clipboardWriteFailed, symbol: "exclamationmark.triangle.fill")
            return
        }

        showToast(
            strings.itemsCopiedText(items.count),
            symbol: "doc.on.doc.fill"
        )
    }

    /// Copies the item to the pasteboard and removes it from the shelf.
    ///
    /// The file on disk is left untouched.
    func cut(_ item: ShelfItem) {
        guard writeToPasteboard([item]) else {
            showToast(strings.clipboardWriteFailed, symbol: "exclamationmark.triangle.fill")
            return
        }

        items.removeAll { $0.id == item.id }
        persist()
        showToast(strings.cutDone, symbol: "scissors")
    }

    func pasteFromPasteboard() {
        let urls = Self.fileURLs(on: .general)
        if !urls.isEmpty {
            add(urls: urls)
            return
        }

        if let image = NSImage(pasteboard: .general),
            let savedURL = SnippetStore.saveImage(image)
        {
            add(urls: [savedURL])
            return
        }

        if let text = NSPasteboard.general.string(forType: .string),
            let savedURL = SnippetStore.saveText(text)
        {
            add(urls: [savedURL])
            return
        }

        showToast(strings.noFilesOnClipboard, symbol: "doc.on.clipboard")
    }

    // MARK: - Persistence

    private func restore() {
        guard let paths = defaults.stringArray(forKey: Self.storageKey) else { return }
        let pinnedPaths = Set(defaults.stringArray(forKey: Self.pinnedKey) ?? [])

        let restored = paths.compactMap { path in
            ShelfItem.make(
                url: URL(fileURLWithPath: path),
                language: language,
                isPinned: pinnedPaths.contains(path)
            )
        }

        items = restored

        if restored.count != paths.count {
            persist()
        }
    }

    private func persist() {
        defaults.set(items.map(\.url.path), forKey: Self.storageKey)
        defaults.set(items.filter(\.isPinned).map(\.url.path), forKey: Self.pinnedKey)
    }

    // MARK: - Helpers

    private func writeToPasteboard(_ items: [ShelfItem]) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.writeObjects(items.map { $0.url as NSURL })
    }

    private static func fileURLs(on pasteboard: NSPasteboard) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true
        ]

        let objects =
            pasteboard.readObjects(
                forClasses: [NSURL.self],
                options: options
            ) ?? []

        return objects.compactMap { object in
            if let url = object as? URL {
                return url
            }
            if let url = object as? NSURL {
                return url as URL
            }
            return nil
        }
    }

    func showToast(_ text: String, symbol: String) {
        let toast = ShelfToast(text: text, symbol: symbol)
        self.toast = toast
        toastTask?.cancel()

        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1_700))

            guard !Task.isCancelled, self?.toast?.id == toast.id else { return }
            self?.toast = nil
        }
    }
}
