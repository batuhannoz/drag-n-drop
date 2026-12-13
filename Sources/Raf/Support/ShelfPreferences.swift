import Foundation

/// Tools shown in the expanded shelf's header bar. Users can toggle each
/// tool from Settings to keep the header minimal or full-featured.
enum HeaderTool: String, CaseIterable, Sendable {
    case screenshot
    case eyedropper
    case timer
    case intelligenceChat
    case clipboard
    case paste
    case dropArea
    case notepad

    func title(strings: AppStrings) -> String {
        switch self {
        case .screenshot: return strings.screenshotHelp
        case .eyedropper: return strings.pickColorHelp
        case .timer: return strings.timerTitle
        case .intelligenceChat: return strings.intelligenceChatTitle
        case .clipboard: return strings.clipboardHistoryTitle
        case .paste: return strings.pasteShelfItems
        case .dropArea: return strings.dropAreaTitle
        case .notepad: return strings.notepadTitle
        }
    }
}

/// Visual style of the floating island background.
enum IslandAppearance: String, CaseIterable, Sendable {
    case pureBlack
    case frostedGlass
    case liquidGlass
}

/// Which display can present the floating island.
enum MultiMonitorBehavior: String, CaseIterable, Sendable {
    case followCursor
    case primaryOnly
}

/// How the closed island's geometry (wing width/inset/spacing/height) is
/// determined. In `.auto` the values derive from the physical notch size
/// and the manual fields are locked; `.custom` uses the stored values.
enum ClosedIslandLayoutMode: String, CaseIterable, Sendable {
    case auto
    case custom
}

/// A concrete accessory the island cat can wear.
enum CatOutfit: String, CaseIterable, Sendable {
    case none
    case christmas
    case halloween
    case party
    case spring
    case autumn
    case winter
    case summer
    case glasses

    /// The outfit for a date: holiday events override the season —
    /// Halloween (late Oct) and Christmas/New Year (late Dec–early Jan)
    /// win over the autumn/winter defaults.
    static func seasonalOutfit(
        on date: Date = Date(),
        calendar: Calendar = .current
    ) -> CatOutfit {
        let components = calendar.dateComponents([.month, .day], from: date)
        let key = (components.month ?? 0) * 100 + (components.day ?? 0)

        if (1024...1031).contains(key) { return .halloween }
        if key >= 1220 || key <= 102 { return .christmas }

        switch components.month {
        case 3, 4, 5: return .spring
        case 6, 7, 8: return .summer
        case 9, 10, 11: return .autumn
        default: return .winter
        }
    }
}

/// Ambient particles drifting around the walking cat, tied to the season.
enum CatAmbientEffect: Sendable {
    case none
    case snow
    case fallingLeaves
    case spookyLeaves
    case petals
    case sparkles
}

extension CatOutfit {
    /// The ambient effect that belongs with this outfit/season.
    var ambientEffect: CatAmbientEffect {
        switch self {
        case .winter, .christmas: return .snow
        case .autumn: return .fallingLeaves
        case .halloween: return .spookyLeaves
        case .spring: return .petals
        case .summer: return .sparkles
        case .none, .party, .glasses: return .none
        }
    }
}

/// The user's outfit choice: `.auto` follows the seasonal/event outfit,
/// `.none` bare, everything else forces that outfit year-round.
enum CatOutfitPreference: String, CaseIterable, Sendable {
    case auto
    case none
    case christmas
    case halloween
    case party
    case spring
    case autumn
    case winter
    case summer
    case glasses

    func resolvedOutfit(on date: Date = Date(), calendar: Calendar = .current) -> CatOutfit {
        switch self {
        case .auto: return CatOutfit.seasonalOutfit(on: date, calendar: calendar)
        case .none: return .none
        case .christmas: return .christmas
        case .halloween: return .halloween
        case .party: return .party
        case .spring: return .spring
        case .autumn: return .autumn
        case .winter: return .winter
        case .summer: return .summer
        case .glasses: return .glasses
        }
    }

    func title(strings: AppStrings) -> String {
        switch self {
        case .auto: return strings.catOutfitAuto
        case .none: return strings.catOutfitNone
        case .christmas: return strings.catOutfitChristmas
        case .halloween: return strings.catOutfitHalloween
        case .party: return strings.catOutfitParty
        case .spring: return strings.catOutfitSpring
        case .autumn: return strings.catOutfitAutumn
        case .winter: return strings.catOutfitWinter
        case .summer: return strings.catOutfitSummer
        case .glasses: return strings.catOutfitGlasses
        }
    }
}

/// Fur color of the island cat mascot.
enum CatFurColor: String, CaseIterable, Sendable {
    case white
    case orange
    case grey
    case black

