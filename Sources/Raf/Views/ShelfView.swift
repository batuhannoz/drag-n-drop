import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The complete contents of the shelf island.
struct ShelfView: View {
    @ObservedObject var model: ShelfModel
    @ObservedObject var nowPlaying: NowPlayingController
    @ObservedObject var timer: ShelfTimerController
    @ObservedObject var clipboard: ClipboardHistoryController
    @ObservedObject var activities: ClosedIslandController
    @ObservedObject var chat: IntelligenceChatController
    @ObservedObject var notepad: NotepadStore
    @StateObject private var islandCat = IslandCatController()
    let onAddFiles: () -> Void
    let onQuickLook: (ShelfItem) -> Void
    let onShare: ([ShelfItem]) -> Void
    let onStartTimer: (Int) -> Void
    let onStartPomodoro: () -> Void
    let onSelectTab: (ShelfTab) -> Void
    let onShowSettings: () -> Void
    let onToggleMediaBar: () -> Void
    let onResetTimer: () -> Void

    var body: some View {
        let listHeight = ShelfLayout.listHeight(
            forItemCount: model.items.count,
            viewMode: model.shelfViewMode,
            groupCount: model.displayGroupHeaderCount
        )
        let isFilesTab = model.activeTab == .files
        let mediaCount = model.isMediaBarVisible && isFilesTab ? nowPlaying.items.count : 0
        let hasMedia = mediaCount > 0
        let hasTimer = timer.isActive
        let hasDropArea = isFilesTab
        let hasSelection = model.hasMultipleSelection && hasDropArea
        let hasClipboard = model.isClipboardHistoryVisible
        let hasChat = model.isIntelligenceChatVisible
        let hasNotepad = model.isNotepadVisible
        let bubbleHeight = ShelfLayout.bubbleHeight(
            forItemCount: model.items.count,
            topInset: model.topInset,
            mediaCount: mediaCount,
            hasTimer: hasTimer,
            hasSelection: hasSelection,
            hasClipboard: hasClipboard,
            hasIntelligenceChat: hasChat,
            hasDropArea: hasDropArea,
            hasNotepad: hasNotepad,
            intelligenceChatHeight: model.intelligenceChatHeight,
            viewMode: model.shelfViewMode,
            groupCount: model.displayGroupHeaderCount,
            hasFooter: isFilesTab
        )

        // Presentation mode hides the cat along with the island.
        // The intelligence indicator is also a cat, so the roaming
        // island cat is disabled while it shows: the two must never
        // be on the island at the same time. (The widget-enabled
        // half of the check matters: with the indicator widget off,
        // no indicator cat is rendered and the roamer may stay.)
        let intelligenceCatActive =
            model.isClosedWidgetEnabled(.intelligence) && model.intelligenceWingActivity != .none
        let catEnabled =
            model.closedIslandCatEnabled && !model.isPresentationActive && !intelligenceCatActive
        // Render-side twin of the `catEnabled` gate above: `onChange`
        // only stops the roamer a beat after the activity flips, so
        // gating the overlay (and the empty-wing width it opens) on
        // the activity directly in this pass makes two cats in one
        // frame impossible by construction.
        let roamingCatVisible = islandCat.isVisible && !intelligenceCatActive

        let playingMusic = nowPlaying.items.contains(where: \.state.isPlaying)
        let hasMusicWidget = model.showMusicWhenClosed && playingMusic
        let primaryActive = model.closedPrimaryWidgetActive(
            hasItems: !model.items.isEmpty,
            hasTimer: hasTimer,
            hasMusic: hasMusicWidget
        )
        let includeActivities = primaryActive || model.closedActivitiesCanOpenPeek
        let balancedWings = model.balancedClosedWidgets(
            hasItems: !model.items.isEmpty,
            hasTimer: hasTimer,
            hasMusic: hasMusicWidget,
            hasCalendar: activities.nextEventStart != nil,
            batteryPercent: activities.batteryPercent,
            isCharging: activities.isCharging,
            includeActivities: includeActivities
        )
        let leftWidgets = balancedWings.left
        let rightWidgets = balancedWings.right
        // Automatic mode derives geometry from the notch size; custom mode
        // uses the stored manual values. Everything downstream reads this.
        let geometry = model.closedIslandGeometry
        let wingContentWidth = { (widgets: [ClosedIslandWidget]) -> CGFloat in
            ShelfLayout.closedWingWidth(
                widgets: widgets,
                minimumWidth: geometry.wingWidth,
                itemCount: model.items.count,
                padding: geometry.outerInset,
                widgetSpacing: geometry.widgetSpacing,
                intelligenceActivity: model.intelligenceWingActivity,
                batteryShowsPercent: model.batteryShowPercentText
            )
        }
        let wingWidth = ShelfLayout.closedWingSlotWidth(
            left: wingContentWidth(leftWidgets),
            right: wingContentWidth(rightWidgets),
            catVisible: roamingCatVisible
        )
        let peekActive = !leftWidgets.isEmpty || !rightWidgets.isEmpty || roamingCatVisible
        // Identity of the wing icons; a change means a new icon appeared,
        // which wakes a sleeping cat.
        let wingSignature = "\(leftWidgets)|\(rightWidgets)"
        let musicWidgetPresent =
            leftWidgets.contains(.music) || rightWidgets.contains(.music)
        let collapsedHeight = model.closedDisplayHeight(compactHeight: model.compactSize.height)
        let islandWidth = wingWidth * 2 + model.compactSize.width
        // The window (ShelfController) is as wide as the symmetric
        // closed canvas when crowded wings outgrow the shelf. The
        // expanded island must take that same width — opening at the
        // fixed shelf width instead narrowed the island around the
        // wing icons and clipped them at the shape's edges.
        let closedCanvasWidth = ShelfLayout.closedCanvasWidth(
            compactWidth: model.compactSize.width,
            leftWingWidth: wingWidth,
            rightWingWidth: wingWidth
        )
        let expandedWindowWidth = ShelfLayout.expandedWindowWidth(closedWidth: closedCanvasWidth)
        // The open island keeps one width: the closed wing widgets are
        // hidden then, and letting them stretch it made the panel jump
        // whenever one appeared (the AI indicator on sending a message).
        let innerWidth = model.isExpanded ? ShelfLayout.expandedWidth : islandWidth

        ZStack(alignment: .top) {
            bubbleBody(
                listHeight: listHeight,
                hasMedia: hasMedia,
                hasTimer: hasTimer,
                hasSelection: hasSelection,
                hasClipboard: hasClipboard,
                hasChat: hasChat,
                hasNotepad: hasNotepad,
                hasDropArea: hasDropArea
            )
            .frame(width: ShelfLayout.width, height: bubbleHeight)
            .opacity(model.isExpanded ? 1 : 0)
            .blur(radius: model.isExpanded || RafAnimation.reducesMotion ? 0 : 8)
            .scaleEffect(model.isExpanded || RafAnimation.reducesMotion ? 1 : 0.94, anchor: .top)
            .animation(
                model.isExpanded ? RafAnimation.contentIn : RafAnimation.contentOut,
                value: model.isExpanded
            )

            if peekActive {
                collapsedPeekView(
                    leftWidgets: leftWidgets,
                    rightWidgets: rightWidgets,
                    wingWidth: wingWidth,
                    geometry: geometry
                )
                .frame(width: islandWidth, height: collapsedHeight)
                .opacity(model.isExpanded ? 0 : 1)
                .animation(RafAnimation.contentOut, value: model.isExpanded)
                .allowsHitTesting(false)
            }

            // The cat has its own lane beside the notch. Never rendered
            // together with the intelligence indicator cat — see
            // `roamingCatVisible`.
            if roamingCatVisible {
                islandCatOverlay(
                    width: islandWidth,
                    height: collapsedHeight,
                    notchWidth: model.compactSize.width
                )
            }
        }
        .frame(
            width: innerWidth,
            height: model.isExpanded ? bubbleHeight : collapsedHeight,
            alignment: .top
        )
        .background { bubbleBackground }
        .overlay { border }
        .overlay { dropHighlight }
        .clipShape(IslandShape(bottomRadius: bottomRadius))
        .animation(RafAnimation.morphWidth, value: "\(islandWidth)|\(model.isExpanded)")
        // Height changes (add/remove item, selection bar, ...) ease on this
        // curve — matching the animated window resize in ShelfController.
        // Being innermost, it also wins over the toast spring below, which
        // previously sprang the height whenever a toast fired in the same
        // transaction as a deletion, overshooting the island's bottom edge.
        .animation(RafAnimation.morphHeight, value: bubbleHeight)
        // The outer frame is the island height plus the reserved toast
        // strip underneath it, matching `ShelfLayout.windowSize`, so
        // the island stays flush with the top of the screen.
        .frame(
            width: expandedWindowWidth,
            height: bubbleHeight + ShelfLayout.toastReservedHeight,
            alignment: .top
        )
        // The toast lives OUTSIDE the clipped island container and
        // below it, in the reserved transparent strip: anchored to
        // the tall outer frame it drops just under the island in
        // both expanded and collapsed modes instead of covering the
        // footer's content.
        .overlay(alignment: .top) {
            toast(bubbleHeight: bubbleHeight, collapsedHeight: collapsedHeight)
        }
        // Drops on the island are handled by the hosting view
        // (FirstMouseHostingView): SwiftUI's own onDrop destination
        // view sits in front of the hosting view and would swallow
        // drag events before the drop ring could observe them.
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.15), value: model.isDropTargeted)
        .animation(RafAnimation.snappy, value: model.toast)
        .onReceive(NotificationCenter.default.publisher(for: .rafTriggerIslandCat)) { note in
            islandCat.triggerNow(action: note.object as? IslandCatController.Action)
        }
        .onReceive(NotificationCenter.default.publisher(for: .rafTriggerIslandCatDance)) { _ in
            islandCat.triggerNow(action: .walking)
            islandCat.danceForTesting()
        }
        .onReceive(NotificationCenter.default.publisher(for: .rafTriggerIslandCatPet)) { _ in
            if roamingCatVisible {
                islandCat.pet()
            } else {
                islandCat.triggerNow(action: .walking)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                    islandCat.pet()
                }
            }
        }

        .onAppear {
            islandCat.configure(
                enabled: catEnabled,
                hasWidgets: !leftWidgets.isEmpty || !rightWidgets.isEmpty,
                animationIntensity: model.catAnimationIntensity
            )
        }
        .onChange(of: catEnabled) { _, enabled in
            islandCat.configure(
                enabled: enabled,
                hasWidgets: !leftWidgets.isEmpty || !rightWidgets.isEmpty,
                animationIntensity: model.catAnimationIntensity
            )
        }
        .onChange(of: peekActive) { _, _ in
            islandCat.configure(
                enabled: catEnabled,
                hasWidgets: !leftWidgets.isEmpty || !rightWidgets.isEmpty,
                animationIntensity: model.catAnimationIntensity
            )
        }
        .onChange(of: model.catAnimationIntensity) { _, intensity in
            islandCat.configure(
                enabled: catEnabled,
                hasWidgets: !leftWidgets.isEmpty || !rightWidgets.isEmpty,
                animationIntensity: intensity
            )
        }
        .onChange(of: wingSignature) { _, _ in
            islandCat.wakeUp()
        }
        .onChange(of: musicWidgetPresent) { _, present in
            // Music waking the cat triggers a brief stretch, then a calm walk
            // to the opposite wing before it joins the beat.
            if present {
                islandCat.fleeToOtherWing()
            }
        }
    }

    private func bubbleBody(
        listHeight: CGFloat,
        hasMedia: Bool,
        hasTimer: Bool,
        hasSelection: Bool,
        hasClipboard: Bool,
        hasChat: Bool,
        hasNotepad: Bool,
        hasDropArea: Bool
    ) -> some View {
        VStack(spacing: 0) {
            Color.clear
                .frame(height: model.topInset)

            header
            hairline

            if hasClipboard {
                ClipboardHistoryBar(
                    history: clipboard,
                    strings: model.strings,
                    onCopy: copyClipboardEntry,
                    onRemove: { clipboard.remove($0) },
                    onClear: { clipboard.clear() },
                    onTogglePin: { clipboard.togglePin($0) },
                    onRecognizeText: recognizeClipboardImageText,
                    onSummarize: summarizeClipboardEntry
                )
                .rafSection()
                hairline
            }

            if hasChat {
                IntelligenceChatView(
                    chat: chat,
                    strings: model.strings,
                    configuration: model.llmConfiguration,
                    height: model.intelligenceChatHeight,
                    onHeightChange: { newHeight in
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            model.setIntelligenceChatHeight(newHeight)
                        }
                    },
                    onCopied: {
                        model.showToast(model.strings.clipboardHistoryCopied, symbol: "doc.on.clipboard.fill")
                    },
                    onSelectModel: { model.setLLMModelName($0) },
                    onSelectBackend: { model.setChatBackend($0) }
                )
                .rafSection()
                hairline
            }

            if hasNotepad {
                NotepadView(store: notepad, strings: model.strings)
                    .rafSection()
                hairline
            }

            if hasMedia {
                NowPlayingBar(
                    nowPlaying: nowPlaying,
                    strings: model.strings,
                    animateVisualizer: model.animateMusicVisualizer
                )
                hairline
            }

            if hasTimer {
                TimerBar(timer: timer, strings: model.strings, onResetTimer: onResetTimer)
                hairline
            }

            if hasDropArea {
                content
                    .frame(height: listHeight)

                if hasSelection {
                    hairline
                    selectionBar
                }
            }

            if hasDropArea {
                hairline
                footer
            } else {
                Color.clear.frame(height: ShelfLayout.tabBottomPadding)
            }
        }
    }

    // MARK: - Collapsed peek

    private func islandCatOverlay(width: CGFloat, height: CGFloat, notchWidth: CGFloat) -> some View {
        islandCatSprite(facingRight: islandCat.facingRight)
            .offset(
                x: ShelfLayout.catCenter(
                    side: islandCat.side,
                    depth: islandCat.depth,
                    notchWidth: notchWidth
                )
            )
            .animation(.linear(duration: islandCat.travelDuration), value: islandCat.depth)
            .frame(width: width, height: height)
            // Whatever is behind the notch is hidden, also on displays
            // without a physical one.
            .mask {
                HStack(spacing: notchWidth) {
                    Color.white
                    Color.white
                }
            }
    }

    private func islandCatSprite(facingRight: Bool) -> some View {
        PixelCatView(
            action: islandCat.action,
            stepPhase: islandCat.stepPhase,
            facingRight: facingRight,
            fur: model.catFurColor,
            outfit: model.catOutfitPreference.resolvedOutfit(),
            dance: islandCat.forceDance || nowPlaying.items.contains(where: { $0.state.isPlaying }),
            loved: islandCat.isLoved,
            isMoving: islandCat.isMoving,
            ambientEnabled: model.catAmbientEnabled,
            animationIntensity: model.catAnimationIntensity
        )
        .onTapGesture {
            islandCat.pet()
        }
    }

    private func collapsedPeekView(
        leftWidgets: [ClosedIslandWidget],
        rightWidgets: [ClosedIslandWidget],
        wingWidth: CGFloat,
        geometry: ClosedIslandGeometry
    ) -> some View {
        HStack(spacing: 0) {
            closedWing(widgets: leftWidgets, width: wingWidth, geometry: geometry, alignment: .leading)

            Color.clear
                .frame(
                    width: model.compactSize.width,
                    height: model.closedDisplayHeight(compactHeight: model.compactSize.height)
                )

            closedWing(widgets: rightWidgets, width: wingWidth, geometry: geometry, alignment: .trailing)
        }
    }

    /// Widgets sit at the same inset from their own outer edge, so the two
    /// wings mirror each other.
    private func closedWing(
        widgets: [ClosedIslandWidget],
        width: CGFloat,
        geometry: ClosedIslandGeometry,
        alignment: HorizontalAlignment
    ) -> some View {
        HStack(spacing: geometry.widgetSpacing) {
            ForEach(widgets, id: \.self) { widget in
                closedWidgetView(widget, facingRight: alignment == .leading)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .padding(.horizontal, geometry.outerInset)
        .frame(
            width: width,
            height: model.closedDisplayHeight(compactHeight: model.compactSize.height),
            alignment: alignment == .leading ? .leading : .trailing
        )
    }

    private func closedWidgetView(_ widget: ClosedIslandWidget, facingRight: Bool) -> some View {
        // fixedSize keeps SwiftUI from compressing/truncating the widget's
        // text if the wing's estimated width ever falls short of the real
        // glyph widths; any small overflow eats into the wing padding
        // instead of making numbers disappear.
        Group {
            switch widget {
            case .items:
                HStack(spacing: 4) {
                    Image(systemName: "tray.full.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)

                    Text("\(model.items.count)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }

            case .timer:
                Text(timer.formattedRemaining)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.orange)

            case .music:
                if let playingItem = nowPlaying.items.first(where: { $0.state.isPlaying }) {
                    collapsedMediaArtwork(for: playingItem)
                }

            case .intelligence:
                // The mini cat does the indicating: batting its yarn
                // ball while a request works, celebrating with hearts
                // when one finishes, asleep when one fails. It faces
                // the notch (`facingRight` on the left wing), so the
                // yarn ball plays in front of its paw. The cat is
                // centered in a slot as wide as its reserved wing
                // width, with equal padding on both sides, so it
                // sits midway between the notch and the wing's
                // outer corner instead of hugging either edge.
                let activity = model.intelligenceWingActivity
                if activity != .none {
                    IntelligenceCatIndicatorView(
                        activity: activity,
                        facingRight: facingRight,
                        fur: model.catFurColor,
                        outfit: model.catOutfitPreference.resolvedOutfit()
                    )
                    .frame(
                        width: ClosedIslandWidget.intelligence.contentWidth(
                            itemCount: model.items.count,
                            intelligenceActivity: activity),
                        alignment: .center
                    )
                }

            case .calendar:
                if let eventTime = activities.nextEventTimeText {
                    HStack(spacing: 2) {
                        Image(systemName: "calendar")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                        Text(eventTime)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                    .help(activities.nextEventTitle ?? model.strings.nextEventLabel)
                }

            case .battery:
                if let percent = activities.batteryPercent {
                    let isLow = !activities.isCharging && percent <= model.batteryLowThreshold
                    HStack(spacing: 2) {
                        Image(systemName: batterySymbol(for: percent))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(
                                activities.isCharging
                                    ? Color.green
                                    : (isLow ? Color.orange : Color.white.opacity(0.75))
                            )

                        if model.batteryShowPercentText {
                            Text("\(percent)%")
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(isLow ? Color.orange : Color.white)
                        }
                    }
                    .animation(.easeInOut(duration: 0.35), value: isLow)
                }

            case .cpu:
                // First sample after enabling is a baseline only, so a
                // dim placeholder keeps the wing width stable until
                // the first real reading lands (~2s).
                HStack(spacing: 2) {
                    Image(systemName: "cpu")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.orange)

                    if let percent = activities.systemStats?.cpuPercent {
                        Text("\(Int(percent.rounded()))%")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                    } else {
                        Text("--%")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                }
                .help(
                    activities.systemStats?.cpuPercent.map {
                        "CPU: \(Int($0.rounded()))%"
                    } ?? "CPU")

            case .memory:
                HStack(spacing: 2) {
                    Image(systemName: "memorychip")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 0.25, green: 0.85, blue: 0.75))

                    if let stats = activities.systemStats {
                        Text("\(Int(stats.memoryUsedPercent.rounded()))%")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                    } else {
                        Text("--%")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                }
                .help(
                    activities.systemStats.map {
                        "\(ByteCountFormatter.string(fromByteCount: Int64($0.memoryUsedBytes), countStyle: .memory)) / \(ByteCountFormatter.string(fromByteCount: Int64($0.memoryTotalBytes), countStyle: .memory))"
                    } ?? "RAM")

            case .network:
                HStack(spacing: 2) {
                    Image(systemName: "arrow.down.arrow.up")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color(red: 0.4, green: 0.65, blue: 1.0))

                    if let stats = activities.systemStats,
                        let download = stats.downloadBytesPerSecond,
                        let upload = stats.uploadBytesPerSecond
                    {
                        Text(
                            "↓\(SystemStatsSampler.formatRate(download)) ↑\(SystemStatsSampler.formatRate(upload))"
                        )
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.white)
                    } else {
                        Text("↓-- ↑--")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.45))
                    }
                }
                .help(
                    activities.systemStats.flatMap { stats in
                        guard let download = stats.downloadBytesPerSecond,
                            let upload = stats.uploadBytesPerSecond
                        else { return nil }
                        return
                            "↓ \(ByteCountFormatter.string(fromByteCount: Int64(download), countStyle: .file)) /s · ↑ \(ByteCountFormatter.string(fromByteCount: Int64(upload), countStyle: .file)) /s"
                    } ?? "Network")
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            ShelfTabBar(
                tabs: ShelfTab.allCases.filter { tab in
                    tab.headerTool.map(model.isHeaderToolEnabled) ?? true
                },
                selection: model.activeTab,
                strings: model.strings
            ) { tab in
                // No animation: the window resizes in this same turn.
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    onSelectTab(tab)
                }
            }

            actionsMenu
        }
        .padding(.horizontal, 10)
        .frame(height: ShelfLayout.headerHeight)
    }

    /// Everything that is an action rather than a place lives here.
    private var actionsMenu: some View {
        ZStack {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(timer.isActive ? Color.orange : RafColor.secondaryLabel)
                .frame(width: 28, height: 28)
                .background(Circle().fill(RafColor.quaternaryFill))

            Menu {
                if model.isHeaderToolEnabled(.paste) {
                    Button(model.strings.pasteHelp, systemImage: "doc.on.clipboard") {
                        model.pasteFromPasteboard()
                    }
                }
                if model.isHeaderToolEnabled(.screenshot) {
                    Button(model.strings.screenshotHelp, systemImage: "camera.viewfinder") {
                        captureScreenshotToShelf()
                    }
                }
                if model.isHeaderToolEnabled(.eyedropper) {
                    Button(model.strings.pickColorHelp, systemImage: "eyedropper") {
                        pickColorFromScreen()
                    }
                }
                if model.isHeaderToolEnabled(.timer) {
                    Menu {
                        timerMenuItems
                    } label: {
                        Label(model.strings.timerTitle, systemImage: "timer")
                    }
                }
                Divider()
                if !nowPlaying.items.isEmpty {
                    Button(
                        model.language == .turkish ? "Şimdi Çalıyor" : "Now Playing",
                        systemImage: model.isMediaBarVisible ? "checkmark" : "play.circle"
                    ) {
                        onToggleMediaBar()
                    }
                }
                Button(model.language == .turkish ? "Ayarlar…" : "Settings…", systemImage: "gearshape") {
                    onShowSettings()
                }
            } label: {
                Color.clear
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28, height: 28)
        }
        .accessibilityLabel(model.language == .turkish ? "Eylemler" : "Actions")
    }

    @ViewBuilder
    private var timerMenuItems: some View {
        if timer.isActive {
            Button(timer.isRunning ? model.strings.pauseTimer : model.strings.resumeTimer) {
                timer.togglePause()
            }
            Button(model.strings.resetTimer, role: .destructive) {
                onResetTimer()
            }
            Divider()
        }
        ForEach([5, 15, 25, 45], id: \.self) { minutes in
            Button(model.strings.minutesText(minutes)) {
                onStartTimer(minutes)
            }
        }
        Divider()
        Button(model.strings.startPomodoro) {
            onStartPomodoro()
        }
    }

    private func captureScreenshotToShelf() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let filename = "Raf-Screenshot-\(formatter.string(from: Date())).png"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)

        Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            process.arguments = ["-i", url.path]
            try? process.run()
            process.waitUntilExit()

            guard process.terminationStatus == 0,
                FileManager.default.fileExists(atPath: url.path)
            else { return }

            await MainActor.run {
                model.add(urls: [url])
            }
        }
    }

    private func pickColorFromScreen() {
        NSColorSampler().show { color in
            guard let srgb = color?.usingColorSpace(.sRGB) else { return }
            let r = Int((srgb.redComponent * 255).rounded())
            let g = Int((srgb.greenComponent * 255).rounded())
            let b = Int((srgb.blueComponent * 255).rounded())
            let hex = String(format: "#%02X%02X%02X", r, g, b)

            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(hex, forType: .string)
            model.showToast(hex, symbol: "eyedropper")
        }
    }

    @ViewBuilder
    private func collapsedMediaArtwork(for item: NowPlayingItem) -> some View {
        if let image = mediaArtwork(for: item) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        } else {
            AudioVisualizerView(isAnimating: model.animateMusicVisualizer)
        }
    }

    private func mediaArtwork(for item: NowPlayingItem) -> NSImage? {
        if let data = item.artworkData, let image = NSImage(data: data) {
            return image
        }
        if nowPlaying.state == item.state, let image = nowPlaying.artworkImage {
            return image
        }
        return nowPlaying.applicationIcon(for: item.state.app)
    }

    private func batterySymbol(for percent: Int) -> String {
        if activities.isCharging { return "battery.100.bolt" }
        switch percent {
        case 75...: return "battery.100"
        case 50..<75: return "battery.75"
        case 25..<50: return "battery.50"
        default: return "battery.25"
        }
    }

    private func recognizeClipboardImageText(_ entry: ClipboardEntry) {
        guard let filename = entry.imageFilename,
            let image = NSImage(contentsOf: ClipboardHistoryController.imageURL(for: filename))
        else {
            model.showToast(model.strings.clipboardHistoryUnavailable, symbol: "exclamationmark.triangle.fill")
            return
        }

        Task { @MainActor in
            if let text = await OCRService.recognizeText(in: image) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
                model.showToast(model.strings.clipboardHistoryCopied, symbol: "text.viewfinder")
            } else {
                model.showToast(model.strings.textRecognitionFailed, symbol: "exclamationmark.triangle.fill")
            }
        }
    }

    private func summarizeClipboardEntry(_ entry: ClipboardEntry) {
        guard let text = entry.text else { return }

        Task { @MainActor in
            if let summary = await AppleIntelligence.summarize(text) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(summary, forType: .string)
                model.showToast(model.strings.summaryCopied, symbol: "sparkles")
            } else {
                model.showToast(model.strings.summaryUnavailable, symbol: "exclamationmark.triangle.fill")
            }
        }
    }

    private func copyClipboardEntry(_ entry: ClipboardEntry) {
        if clipboard.copyToPasteboard(entry) {
            model.showToast(model.strings.clipboardHistoryCopied, symbol: "doc.on.clipboard.fill")
        } else {
            model.showToast(model.strings.clipboardHistoryUnavailable, symbol: "exclamationmark.triangle.fill")
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if model.items.isEmpty {
            emptyState
                .transition(.opacity)
        } else {
            itemList
                .transition(.opacity)
        }
    }

    /// Row appearance: fade + a slight settle from the top. Removal is
    /// fade + shrink only (no move), so a deleting row never overshoots
    /// the island's animated bottom edge while the window resizes.
    private var itemTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.97, anchor: .top)),
            removal: .opacity.combined(with: .scale(scale: 0.96, anchor: .top))
        )
    }

    private var itemList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ShelfLayout.rowSpacing) {
                ForEach(model.displaySections) { section in
                    if !section.title.isEmpty {
                        HStack(spacing: 6) {
                            Text(section.title)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(RafColor.secondaryLabel)

                            Text("\(section.items.count)")
                                .font(.system(size: 11))
                                .foregroundStyle(RafColor.tertiaryLabel)

                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 4)
                        .padding(.top, 6)
                        .padding(.bottom, 2)
                    }

                    if model.shelfViewMode == .grid {
                        LazyVGrid(
                            columns: Array(
                                repeating: GridItem(.flexible(), spacing: ShelfLayout.gridCellSpacing),
                                count: ShelfLayout.gridColumns
                            ),
                            spacing: ShelfLayout.gridCellSpacing
                        ) {
                            ForEach(section.items) { item in
                                itemCell(item)
                                    .transition(itemTransition)
                            }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: ShelfLayout.rowSpacing) {
                            ForEach(section.items) { item in
                                itemRow(item)
                                    .transition(itemTransition)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, ShelfLayout.listPadding)
            // Remaining rows slide up to fill the gap when one is deleted,
            // and re-sorts/groupings animate instead of jumping.
            .animation(RafAnimation.listSync, value: model.displaySignature)
        }
    }

    private func itemRow(_ item: ShelfItem) -> some View {
        ShelfItemRow(
            item: item,
            strings: model.strings,
            isSelected: model.selectedIDs.contains(item.id),
            onSelect: { extending, range in
                model.select(item, extending: extending, range: range)
            },
            onOpen: {
                NSWorkspace.shared.open(item.url)
            },
            onQuickLook: {
                onQuickLook(item)
            },
            onShare: {
                onShare([item])
            },
            onTogglePin: {
                model.togglePin(item)
            },
            onCopy: {
                model.copy([item])
            },
            onCut: {
                model.cut(item)
            },
            onReveal: {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            },
            onRemove: {
                model.remove(item)
            }
        )
    }

    private func itemCell(_ item: ShelfItem) -> some View {
        ShelfItemGridCell(
            item: item,
            strings: model.strings,
            isSelected: model.selectedIDs.contains(item.id),
            onSelect: { extending, range in
                model.select(item, extending: extending, range: range)
            },
            onOpen: {
                NSWorkspace.shared.open(item.url)
            },
            onQuickLook: {
                onQuickLook(item)
            },
            onShare: {
                onShare([item])
            },
            onTogglePin: {
                model.togglePin(item)
            },
            onCopy: {
                model.copy([item])
            },
            onCut: {
                model.cut(item)
            },
            onReveal: {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            },
            onRemove: {
                model.remove(item)
            }
        )
    }

    private var emptyState: some View {
        let shape = RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
        return VStack(spacing: 4) {
            Image(systemName: model.isDropTargeted ? "arrow.down.circle.fill" : "tray.and.arrow.down")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(model.isDropTargeted ? Color.accentColor : RafColor.secondaryLabel)
                .frame(height: 36)
                .scaleEffect(model.isDropTargeted && !RafAnimation.reducesMotion ? 1.12 : 1)
                .contentTransition(.symbolEffect(.replace))
                .animation(RafAnimation.pop, value: model.isDropTargeted)

            Text(model.strings.dropFilesHere)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(RafColor.label)

            Text(model.strings.emptyStateSubtitle)
                .font(.system(size: 11))
                .foregroundStyle(RafColor.secondaryLabel)

            ShelfTextButton(
                title: model.strings.orChooseFiles,
                systemImage: "plus"
            ) {
                onAddFiles()
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            shape
                .fill(model.isDropTargeted ? Color.accentColor.opacity(0.16) : RafColor.quaternaryFill)
                .overlay {
                    shape.strokeBorder(
                        Color.accentColor.opacity(model.isDropTargeted ? 1 : 0),
                        lineWidth: 2
                    )
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
        }
        .animation(RafAnimation.snappy, value: model.isDropTargeted)
    }

    // MARK: - Selection bar

    private var selectionBar: some View {
        HStack(spacing: 6) {
            Text(model.strings.selectedCountText(model.selectedIDs.count))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.8))
                .contentTransition(.numericText())
                .animation(RafAnimation.snappy, value: model.selectedIDs.count)

            Spacer(minLength: 4)

            MultiFileDragView(
                urls: model.selectedItems.map(\.url),
                title: model.strings.dragSelected
            )
            .frame(height: 22)

            ShelfTextButton(
                title: model.strings.zipSelected,
                systemImage: "doc.zipper"
            ) {
                model.zipSelected()
            }

            ShelfTextButton(
                title: model.strings.share,
                systemImage: "square.and.arrow.up"
            ) {
                onShare(model.selectedItems)
            }

            ShelfTextButton(
                title: model.strings.removeSelected,
                systemImage: "trash",
                tint: Color(nsColor: .systemRed)
            ) {
                model.removeSelected()
            }
        }
        .padding(.horizontal, 16)
        .frame(height: ShelfLayout.selectionBarHeight)
    }

    // MARK: - Footer

    /// Count on the left; view options and bulk actions in one menu.
    private var footer: some View {
        HStack(spacing: 8) {
            Text(model.countText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(RafColor.secondaryLabel)
                .contentTransition(.numericText())
                .animation(RafAnimation.snappy, value: model.items.count)
                .onTapGesture {
                    model.clearSelection()
                }

            Spacer(minLength: 0)

            if model.canUndoRemoval {
                ShelfTextButton(title: model.strings.undoTitle, systemImage: "arrow.uturn.backward") {
                    model.undoLastRemoval()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.8)))
            }

            viewOptionsMenu
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(height: ShelfLayout.footerHeight)
    }

    private var viewOptionsMenu: some View {
        ZStack {
            Image(systemName: "line.3.horizontal.decrease")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(RafColor.secondaryLabel)
                .frame(width: 26, height: 26)

            Menu {
                Picker(model.strings.sortTitle, selection: Binding(
                    get: { model.shelfSortMode }, set: { model.setShelfSortMode($0) })
                ) {
                    ForEach(ShelfSortMode.allCases, id: \.self) { mode in
                        Text(mode.title(strings: model.strings)).tag(mode)
                    }
                }
                Picker(model.strings.groupTitle, selection: Binding(
                    get: { model.shelfGroupMode }, set: { model.setShelfGroupMode($0) })
                ) {
                    ForEach(ShelfGroupMode.allCases, id: \.self) { mode in
                        Text(mode.title(strings: model.strings)).tag(mode)
                    }
                }
                Picker(model.language == .turkish ? "Görünüm" : "View", selection: Binding(
                    get: { model.shelfViewMode }, set: { model.setShelfViewMode($0) })
                ) {
                    ForEach(ShelfViewMode.allCases, id: \.self) { mode in
                        Text(mode.title(strings: model.strings)).tag(mode)
                    }
                }
                Divider()
                Button(model.strings.orChooseFiles, systemImage: "plus") {
                    onAddFiles()
                }
                if !model.items.isEmpty {
                    Button(model.strings.copyAll, systemImage: "doc.on.doc") {
                        model.copy(model.items)
                    }
                    Button(model.strings.clear, systemImage: "trash", role: .destructive) {
                        model.clear()
                    }
                }
            } label: {
                Color.clear
                    .frame(width: 26, height: 26)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 26, height: 26)
        }
    }

    // MARK: - Chrome

    /// Sections are separated by their grouped surfaces, not by lines. The
    /// 1pt stays because `ShelfLayout.panelHeight` counts it.
    private var hairline: some View {
        Color.clear.frame(height: 1)
    }

    @ViewBuilder
    private var bubbleBackground: some View {
        if !model.isExpanded {
            PureBlackBackground()
        } else {
            switch model.appearance {
            case .pureBlack:
                // Keep this branch an unmodified, opaque #000000 surface.
                PureBlackBackground()
            case .frostedGlass:
                VisualEffectBackground()
            case .liquidGlass:
                LiquidGlassBackground()
            }
        }
    }

    private var bottomRadius: CGFloat {
        model.isExpanded ? ShelfLayout.expandedBottomCornerRadius : ShelfLayout.bottomCornerRadius
    }

    private var border: some View {
        IslandBorderShape(bottomRadius: bottomRadius)
            .stroke(Color.white.opacity(model.isExpanded ? 0.12 : 0.06), lineWidth: 1)
            .allowsHitTesting(false)
    }

    private var dropHighlight: some View {
        IslandBorderShape(bottomRadius: bottomRadius)
            .stroke(Color.accentColor, lineWidth: 2)
            .opacity(model.isDropTargeted ? 1 : 0)
            .allowsHitTesting(false)
    }

    /// Toast pill, positioned from the top of the outer (always tall)
    /// frame: immediately below the island in both modes. See
    /// `ShelfLayout.toastTopPadding`.
    @ViewBuilder
    private func toast(bubbleHeight: CGFloat, collapsedHeight: CGFloat) -> some View {
        if let toast = model.toast {
            HStack(spacing: 7) {
                Image(systemName: toast.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text(toast.text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(RafColor.label)
            }
            .padding(.horizontal, 14)
            .frame(height: ShelfLayout.toastHeight)
            .background {
                Capsule()
                    .fill(Color(white: 0.13))
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
            }
            .padding(
                .top,
                ShelfLayout.toastTopPadding(
                    isExpanded: model.isExpanded,
                    bubbleHeight: bubbleHeight,
                    collapsedHeight: collapsedHeight
                )
            )
            .transition(
                .move(edge: .bottom)
                    .combined(with: .opacity)
                    .combined(with: .scale(scale: 0.9))
            )
            .allowsHitTesting(false)
        }
    }
}
