import AppKit
import Combine
import Foundation
import SwiftUI

/// Transient confirmation shown at the bottom of the shelf.
struct ShelfToast: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let symbol: String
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
    @Published private(set) var catFurColor: CatFurColor
    @Published private(set) var enabledHeaderTools: Set<HeaderTool>
    @Published private(set) var hideWhenFullScreen: Bool
    @Published private(set) var quickPasteEnabled: Bool

    /// Whether the Apple Intelligence chat bar is open inside the island.
    @Published var isIntelligenceChatVisible = false

    // MARK: Intelligence chat backend

    /// Which model answers the intelligence chat: Apple's on-device model
    /// or a local LLM server (Ollama, LM Studio, OpenAI-compatible).
    @Published private(set) var chatBackend: ChatBackend
    /// Server address for the selected local backend (preset fallback).
    @Published private(set) var llmBaseURL: String
    /// Model name for the selected local backend; empty = first advertised.
    @Published private(set) var llmModelName: String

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

    private static let storageKey = "raf.shelf.paths.v1"
    private static let pinnedKey = "raf.shelf.pinned.v1"
    private static let languageKey = "raf.language.v1"
    private static let appearanceKey = "raf.appearance.v1"
    private static let multiMonitorKey = "raf.multiMonitor.v1"
    private static let hotkeyKey = "raf.globalHotkey.v1"
    private static let animateMusicVisualizerKey = "raf.animateMusicVisualizer.v1"
    private static let showMusicWhenClosedKey = "raf.showMusicWhenClosed.v1"
    private static let closedIslandCatKey = "raf.closedIslandCat.v1"
    private static let catFurColorKey = "raf.catFurColor.v1"
    private static let enabledHeaderToolsKey = "raf.enabledHeaderTools.v1"
    private static let hideWhenFullScreenKey = "raf.hideWhenFullScreen.v1"
    private static let quickPasteKey = "raf.quickPaste.v1"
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
    private static let closedIslandLayoutModeKey = "raf.closedIslandLayoutMode.v1"
    private static let onboardingCompletedKey = "raf.onboardingCompleted.v1"
    private static let chatBackendKey = "raf.chatBackend.v1"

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

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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

        let storedChatBackend = defaults.string(forKey: Self.chatBackendKey)
        let initialChatBackend =
            storedChatBackend.flatMap(ChatBackend.init(rawValue:)) ?? .appleIntelligence
        self.chatBackend = initialChatBackend
        self.llmBaseURL =
            defaults.string(forKey: Self.llmBaseURLKey(for: initialChatBackend))
            ?? initialChatBackend.defaultBaseURL
        self.llmModelName =
            defaults.string(forKey: Self.llmModelKey(for: initialChatBackend)) ?? ""

        let storedClosedWidgets = (defaults.stringArray(forKey: Self.closedWidgetsEnabledKey) ?? [])
            .compactMap(ClosedIslandWidget.init(rawValue:))
        self.closedWidgetsEnabled =
            storedClosedWidgets.isEmpty ? Set(ClosedIslandWidget.allCases) : Set(storedClosedWidgets)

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

        self.closedIslandCatEnabled =
            defaults.object(forKey: Self.closedIslandCatKey) == nil
            ? true : defaults.bool(forKey: Self.closedIslandCatKey)

        self.catFurColor =
            defaults.string(forKey: Self.catFurColorKey)
            .flatMap(CatFurColor.init(rawValue:)) ?? .white

        if let storedTools = defaults.stringArray(forKey: Self.enabledHeaderToolsKey) {
            self.enabledHeaderTools = Set(storedTools.compactMap(HeaderTool.init(rawValue:)))
        } else {
            self.enabledHeaderTools = Set(HeaderTool.allCases)
        }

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

    /// The full configuration for the currently selected chat backend.
    var llmConfiguration: LLMConfiguration {
        LLMConfiguration(backend: chatBackend, baseURL: llmBaseURL, modelName: llmModelName)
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
        llmModelName = defaults.string(forKey: Self.llmModelKey(for: newBackend)) ?? ""
    }

    func setLLMBaseURL(_ value: String) {
        guard llmBaseURL != value else { return }
        llmBaseURL = value
        defaults.set(value, forKey: Self.llmBaseURLKey(for: chatBackend))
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
            case .calendar: return includeActivities && hasCalendar
            case .battery:
                return includeActivities && shouldShowClosedBattery(percent: batteryPercent, isCharging: isCharging)
            }
        }
    }

    /// Balances the two wings when one side has multiple active widgets and
    /// the other side is empty, so an island never shows a double-widget
    /// wing opposite an empty wing.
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

        if left.count >= 2, right.isEmpty {
            right.append(left.removeLast())
        } else if right.count >= 2, left.isEmpty {
            left.append(right.removeFirst())
        }

        return (left, right)
    }

    func setClosedIslandCatEnabled(_ enabled: Bool) {
        guard closedIslandCatEnabled != enabled else { return }
        closedIslandCatEnabled = enabled
        defaults.set(enabled, forKey: Self.closedIslandCatKey)
    }

    func setCatFurColor(_ color: CatFurColor) {
        guard catFurColor != color else { return }
        catFurColor = color
        defaults.set(color.rawValue, forKey: Self.catFurColorKey)
    }

    /// The island cat occasionally drops a small gift note onto the shelf.
    /// Inserted silently and without animations (no toast, no panel
    /// pop-up, no spring transaction) so the gift never makes the island
    /// bounce when it appears.
    func dropCatGift() {
        guard let url = SnippetStore.saveCatGift(message: strings.catGiftNote) else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            add(urls: [url], announce: false)
        }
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

    // MARK: - Selection

    func select(_ item: ShelfItem, extending: Bool = false, range: Bool = false) {
        if range, let anchorID = lastSelectedID,
            let anchorIndex = items.firstIndex(where: { $0.id == anchorID }),
            let targetIndex = items.firstIndex(where: { $0.id == item.id })
        {
            let lower = min(anchorIndex, targetIndex)
            let upper = max(anchorIndex, targetIndex)
            let rangeIDs = items[lower...upper].map(\.id)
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

    func add(urls: [URL], announce: Bool = true) {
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
            if announce {
                showToast(strings.itemAlreadyOnShelf, symbol: "info.circle.fill")
            }
            return
        }

        items.insert(contentsOf: newItems, at: 0)
        persist()
        if announce {
            showToast(
                strings.itemsAddedText(newItems.count),
                symbol: "checkmark.circle.fill"
            )
        }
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
        items.removeAll { targets.contains($0.id) }
        clearSelection()
        persist()
        showToast(strings.removedFromShelf, symbol: "minus.circle.fill")
    }

    func clear() {
        guard !items.isEmpty else { return }

        let hasPinned = items.contains(where: \.isPinned)
        items.removeAll { !$0.isPinned }
        selectedIDs = selectedIDs.intersection(Set(items.map(\.id)))
        persist()

        if hasPinned && !items.isEmpty {
            showToast(strings.pinnedItemsKept, symbol: "pin.fill")
        } else {
            showToast(strings.shelfCleared, symbol: "trash.fill")
        }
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