    func title(strings: AppStrings) -> String {
        switch self {
        case .white: return strings.catFurWhite
        case .orange: return strings.catFurOrange
        case .grey: return strings.catFurGrey
        case .black: return strings.catFurBlack
        }
    }
}

/// Controls how strongly and how often the roaming cat animates.
enum CatAnimationIntensity: String, CaseIterable, Sendable {
    case gentle
    case normal
    case lively

    func title(strings: AppStrings) -> String {
        switch self {
        case .gentle: return strings.catAnimationGentle
        case .normal: return strings.catAnimationNormal
        case .lively: return strings.catAnimationLively
        }
    }

    var movementIntervalNanoseconds: UInt64 {
        switch self {
        case .gentle: 230_000_000
        case .normal: 160_000_000
        case .lively: 125_000_000
        }
    }

    /// Keep the mascot's motion readable while reducing frame work in Low Power Mode.
    var effectiveMovementIntervalNanoseconds: UInt64 {
        let multiplier = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.75 : 1
        return UInt64(Double(movementIntervalNanoseconds) * multiplier)
    }

    var ambientIntervalNanoseconds: UInt64 {
        switch self {
        case .gentle: 260_000_000
        case .normal: 160_000_000
        case .lively: 120_000_000
        }
    }

    var effectiveAmbientIntervalNanoseconds: UInt64 {
        let multiplier = ProcessInfo.processInfo.isLowPowerModeEnabled ? 1.75 : 1
        return UInt64(Double(ambientIntervalNanoseconds) * multiplier)
    }

    var ambientParticleCount: Int {
        switch self {
        case .gentle: 7
        case .normal: 11
        case .lively: 14
        }
    }

    var motionScale: CGFloat {
        switch self {
        case .gentle: 0.45
        case .normal: 1
        case .lively: 1.35
        }
    }

    var appearanceIntervalMultiplier: Double {
        switch self {
        case .gentle: 1.5
        case .normal: 1
        case .lively: 0.75
        }
    }
}

/// The concrete closed-island geometry in effect, whichever mode produced it.
struct ClosedIslandGeometry: Equatable, Sendable {
    var wingWidth: CGFloat
    var outerInset: CGFloat
    var widgetSpacing: CGFloat
    /// 0 = follow the compact (notch) height.
    var islandHeight: CGFloat
}

/// A piece of information that can appear in a closed-island wing.
enum ClosedIslandWidget: String, CaseIterable, Sendable {
    case items
    case timer
    case music
    case intelligence
    case calendar
    case battery
    case cpu
    case memory
    case network

    /// System-stat widgets (CPU/memory/network) are opt-in: they are
    /// off until the user turns them on, unlike the original set
    /// which starts enabled. Existing installs pick this up the same
    /// way — a saved enabled-set predates these cases, so they stay
    /// off until explicitly enabled.
    var isEnabledByDefault: Bool {
        switch self {
        case .cpu, .memory, .network: return false
        default: return true
        }
    }

    /// Default wing when the user has not customized placement.
    var defaultWing: ClosedIslandWing {
        switch self {
        case .items, .intelligence: return .left
        case .timer, .music, .calendar, .battery, .cpu, .memory, .network: return .right
        }
    }

    /// Default priority before any saved customization.
    static var defaultOrder: [ClosedIslandWidget] {
        [.timer, .music, .intelligence, .calendar, .battery, .cpu, .memory, .network, .items]
    }

    /// Approximate rendered width of this widget's content inside a wing.
    /// Kept close to the actual glyph widths (plus a small safety margin)
    /// so the closed island extends only as far beyond the notch as the
    /// content really needs; the wing adds the outer inset and the notch
    /// inset (and the user's minimum wing width) on top of this.
    var contentWidth: CGFloat {
        switch self {
        case .items: return 27
        case .timer: return 31
        case .music: return 20
        // The widest slot of the mini indicator cat: its floating
        // hearts while celebrating, plus the centering padding the
        // view keeps on both sides (see the per-activity widths).
        case .intelligence: return 60
        case .calendar: return 46
        case .battery: return 44
        // Icon + a three-digit percent ("100%") at 9.5pt monospaced.
        case .cpu: return 38
        case .memory: return 38
        // Icon + "↓999M ↑999M" at 9.5pt monospaced (sized for the
        // widest realistic reading so speeds never widen the wing).
        case .network: return 82
        }
    }

