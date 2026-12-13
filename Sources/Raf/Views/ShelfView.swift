import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Reveals the 12×1.6pt pixel-art body from one side of its 44pt ambient
/// slot, while keeping every mask confined to the visible wing.
private struct CatPortalPixelRevealMask: Shape {
    var reveal: CGFloat
    var fromLeading: Bool

    func path(in rect: CGRect) -> Path {
        let artWidth = min(19.2, rect.width)
        let artStart = (rect.width - artWidth) / 2
        let visibleWidth = artWidth * min(1, max(0, reveal))
        let x = fromLeading ? artStart : artStart + artWidth - visibleWidth
        return Path(CGRect(x: x, y: rect.minY, width: visibleWidth, height: rect.height))
    }
}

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
    let onToggleClipboardHistory: () -> Void
    let onToggleIntelligenceChat: () -> Void
    let onToggleNotepad: () -> Void
    let onToggleDropArea: () -> Void
    let onToggleMediaBar: () -> Void
    let onResetTimer: () -> Void

    var body: some View {
        let listHeight = ShelfLayout.listHeight(
            forItemCount: model.items.count,
            viewMode: model.shelfViewMode,
            groupCount: model.displayGroupHeaderCount
        )
        let mediaCount = model.isMediaBarVisible ? nowPlaying.items.count : 0
        let hasMedia = mediaCount > 0
        let hasTimer = timer.isActive
        let hasDropArea = model.isDropAreaVisible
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
            groupCount: model.displayGroupHeaderCount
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
        let mirrorExtras = ShelfLayout.closedWingMirrorExtras(
            leftWidgets: leftWidgets,
            rightWidgets: rightWidgets,
            itemCount: model.items.count,
            widgetSpacing: geometry.widgetSpacing,
            intelligenceActivity: model.intelligenceWingActivity,
            batteryShowsPercent: model.batteryShowPercentText
        )
        let leftWingWidth = ShelfLayout.closedWingWidth(
            widgets: leftWidgets,
            minimumWidth: geometry.wingWidth,
            itemCount: model.items.count,
            padding: geometry.outerInset,
            widgetSpacing: geometry.widgetSpacing,
            mirrorExtra: mirrorExtras.left,
            intelligenceActivity: model.intelligenceWingActivity,
            batteryShowsPercent: model.batteryShowPercentText
        )
        let rightWingWidth = ShelfLayout.closedWingWidth(
            widgets: rightWidgets,
            minimumWidth: geometry.wingWidth,
            itemCount: model.items.count,
            padding: geometry.outerInset,
            widgetSpacing: geometry.widgetSpacing,
            mirrorExtra: mirrorExtras.right,
            intelligenceActivity: model.intelligenceWingActivity,
            batteryShowsPercent: model.batteryShowPercentText
        )
        let peekActive = !leftWidgets.isEmpty || !rightWidgets.isEmpty || roamingCatVisible
        // Identity of the wing icons; a change means a new icon appeared,
        // which wakes a sleeping cat.
        let wingSignature = "\(leftWidgets)|\(rightWidgets)"
        let musicWidgetPresent =
            leftWidgets.contains(.music) || rightWidgets.contains(.music)
        let effectiveLeftWingWidth =
            leftWingWidth > 0 ? leftWingWidth : (roamingCatVisible ? max(22, geometry.wingWidth) : 0)
        let effectiveRightWingWidth =
            rightWingWidth > 0 ? rightWingWidth : (roamingCatVisible ? max(22, geometry.wingWidth) : 0)
        let collapsedHeight = model.closedDisplayHeight(compactHeight: model.compactSize.height)
        // Single island container hugging the actual wings. Its width and
        // offset are both derived from the same effective wing widths in
        // this one pass, so when the cat opens an empty wing the container
        // morphs around the notch and existing icons stay anchored to the
        // notch edge at every animation frame.
        let islandWidth =
            effectiveLeftWingWidth + model.compactSize.width + effectiveRightWingWidth
        let containerOffsetX = ShelfLayout.closedIslandCenterOffset(
            leftWingWidth: effectiveLeftWingWidth,
            rightWingWidth: effectiveRightWingWidth
        )
        // The window (ShelfController) is as wide as the symmetric
        // closed canvas when crowded wings outgrow the shelf. The
        // expanded island must take that same width — opening at the
        // fixed shelf width instead narrowed the island around the
        // wing icons and clipped them at the shape's edges.
        let closedCanvasWidth = ShelfLayout.closedCanvasWidth(
            compactWidth: model.compactSize.width,
            leftWingWidth: effectiveLeftWingWidth,
            rightWingWidth: effectiveRightWingWidth
        )
        let expandedWindowWidth = ShelfLayout.expandedWindowWidth(closedWidth: closedCanvasWidth)
        let expandedContentWidth = ShelfLayout.expandedContentWidth(closedWidth: closedCanvasWidth)
        let innerWidth = model.isExpanded ? expandedWindowWidth : islandWidth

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
            .frame(width: expandedContentWidth, height: bubbleHeight)
            .opacity(model.isExpanded ? 1 : 0)

            if peekActive {
                collapsedPeekView(
                    leftWidgets: leftWidgets,
                    rightWidgets: rightWidgets,
                    leftWingWidth: effectiveLeftWingWidth,
                    rightWingWidth: effectiveRightWingWidth,
                    leftNotchInset: ShelfLayout.closedWingNotchInset + mirrorExtras.left,
                    rightNotchInset: ShelfLayout.closedWingNotchInset + mirrorExtras.right,
                    geometry: geometry
                )
                .frame(width: islandWidth, height: collapsedHeight)
                // When expanded the container offset is 0, so the peek layer
                // carries the offset itself; the sum stays constant and the
                // icons never move while the island morphs open or closed.
                .offset(x: model.isExpanded ? containerOffsetX : 0)
                .allowsHitTesting(false)
            }

            // The cat walks in front of the wing icons so it stays fully
            // visible crossing a wing that holds the battery/music icon.
            // Never rendered together with the intelligence indicator
            // cat — see `roamingCatVisible`.
            if roamingCatVisible {
                islandCatOverlay(
                    width: islandWidth,
                    height: collapsedHeight,
                    leftWingWidth: effectiveLeftWingWidth,
                    rightWingWidth: effectiveRightWingWidth,
                    notchWidth: model.compactSize.width
                )
                .offset(x: model.isExpanded ? containerOffsetX : 0)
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
        .clipShape(IslandShape())
        .offset(x: model.isExpanded ? 0 : containerOffsetX)
        .animation(RafAnimation.morphWidth, value: "\(islandWidth)|\(expandedWindowWidth)")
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
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.toast)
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
                leftHasWidgets: !leftWidgets.isEmpty,
                rightHasWidgets: !rightWidgets.isEmpty,
                animationIntensity: model.catAnimationIntensity
            )
        }
        .onChange(of: catEnabled) { _, enabled in
            islandCat.configure(
                enabled: enabled,
                leftHasWidgets: !leftWidgets.isEmpty,
                rightHasWidgets: !rightWidgets.isEmpty,
                animationIntensity: model.catAnimationIntensity
            )
        }
        .onChange(of: peekActive) { _, _ in
            islandCat.configure(
                enabled: catEnabled,
                leftHasWidgets: !leftWidgets.isEmpty,
                rightHasWidgets: !rightWidgets.isEmpty,
                animationIntensity: model.catAnimationIntensity
            )
        }
        .onChange(of: model.catAnimationIntensity) { _, intensity in
            islandCat.configure(
                enabled: catEnabled,
                leftHasWidgets: !leftWidgets.isEmpty,
                rightHasWidgets: !rightWidgets.isEmpty,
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
                    onSelectModel: { model.setLLMModelName($0) }
                )
                hairline
            }

            if hasNotepad {
                NotepadView(store: notepad, strings: model.strings)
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

            hairline
            footer
        }
    }

    // MARK: - Collapsed peek

    @ViewBuilder
    private func islandCatOverlay(
        width: CGFloat,
        height: CGFloat,
        leftWingWidth: CGFloat,
        rightWingWidth: CGFloat,
        notchWidth: CGFloat
    ) -> some View {
        let catWidth = ShelfLayout.islandCatPixelWidth
        let catSlotWidth = ShelfLayout.islandCatSlotWidth
        let isMovingRight = islandCat.facingRight
        let travelProgress = isMovingRight ? islandCat.progress : 1 - islandCat.progress
        let sleepingInLeftWing = islandCat.progress < 0.5
        let pose = ShelfLayout.catPortalPose(
            progress: travelProgress,
            movingRight: isMovingRight,
            leftWingWidth: leftWingWidth,
            rightWingWidth: rightWingWidth,
            notchWidth: notchWidth,
            catWidth: catWidth
        )

        ZStack {
            if islandCat.action == .sleeping {
                islandCatSprite(facingRight: isMovingRight)
                    .frame(width: catSlotWidth, height: height)
                    .frame(width: width, height: height)
                    .offset(
                        x: ShelfLayout.sleepingCatCenter(
                            progress: islandCat.progress,
                            leftWingWidth: leftWingWidth,
                            rightWingWidth: rightWingWidth,
                            notchWidth: notchWidth
                        )
                    )
                    .mask {
                        catWingMask(
                            width: width,
                            height: height,
                            leftWingWidth: leftWingWidth,
                            rightWingWidth: rightWingWidth,
                            notchWidth: notchWidth,
                            showLeft: sleepingInLeftWing,
                            showRight: !sleepingInLeftWing
                        )
                    }
            } else {
                islandCatSprite(facingRight: isMovingRight)
                    .frame(width: catSlotWidth, height: height)
                    .mask {
                        CatPortalPixelRevealMask(
                            reveal: 1 - pose.reveal,
                            fromLeading: isMovingRight
                        )
                    }
                    .frame(width: width, height: height)
                    .offset(x: pose.outgoingCenter)
                    .mask {
                        catWingMask(
                            width: width,
                            height: height,
                            leftWingWidth: leftWingWidth,
                            rightWingWidth: rightWingWidth,
                            notchWidth: notchWidth,
                            showLeft: isMovingRight,
                            showRight: !isMovingRight
                        )
                    }

                if travelProgress >= ShelfLayout.catPortalHandoffStart {
                    islandCatSprite(facingRight: isMovingRight)
                        .frame(width: catSlotWidth, height: height)
                        .mask {
                            CatPortalPixelRevealMask(
                                reveal: pose.reveal,
                                fromLeading: !isMovingRight
                            )
                        }
                        .frame(width: width, height: height)
                        .offset(x: pose.incomingCenter)
                        .mask {
                            catWingMask(
                                width: width,
                                height: height,
                                leftWingWidth: leftWingWidth,
                                rightWingWidth: rightWingWidth,
                                notchWidth: notchWidth,
                                showLeft: !isMovingRight,
                                showRight: isMovingRight
                            )
                        }
                }
            }
        }
        .frame(width: width, height: height, alignment: .center)
        .animation(.linear(duration: 0.16), value: islandCat.progress)
        .animation(.linear(duration: 0.16), value: pose.reveal)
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
            ambientEnabled: model.catAmbientEnabled,
            animationIntensity: model.catAnimationIntensity
        )
        .onTapGesture {
            islandCat.pet()
        }
    }

    private func catWingMask(
        width: CGFloat,
        height: CGFloat,
        leftWingWidth: CGFloat,
        rightWingWidth: CGFloat,
        notchWidth: CGFloat,
        showLeft: Bool,
        showRight: Bool
    ) -> some View {
        HStack(spacing: 0) {
            (showLeft ? Color.white : Color.clear)
                .frame(width: max(0, leftWingWidth), height: height)
            Color.clear.frame(width: notchWidth, height: height)
            (showRight ? Color.white : Color.clear)
                .frame(width: max(0, rightWingWidth), height: height)
        }
        .frame(width: width, height: height)
    }

    private func collapsedPeekView(
        leftWidgets: [ClosedIslandWidget],
        rightWidgets: [ClosedIslandWidget],
        leftWingWidth: CGFloat,
        rightWingWidth: CGFloat,
        leftNotchInset: CGFloat,
        rightNotchInset: CGFloat,
        geometry: ClosedIslandGeometry
    ) -> some View {
        HStack(spacing: 0) {
            closedWing(
                widgets: leftWidgets,
                width: leftWingWidth,
                notchInset: leftNotchInset,
                geometry: geometry,
                alignment: .leading
            )

            Color.clear
                .frame(
                    width: model.compactSize.width,
                    height: model.closedDisplayHeight(compactHeight: model.compactSize.height)
                )

            closedWing(
                widgets: rightWidgets,
                width: rightWingWidth,
                notchInset: rightNotchInset,
                geometry: geometry,
                alignment: .trailing
            )
        }
    }

    @ViewBuilder
    private func closedWing(
        widgets: [ClosedIslandWidget],
        width: CGFloat,
        notchInset: CGFloat,
        geometry: ClosedIslandGeometry,
        alignment: HorizontalAlignment
    ) -> some View {
        let wingHeight = model.closedDisplayHeight(compactHeight: model.compactSize.height)
        if widgets.isEmpty {
            // Always occupy the wing slot (e.g. when only the cat uses this
            // wing) so the island layout is exact at every frame.
            Color.clear.frame(width: width, height: wingHeight)
        } else {
            // Content is anchored to the notch edge: the gap next to the
            // notch is always `notchInset`, and any extra wing width is
            // absorbed by the spacer on the outer side. Existing icons
            // therefore never move when the other wing changes.
            HStack(spacing: geometry.widgetSpacing) {
                if alignment == .leading { Spacer(minLength: 0) }

                ForEach(widgets, id: \.self) { widget in
                    closedWidgetView(widget, facingRight: alignment == .leading)
                }

                if alignment == .trailing { Spacer(minLength: 0) }
            }
            .padding(.leading, alignment == .leading ? 0 : notchInset)
            .padding(.trailing, alignment == .leading ? notchInset : 0)
            .frame(width: width, height: wingHeight)
        }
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
        HStack(spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: "tray.full.fill")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 27, height: 27)
                    .background {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(LinearGradient.rafAccent)
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    }
                    .shadow(color: Color.accentColor.opacity(0.35), radius: 6, y: 2)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Raf")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(model.countText)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.5))
                        .lineLimit(1)
                        .contentTransition(.numericText())
                        .animation(RafAnimation.snappy, value: model.items.count)
                }
            }

            Spacer(minLength: 8)

            // One uniform control cluster: every control occupies the same
            // 28pt slot with the same 4pt gaps, so the spacing stays even
            // whether or not the music button is present.
            HStack(spacing: 4) {
                if model.isHeaderToolEnabled(.screenshot) {
                    screenshotButton
                }
                if model.isHeaderToolEnabled(.eyedropper) {
                    eyedropperButton
                }
                if model.isHeaderToolEnabled(.timer) {
                    timerMenu
                }
                if model.isHeaderToolEnabled(.intelligenceChat) {
                    intelligenceChatButton
                }
                if model.isHeaderToolEnabled(.clipboard) {
                    clipboardButton
                }
                if model.isHeaderToolEnabled(.notepad) {
                    notepadButton
                }
                if model.isHeaderToolEnabled(.dropArea) {
                    dropAreaButton
                }

                if !nowPlaying.items.isEmpty {
                    mediaToggleButton
                }

                if model.isHeaderToolEnabled(.paste) {
                    pasteButton
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.headerHeight)
    }

    private var intelligenceChatButton: some View {
        RafIconButton(
            systemImage: "sparkles",
            isActive: model.isIntelligenceChatVisible,
            activeGradientColors: [
                Color(red: 0.62, green: 0.35, blue: 0.98),
                Color(red: 0.20, green: 0.55, blue: 1.0),
            ],
            help: model.strings.intelligenceChatHelp
        ) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onToggleIntelligenceChat()
            }
        }
    }

    private var clipboardButton: some View {
        RafIconButton(
            systemImage: "list.clipboard",
            isActive: model.isClipboardHistoryVisible,
            help: model.strings.clipboardHistoryHelp
        ) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onToggleClipboardHistory()
            }
        }
    }

    private var notepadButton: some View {
        RafIconButton(
            systemImage: "note.text",
            isActive: model.isNotepadVisible,
            help: model.strings.notepadHelp
        ) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onToggleNotepad()
            }
        }
    }

    private var dropAreaButton: some View {
        RafIconButton(
            systemImage: "tray.and.arrow.down",
            isActive: model.isDropAreaVisible,
            help: model.strings.dropAreaHelp
        ) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onToggleDropArea()
            }
        }
    }

    private var pasteButton: some View {
        RafIconButton(systemImage: "doc.on.clipboard", help: model.strings.pasteHelp) {
            model.pasteFromPasteboard()
        }
    }

    private var screenshotButton: some View {
        RafIconButton(
            systemImage: "camera.viewfinder",
            iconSize: 11,
            help: model.strings.screenshotHelp
        ) {
            captureScreenshotToShelf()
        }
    }

    private var eyedropperButton: some View {
        RafIconButton(
            systemImage: "eyedropper",
            iconSize: 11,
            help: model.strings.pickColorHelp
        ) {
            pickColorFromScreen()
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

    private var timerFill: LinearGradient {
        timer.isActive
            ? LinearGradient(
                colors: [Color.orange, Color.orange.opacity(0.6)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            : LinearGradient(
                colors: [Color.white.opacity(0.09), Color.white.opacity(0.05)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
    }

    private var timerMenu: some View {
        ZStack {
            Circle()
                .fill(timerFill)
                .frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(Color.white.opacity(timer.isActive ? 0.22 : 0.07), lineWidth: 1))
                .animation(RafAnimation.snappy, value: timer.isActive)

            Image(systemName: "timer")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(timer.isActive ? Color.white : Color.white.opacity(0.72))

            Menu {
                if timer.isActive {
                    Button(timer.isRunning ? model.strings.pauseTimer : model.strings.resumeTimer) {
                        timer.togglePause()
                    }
                    Button(model.strings.resetTimer, role: .destructive) {
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            onResetTimer()
                        }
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
            } label: {
                Color.clear
                    .frame(width: 28, height: 28)
                    .contentShape(Circle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 28, height: 28)
        }
        .help(model.strings.timerTitle)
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

    private var mediaToggleButton: some View {
        RafIconButton(
            systemImage: "play.circle",
            isActive: model.isMediaBarVisible,
            help: model.language == .turkish ? "Şimdi Çalıyor" : "Now Playing"
        ) {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                onToggleMediaBar()
            }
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
                        HStack(spacing: 8) {
                            Text(section.title.uppercased())
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.5))
                                .tracking(0.6)

                            Text("\(section.items.count)")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.55))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                                .overlay {
                                    Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                                }

                            Rectangle()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(0.10),
                                            Color.white.opacity(0.01),
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(height: 1)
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
        VStack(spacing: 6) {
            Image(
                systemName: model.isDropTargeted
                    ? "arrow.down.circle.fill" : "tray.and.arrow.down"
            )
            .font(.system(size: 21, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 48, height: 48)
            .background {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(
                        model.isDropTargeted
                            ? AnyShapeStyle(LinearGradient.rafAccent)
                            : AnyShapeStyle(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(0.10),
                                        Color.white.opacity(0.04),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(
                        model.isDropTargeted
                            ? Color.white.opacity(0.35)
                            : Color.white.opacity(0.12),
                        lineWidth: 1
                    )
            }
            .shadow(
                color: model.isDropTargeted
                    ? Color.accentColor.opacity(0.45) : .clear,
                radius: 12,
                y: 4
            )
            .scaleEffect(model.isDropTargeted ? 1.07 : 1)
            .contentTransition(.symbolEffect(.replace))
            .animation(RafAnimation.pop, value: model.isDropTargeted)

            Text(model.strings.dropFilesHere)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)

            Text(model.strings.emptyStateSubtitle)
                .font(.system(size: 10.5))
                .foregroundStyle(Color.white.opacity(0.55))

            ShelfTextButton(
                title: model.strings.orChooseFiles,
                systemImage: "plus"
            ) {
                onAddFiles()
            }
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .fill(Color.white.opacity(model.isDropTargeted ? 0.035 : 0.012))
                .padding(10)
        }
        .overlay {
            RoundedRectangle(cornerRadius: RafRadius.card, style: .continuous)
                .strokeBorder(
                    model.isDropTargeted
                        ? AnyShapeStyle(Color.accentColor)
                        : AnyShapeStyle(Color.white.opacity(0.16)),
                    style: StrokeStyle(
                        lineWidth: model.isDropTargeted ? 2 : 1.5,
                        dash: model.isDropTargeted ? [] : [5, 4]
                    )
                )
                .padding(10)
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
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.selectionBarHeight)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Text(model.countText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.5))
                .contentTransition(.numericText())
                .animation(RafAnimation.snappy, value: model.items.count)
                .onTapGesture {
                    model.clearSelection()
                }

            Spacer(minLength: 0)

            // View/sort/group controls live with the right-side actions as
            // one uniform icon cluster — stranded mid-bar (after the count
            // label) they read as floating in the middle of the footer.
            if model.canUndoRemoval {
                footerIconButton(
                    systemImage: "arrow.uturn.backward",
                    tint: Color.accentColor,
                    title: model.strings.undoTitle,
                    isHighlighted: true
                ) {
                    model.undoLastRemoval()
                }
                .transition(.opacity.combined(with: .scale(scale: 0.7)))
            }

            footerIconButton(
                systemImage: model.shelfViewMode == .list ? "square.grid.2x2" : "list.bullet",
                tint: Color.white.opacity(0.65),
                title: model.shelfViewMode == .list ? model.strings.viewGrid : model.strings.viewList
            ) {
                model.setShelfViewMode(model.shelfViewMode == .list ? .grid : .list)
            }

            footerModeMenu(
                title: model.strings.sortTitle,
                systemImage: "arrow.up.arrow.down"
            ) {
                ForEach(ShelfSortMode.allCases, id: \.self) { mode in
                    Button {
                        model.setShelfSortMode(mode)
                    } label: {
                        if mode == model.shelfSortMode {
                            Label(mode.title(strings: model.strings), systemImage: "checkmark")
                        } else {
                            Text(mode.title(strings: model.strings))
                        }
                    }
                }
            }

            footerModeMenu(
                title: model.strings.groupTitle,
                systemImage: "rectangle.stack"
            ) {
                ForEach(ShelfGroupMode.allCases, id: \.self) { mode in
                    Button {
                        model.setShelfGroupMode(mode)
                    } label: {
                        if mode == model.shelfGroupMode {
                            Label(mode.title(strings: model.strings), systemImage: "checkmark")
                        } else {
                            Text(mode.title(strings: model.strings))
                        }
                    }
                }
            }

            if !model.items.isEmpty {
                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 1, height: 16)
                    .padding(.horizontal, 2)
                ShelfTextButton(
                    title: model.strings.copyAll,
                    systemImage: "doc.on.doc"
                ) {
                    model.copy(model.items)
                }

                ShelfTextButton(
                    title: model.strings.clear,
                    systemImage: "trash",
                    tint: Color(nsColor: .systemRed)
                ) {
                    model.clear()
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.footerHeight)
    }

    /// Uniform 24×24 glass icon button for the footer's right-side cluster.
    /// `tint` is the idle glyph color; the accent-tinted undo button reads
    /// as active so it draws the eye while a removal can be undone.
    private func footerIconButton(
        systemImage: String,
        tint: Color,
        title: String,
        isHighlighted: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        RafIconButton(
            systemImage: systemImage,
            size: 24,
            iconSize: 10.5,
            isActive: isHighlighted,
            tint: tint,
            help: title
        ) {
            action()
        }
    }

    /// Icon-only dropdown for the footer's sort/group controls. Uses the
    /// header timer-menu pattern (visible icon + transparent menu overlay
    /// in an exact 24×24 frame) so it aligns pixel-for-pixel with the
    /// neighbouring plain icon buttons — a borderless-button menu left
    /// its own padding and sat visibly off-center.
    @ViewBuilder
    private func footerModeMenu<Content: View>(
        title: String,
        systemImage: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ZStack {
            Image(systemName: systemImage)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.72))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.07)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.07), lineWidth: 1))

            Menu(content: content) {
                Color.clear
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 24, height: 24)
        }
        .frame(width: 24, height: 24)
        .help(title)
    }

    // MARK: - Chrome

    private var hairline: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.02), Color.white.opacity(0.12), Color.white.opacity(0.02)],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(height: 1)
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
                ZStack {
                    VisualEffectBackground()
                    RadialGradient(
                        colors: [Color.accentColor.opacity(0.10), .clear],
                        center: .bottomTrailing,
                        startRadius: 0,
                        endRadius: 260
                    )
                    // Specular sheen along the top edge, matching the
                    // Liquid Glass surface so both glass modes read alike.
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(0.12), location: 0.0),
                            .init(color: Color.white.opacity(0.03), location: 0.14),
                            .init(color: Color.clear, location: 0.3),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .allowsHitTesting(false)
                }
            case .liquidGlass:
                LiquidGlassBackground()
            }
        }
    }

    private var border: some View {
        IslandBorderShape()
            // Keep the outline uniform on both wings; a diagonal highlight
            // made the leading edge visibly brighter on asymmetric layouts.
            .stroke(Color.white.opacity(0.09), lineWidth: 1)
            .allowsHitTesting(false)
    }

    private var dropHighlight: some View {
        ZStack {
            IslandShape()
                .fill(Color.accentColor.opacity(0.08))

            IslandBorderShape()
                .stroke(
                    LinearGradient(
                        colors: [Color.accentColor, Color.accentColor.opacity(0.45)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
                .shadow(color: Color.accentColor.opacity(0.45), radius: 10)
        }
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
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 19, height: 19)
                    .background(Circle().fill(LinearGradient.rafAccent))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1))

                Text(toast.text)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 8)
            .padding(.trailing, 12)
            .frame(height: ShelfLayout.toastHeight)
            .background {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.16),
                                Color.white.opacity(0.08),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
            }
            .overlay {
                Capsule()
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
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

private struct MiniEqualizerView: View {
    let animate: Bool
    @State private var phase = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            bar(height: animate && phase ? 9 : 4)
            bar(height: animate && phase ? 5 : 10)
            bar(height: animate && phase ? 10 : 6)
        }
        .frame(height: 11)
        .onAppear {
            guard animate else { return }
            withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
        .onChange(of: animate) { _, isAnimating in
            if isAnimating {
                withAnimation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true)) {
                    phase = true
                }
            } else {
                phase = false
            }
        }
    }

    private func bar(height: CGFloat) -> some View {
        Capsule()
            .fill(Color.accentColor)
            .frame(width: 2, height: height)
    }
}
