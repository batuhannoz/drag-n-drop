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

    func title(strings: AppStrings) -> String {
        switch self {
        case .screenshot: return strings.screenshotHelp
        case .eyedropper: return strings.pickColorHelp
        case .timer: return strings.timerTitle
        case .intelligenceChat: return strings.intelligenceChatTitle
        case .clipboard: return strings.clipboardHistoryTitle
        case .paste: return strings.pasteShelfItems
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
    case calendar
    case battery

    /// Default wing when the user has not customized placement.
    var defaultWing: ClosedIslandWing {
        switch self {
        case .items: return .left
        case .timer, .music, .calendar, .battery: return .right
        }
    }

    /// Default priority before any saved customization.
    static var defaultOrder: [ClosedIslandWidget] {
        [.timer, .music, .calendar, .battery, .items]
    }

    /// Approximate rendered width of this widget's content inside a wing.
    /// Kept close to the actual glyph widths (plus a small safety margin)
    /// so the closed island extends only as far beyond the notch as the
    /// content really needs; the wing adds its 16pt-per-side padding and
    /// the user's minimum wing width on top of this.
    var contentWidth: CGFloat {
        switch self {
        case .items: return 27
        case .timer: return 31
        case .music: return 20
        case .calendar: return 46
        case .battery: return 44
        }
    }

    /// Content width taking the shelf item count into account: the count
    /// label grows by one digit at a time, so a one-item shelf needs a
    /// much narrower wing than a 100-item one.
    func contentWidth(itemCount: Int) -> CGFloat {
        guard self == .items else { return contentWidth }
        // Measured: tray icon 16pt + 4pt spacing + ~7pt per digit.
        // Widget content uses fixedSize, so a small underestimate cannot
        // truncate the count — it only eats into the wing padding.
        let digits = max(1, String(max(0, itemCount)).count)
        return 20 + CGFloat(digits) * 7
    }

    func title(strings: AppStrings) -> String {
        switch self {
        case .items: return strings.showClosedShelfCount
        case .timer: return strings.showClosedTimer
        case .music: return strings.showClosedMusic
        case .calendar: return strings.showClosedCalendar
        case .battery: return strings.showClosedBattery
        }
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