    /// Content width taking the shelf item count into account: the count
    /// label grows by one digit at a time, so a one-item shelf needs a
    /// much narrower wing than a 100-item one. The intelligence cat and
    /// the battery icon also size per their current form (yarn-only
    /// while working, hearts when celebrating, asleep when failed; the
    /// battery percent label only when the user shows it), so the wings
    /// never reserve space for content that is not being drawn — extra
    /// reserved width would shift the mirror centering of both wings.
    func contentWidth(
        itemCount: Int,
        intelligenceActivity: IntelligenceWingActivity = .none,
        batteryShowsPercent: Bool = true
    ) -> CGFloat {
        switch self {
        case .items:
            // Measured: tray icon 16pt + 4pt spacing + ~7pt per digit.
            // Widget content uses fixedSize, so a small underestimate cannot
            // truncate the count — it only eats into the wing padding.
            let digits = max(1, String(max(0, itemCount)).count)
            return 20 + CGFloat(digits) * 7
        case .intelligence:
            // The cat is centered in a slot with 8pt of padding on
            // each side, so it never hugs the notch or the wing's
            // outer corner; the slot (and thus the wing) is sized to
            // the form drawn plus that padding.
            switch intelligenceActivity {
            case .working:
                // Yarn (6) + spacing (3) + cat (20), padded.
                return 45
            case .finished(false):
                // Cat (20) + spacing (3) + Zzz (~7), padded.
                return 46
            case .finished(true), .none:
                return contentWidth
            }
        case .battery:
            // Icon + "100%" with the label; the icon alone without it.
            return batteryShowsPercent ? contentWidth : 22
        default:
            return contentWidth
        }
    }

    func title(strings: AppStrings) -> String {
        switch self {
        case .items: return strings.showClosedShelfCount
        case .timer: return strings.showClosedTimer
        case .music: return strings.showClosedMusic
        case .intelligence: return strings.showClosedIntelligence
        case .calendar: return strings.showClosedCalendar
        case .battery: return strings.showClosedBattery
        case .cpu: return strings.showClosedCPU
        case .memory: return strings.showClosedMemory
        case .network: return strings.showClosedNetwork
        }
    }
}

/// How often the opt-in system-stat widgets (CPU/memory/network)
/// resample. Two seconds is the default (and the longest the wing
/// readouts ever felt stale); longer intervals save the Mach calls.
enum SystemStatsRefreshInterval: Int, CaseIterable, Sendable {
    case oneSecond = 1
    case twoSeconds = 2
    case fiveSeconds = 5
    case tenSeconds = 10
    case thirtySeconds = 30
    case oneMinute = 60

    var seconds: TimeInterval {
        TimeInterval(rawValue)
    }

    func title(strings: AppStrings) -> String {
        strings.systemStatsIntervalText(seconds: rawValue)
    }
}

/// Which closed-island wing a widget lives in.
enum ClosedIslandWing: String, CaseIterable, Sendable {
    case left
    case right
}

/// How shelf items are rendered in the expanded island.
enum ShelfViewMode: String, CaseIterable, Sendable {
    case list
    case grid

    func title(strings: AppStrings) -> String {
        switch self {
        case .list: return strings.viewList
        case .grid: return strings.viewGrid
        }
    }
}

/// Order in which shelf items are displayed. `.manual` is the stored
/// insertion order (most recently added first).
enum ShelfSortMode: String, CaseIterable, Sendable {
    case manual
    case dateNewest
    case dateOldest
    case name
    case type
    case sizeLargest
    case sizeSmallest

    func title(strings: AppStrings) -> String {
        switch self {
        case .manual: return strings.sortManual
        case .dateNewest: return strings.sortDateNewest
        case .dateOldest: return strings.sortDateOldest
        case .name: return strings.sortName
        case .type: return strings.sortType
        case .sizeLargest: return strings.sortSizeLargest
        case .sizeSmallest: return strings.sortSizeSmallest
        }
    }
}

/// Optional sectioning of the displayed shelf items.
enum ShelfGroupMode: String, CaseIterable, Sendable {
    case none
    case type
    case date

    func title(strings: AppStrings) -> String {
        switch self {
        case .none: return strings.groupNone
        case .type: return strings.groupType
        case .date: return strings.groupDate
        }
    }
}

/// Coarse kind of a shelf item, used for type sorting and grouping.
/// Case order is the section order when grouping by type.
enum ShelfItemCategory: String, CaseIterable, Sendable {
    case folder
    case image
    case pdf
    case document
    case archive
    case video
    case audio
    case other

    /// Position in the type-group section order.
    var sortOrder: Int {
        Self.allCases.firstIndex(of: self) ?? Int.max
    }

    func title(strings: AppStrings) -> String {
        switch self {
        case .folder: return strings.categoryFolders
        case .image: return strings.categoryImages
        case .pdf: return strings.categoryPDFs
        case .document: return strings.categoryDocuments
        case .archive: return strings.categoryArchives
        case .video: return strings.categoryVideos
        case .audio: return strings.categoryAudio
        case .other: return strings.categoryOther
        }
    }
}
