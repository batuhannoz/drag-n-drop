import Foundation
import UniformTypeIdentifiers

/// Languages the shelf UI can be shown in. English is the default; the user
/// can switch from the status item menu.
enum AppLanguage: String, CaseIterable, Sendable {
    case english
    case turkish

    /// The language's own name, used in the language menu regardless of the
    /// currently active language.
    var displayName: String {
        switch self {
        case .english: return "English"
        case .turkish: return "Türkçe"
        }
    }
}

/// Every user-facing string, resolved for one language.
struct AppStrings: Sendable {
    let language: AppLanguage

    init(language: AppLanguage) {
        self.language = language
    }

    private var isTurkish: Bool { language == .turkish }

    // MARK: - Shelf header and footer

    var pasteShelfItems: String { isTurkish ? "Yapıştır" : "Paste" }

    var pasteHelp: String {
        isTurkish ? "Panodaki dosyaları rafa ekle" : "Add files from the clipboard to the shelf"
    }

    var dropAreaTitle: String { isTurkish ? "Dosya Alanı" : "Drop Files Area" }

    var dropAreaHelp: String {
        isTurkish ? "Dosya alanını aç/kapat" : "Show/hide the drop files area"
    }

    var notepadTitle: String { isTurkish ? "Not Defteri" : "Notepad" }

    var notepadHelp: String { isTurkish ? "Not defteri" : "Notepad" }

    var notepadNewNotebook: String { isTurkish ? "Yeni Defter" : "New Notebook" }

    var notepadDeleteNotebook: String { isTurkish ? "Defteri Sil" : "Delete Notebook" }

    var notepadRenameNotebook: String {
        isTurkish ? "Defteri Yeniden Adlandır" : "Rename Notebook"
    }

    var notepadPlaceholder: String {
        isTurkish ? "Yazmaya başla…" : "Start writing…"
    }

    var notepadEmpty: String {
        isTurkish
            ? "Henüz defter yok. Yazmaya başlamak için yeni defter oluştur."
            : "No notebooks yet. Create one to start writing."
    }

    var notepadDeleteConfirm: String {
        isTurkish
            ? "Bu defter ve içindeki metin silinecek. Emin misin?"
            : "This notebook and its text will be deleted. Are you sure?"
    }

    func notepadDefaultName(_ number: Int) -> String {
        isTurkish ? "Defter \(number)" : "Notebook \(number)"
    }

    var chatResizeHelp: String {
        isTurkish ? "Sürükleyerek boyutlandır" : "Drag to resize"
    }

    var clipboardHistoryTitle: String { isTurkish ? "Pano Geçmişi" : "Clipboard History" }

    var clipboardHistoryHelp: String {
        isTurkish ? "Son kopyalananları göster" : "Show recently copied items"
    }

    var clipboardHistoryEmpty: String {
        isTurkish ? "Henüz kopyalanan bir şey yok" : "Nothing copied yet"
    }

    var clipboardHistoryClear: String { isTurkish ? "Temizle" : "Clear" }

    var clipboardHistoryCopied: String {
        isTurkish ? "Panoya geri kopyalandı" : "Copied back to the clipboard"
    }

    var removeFromHistory: String {
        isTurkish ? "Geçmişten Kaldır" : "Remove from History"
    }

    var clipboardHistoryUnavailable: String {
        isTurkish ? "Bu öğe artık kullanılamıyor" : "This item is no longer available"
    }

    var imageLabel: String { isTurkish ? "Görsel" : "Image" }

    var fileLabel: String { isTurkish ? "Dosya" : "File" }

    func fileCountText(_ count: Int) -> String {
        isTurkish ? "\(count) dosya" : "\(count) files"
    }

    var copyAll: String { isTurkish ? "Tümünü Kopyala" : "Copy All" }

    var clear: String { isTurkish ? "Temizle" : "Clear" }

    func countText(_ count: Int) -> String {
        if isTurkish {
            return count == 1 ? "1 öğe" : "\(count) öğe"
        }
        return count == 1 ? "1 item" : "\(count) items"
    }

    // MARK: - Empty state

    var dropFilesHere: String { isTurkish ? "Dosyaları buraya bırakın" : "Drop files here" }

    var emptyStateSubtitle: String {
        isTurkish
            ? "Rafı açmak için ekranın üst ortasına gelin."
            : "Move to the top center of the screen to open Raf."
    }

    var orChooseFiles: String { isTurkish ? "veya dosya seçin" : "or choose files" }

    // MARK: - Item rows

    var open: String { isTurkish ? "Aç" : "Open" }

    var quickLook: String { isTurkish ? "Göz At (Quick Look)" : "Quick Look" }

    var share: String { isTurkish ? "Paylaş…" : "Share…" }

    var pin: String { isTurkish ? "Sabitle" : "Pin" }

    var unpin: String { isTurkish ? "Sabitlemeyi Kaldır" : "Unpin" }

    var revealInFinder: String { isTurkish ? "Finder'da Göster" : "Reveal in Finder" }

    var copy: String { isTurkish ? "Kopyala" : "Copy" }

    var copied: String { isTurkish ? "Kopyalandı" : "Copied" }

    var cut: String { isTurkish ? "Kes" : "Cut" }

    var removeFromShelf: String { isTurkish ? "Raftan Kaldır" : "Remove from Shelf" }

    var folder: String { isTurkish ? "Klasör" : "Folder" }

    /// Localized description of a file's type, following the app
    /// language. The system's `localizedTypeDescription` follows the
    /// macOS language instead, so e.g. a Turkish UI on an English
    /// system showed English types ("PDF Document", "JPEG image").
    func fileTypeDescription(for url: URL, isDirectory: Bool) -> String {
        if isDirectory {
            return url.pathExtension.lowercased() == "app"
                ? (isTurkish ? "Uygulama" : "Application")
                : folder
        }

        let ext = url.pathExtension.lowercased()
        let extUpper = url.pathExtension.uppercased()

        // Well-known document/image formats get their proper names.
        switch ext {
        case "pdf": return isTurkish ? "PDF belgesi" : "PDF document"
        case "jpg", "jpeg": return isTurkish ? "JPEG görseli" : "JPEG image"
        case "png": return isTurkish ? "PNG görseli" : "PNG image"
        case "heic", "heif": return isTurkish ? "HEIC görseli" : "HEIC image"
        case "gif": return isTurkish ? "GIF görseli" : "GIF image"
        case "tiff", "tif": return isTurkish ? "TIFF görseli" : "TIFF image"
        case "webp": return isTurkish ? "WebP görseli" : "WebP image"
        case "svg": return isTurkish ? "SVG görseli" : "SVG image"
        case "avif": return isTurkish ? "AVIF görseli" : "AVIF image"
        case "bmp": return isTurkish ? "BMP görseli" : "BMP image"
        case "doc", "docx": return isTurkish ? "Word belgesi" : "Word document"
        case "xls", "xlsx": return isTurkish ? "Excel tablosu" : "Excel spreadsheet"
        case "ppt", "pptx": return isTurkish ? "PowerPoint sunumu" : "PowerPoint presentation"
        case "pages": return isTurkish ? "Pages belgesi" : "Pages document"
        case "numbers": return isTurkish ? "Numbers tablosu" : "Numbers spreadsheet"
        case "key": return isTurkish ? "Keynote sunumu" : "Keynote presentation"
        case "rtf": return isTurkish ? "RTF belgesi" : "RTF document"
        case "odt": return isTurkish ? "ODT belgesi" : "ODT document"
        case "ods": return isTurkish ? "ODS tablosu" : "ODS spreadsheet"
        case "odp": return isTurkish ? "ODP sunumu" : "ODP presentation"
        case "txt": return isTurkish ? "Metin belgesi" : "Plain text document"
        case "md", "markdown": return isTurkish ? "Markdown belgesi" : "Markdown document"
        case "html", "htm": return isTurkish ? "HTML belgesi" : "HTML document"
        case "csv": return isTurkish ? "CSV dosyası" : "CSV file"
        case "json": return isTurkish ? "JSON dosyası" : "JSON file"
        case "xml": return isTurkish ? "XML dosyası" : "XML file"
        case "log": return isTurkish ? "Günlük dosyası" : "Log file"
        case "dmg": return isTurkish ? "Disk imajı" : "Disk image"
        case "pkg": return isTurkish ? "Yükleyici paketi" : "Installer package"
        case "zip": return isTurkish ? "ZIP arşivi" : "ZIP archive"
        default: break
        }

        // Everything else by coarse UTI category, named after the
        // extension ("MP4 videosu", "MP3 audio file", ...).
        if let type = UTType(filenameExtension: ext) {
            if type.conforms(to: .image) {
                return isTurkish
                    ? "\(extUpper.isEmpty ? "Görsel" : extUpper + " görseli")"
                    : "\(extUpper.isEmpty ? "Image" : extUpper + " image")"
            }
            if type.conforms(to: .movie) || type.conforms(to: .video) {
                return isTurkish
                    ? "\(extUpper.isEmpty ? "Video" : extUpper + " videosu")"
                    : "\(extUpper.isEmpty ? "Video" : extUpper + " video")"
            }
            if type.conforms(to: .audio) {
                return isTurkish
                    ? "\(extUpper.isEmpty ? "Ses dosyası" : extUpper + " ses dosyası")"
                    : "\(extUpper.isEmpty ? "Audio file" : extUpper + " audio file")"
            }
            if type.conforms(to: .archive) {
                return isTurkish
                    ? "\(extUpper.isEmpty ? "Arşiv" : extUpper + " arşivi")"
                    : "\(extUpper.isEmpty ? "Archive" : extUpper + " archive")"
            }
            if type.conforms(to: .text) || type.conforms(to: .sourceCode) {
                return isTurkish ? "Metin belgesi" : "Text document"
            }
        }

        if ext.isEmpty {
            return fileLabel
        }
        return isTurkish ? "\(extUpper) dosyası" : "\(extUpper) file"
    }

    // MARK: - Multi-selection & ZIP

    func selectedCountText(_ count: Int) -> String {
        isTurkish ? "\(count) seçili" : "\(count) selected"
    }

    var zipSelected: String { isTurkish ? "ZIP'le" : "ZIP" }

    var dragSelected: String { isTurkish ? "Sürükle" : "Drag" }

    var removeSelected: String { isTurkish ? "Kaldır" : "Remove" }

    var archiveCreated: String { isTurkish ? "ZIP arşivi oluşturuldu" : "ZIP archive created" }

    var archiveFailed: String { isTurkish ? "ZIP arşivi oluşturulamadı" : "Couldn't create ZIP archive" }

    // MARK: - Timer & Media

    var timerTitle: String { isTurkish ? "Zamanlayıcı" : "Timer" }

    var timerFinished: String { isTurkish ? "Süre doldu!" : "Timer finished!" }

    var previousTrack: String { isTurkish ? "Önceki Parça" : "Previous Track" }

    var playPause: String { isTurkish ? "Oynat / Duraklat" : "Play / Pause" }

    var nextTrack: String { isTurkish ? "Sonraki Parça" : "Next Track" }

    var resetTimer: String { isTurkish ? "Zamanlayıcıyı Sıfırla" : "Reset Timer" }

    var pauseTimer: String { isTurkish ? "Duraklat" : "Pause" }

    var resumeTimer: String { isTurkish ? "Devam Et" : "Resume" }

    func minutesText(_ minutes: Int) -> String {
        isTurkish ? "\(minutes) dk" : "\(minutes) min"
    }

    // MARK: - Toasts

    var itemAlreadyOnShelf: String {
        isTurkish ? "Öğe zaten rafta" : "Item is already on the shelf"
    }

    func itemsAddedText(_ count: Int) -> String {
        if isTurkish {
            return count == 1 ? "1 öğe eklendi" : "\(count) öğe eklendi"
        }
        return count == 1 ? "1 item added" : "\(count) items added"
    }

    func itemsCopiedText(_ count: Int) -> String {
        if isTurkish {
            return count == 1 ? "Kopyalandı" : "\(count) öğe kopyalandı"
        }
        return count == 1 ? "Copied" : "\(count) items copied"
    }

    var removedFromShelf: String { isTurkish ? "Raftan kaldırıldı" : "Removed from shelf" }

    var undoDone: String { isTurkish ? "Geri alındı" : "Undone" }

    var undoTitle: String { isTurkish ? "Geri Al (⌘Z)" : "Undo (⌘Z)" }

    var sortTitle: String { isTurkish ? "Sırala" : "Sort" }

    var sortManual: String { isTurkish ? "El ile" : "Manual" }

    var sortName: String { isTurkish ? "İsme göre (A–Z)" : "Name (A–Z)" }

    var sortDateNewest: String { isTurkish ? "En yeni önce" : "Newest first" }

    var sortDateOldest: String { isTurkish ? "En eski önce" : "Oldest first" }

    var sortType: String { isTurkish ? "Türe göre" : "Type" }

    var sortSizeLargest: String { isTurkish ? "En büyük önce" : "Largest first" }

    var sortSizeSmallest: String { isTurkish ? "En küçük önce" : "Smallest first" }

    var groupTitle: String { isTurkish ? "Grupla" : "Group" }

    var groupNone: String { isTurkish ? "Yok" : "None" }

    var groupType: String { isTurkish ? "Türe göre" : "By type" }

    var groupDate: String { isTurkish ? "Tarihe göre" : "By date" }

    var viewList: String { isTurkish ? "Liste görünümü" : "List view" }

    var viewGrid: String { isTurkish ? "Izgara görünümü" : "Grid view" }

    var categoryFolders: String { isTurkish ? "Klasörler" : "Folders" }

    var categoryImages: String { isTurkish ? "Görseller" : "Images" }

    var categoryPDFs: String { isTurkish ? "PDF'ler" : "PDFs" }

    var categoryDocuments: String { isTurkish ? "Belgeler" : "Documents" }

    var categoryArchives: String { isTurkish ? "Arşivler" : "Archives" }

    var categoryVideos: String { isTurkish ? "Videolar" : "Videos" }

    var categoryAudio: String { isTurkish ? "Sesler" : "Audio" }

    var categoryOther: String { isTurkish ? "Diğer" : "Other" }

    var todayGroup: String { isTurkish ? "Bugün" : "Today" }

    var yesterdayGroup: String { isTurkish ? "Dün" : "Yesterday" }

    var thisWeekGroup: String { isTurkish ? "Bu Hafta" : "This Week" }

    var olderGroup: String { isTurkish ? "Daha Eski" : "Older" }

    var shelfCleared: String { isTurkish ? "Raf temizlendi" : "Shelf cleared" }

    var pinnedItemsKept: String {
        isTurkish ? "Sabitlenen öğeler korundu" : "Pinned items kept"
    }

    var itemPinned: String { isTurkish ? "Öğe sabitlendi" : "Item pinned" }

    var itemUnpinned: String { isTurkish ? "Sabitleme kaldırıldı" : "Item unpinned" }

    var cutDone: String { isTurkish ? "Kesildi" : "Cut" }

    var clipboardWriteFailed: String {
        isTurkish ? "Panoya yazılamadı" : "Couldn't copy to the clipboard"
    }

    var noFilesOnClipboard: String {
        isTurkish ? "Panoda dosya, görsel veya metin yok" : "No files, images, or text on the clipboard"
    }

    // MARK: - Status item menu

    var openShelf: String { isTurkish ? "Rafı Aç" : "Open Raf" }

    var closeShelf: String { isTurkish ? "Rafı Kapat" : "Close Raf" }

    var addFiles: String { isTurkish ? "Dosya Ekle…" : "Add Files…" }

    var clearShelf: String { isTurkish ? "Rafı Temizle" : "Clear Shelf" }

    var appearanceMenuTitle: String { isTurkish ? "Görünüm" : "Appearance" }

    var pureBlack: String { isTurkish ? "Tam Siyah" : "Pure Black" }

    var frostedGlass: String { isTurkish ? "Buzlu Cam" : "Frosted Glass" }

    var liquidGlass: String { "Liquid Glass" }

    var multiMonitorMenuTitle: String { isTurkish ? "Çoklu Ekran" : "Multi-Monitor" }

    var followCursorScreen: String { isTurkish ? "İmlecin Olduğu Ekran" : "Follow Cursor" }

    var primaryScreenOnly: String { isTurkish ? "Yalnızca Ana Ekran" : "Primary Screen Only" }

    var globalHotkeyMenuTitle: String {
        isTurkish ? "Kısayol (⌥Space)" : "Global Shortcut (⌥Space)"
    }

    var launchAtLoginMenuTitle: String {
        isTurkish ? "Başlangıçta Çalıştır" : "Launch at Login"
    }

    var animateMusicMenuTitle: String {
        isTurkish ? "Müzik İkonunu Canlandır" : "Animate Music Icon"
    }

    var showMusicWhenClosedMenuTitle: String {
        isTurkish ? "Kapalıyken Müziği Göster" : "Show Music When Closed"
    }

    var hideWhenFullScreenMenuTitle: String {
        isTurkish ? "Tam Ekranda Gizle" : "Hide When Full Screen"
    }

    var hideDuringPresentationMenuTitle: String {
        isTurkish ? "Sunum / Ekran Paylaşımında Gizle" : "Hide During Presentation / Screen Sharing"
    }

    var presentationModeMenuTitle: String {
        isTurkish ? "Sunum Modu" : "Presentation Mode"
    }

    var clipboardHistoryMenuTitle: String {
        isTurkish ? "Pano Geçmişini Göster" : "Show Clipboard History"
    }

    var clearClipboardHistoryMenuTitle: String {
        isTurkish ? "Pano Geçmişini Temizle" : "Clear Clipboard History"
    }

    var languageMenuTitle: String { isTurkish ? "Dil" : "Language" }

    var howToUse: String { isTurkish ? "Nasıl Kullanılır?" : "How to Use?" }

    var quit: String { isTurkish ? "Raf'tan Çık" : "Quit Raf" }

    // MARK: - Open panel

    var addFilesPanelTitle: String { isTurkish ? "Rafa Dosya Ekle" : "Add Files to Shelf" }

    var addFilesPanelPrompt: String { isTurkish ? "Ekle" : "Add" }

    var addFilesPanelMessage: String {
        isTurkish
            ? "Rafa eklemek istediğiniz dosyaları veya klasörleri seçin."
            : "Choose files or folders to add to the shelf."
    }

    // MARK: - Clipboard extras (pin, OCR, Apple Intelligence)

    var pinToHistory: String { isTurkish ? "Sabitle" : "Pin" }

    var unpinFromHistory: String { isTurkish ? "Sabitlemeyi Kaldır" : "Unpin" }

    var pinnedEntriesKept: String {
        isTurkish ? "Sabitli kayıtlar korundu" : "Pinned entries kept"
    }

    var copyTextFromImage: String { isTurkish ? "Görseli Metne Çevir" : "Copy Text from Image" }

    var textRecognitionFailed: String {
        isTurkish ? "Metin okunamadı" : "Couldn't read text from the image"
    }

    var summarizeWithIntelligence: String {
        isTurkish ? "Apple Intelligence ile Özetle" : "Summarize with Apple Intelligence"
    }

    var summaryUnavailable: String {
        isTurkish ? "Özet kullanılamıyor" : "Summary unavailable"
    }

    var summaryCopied: String {
        isTurkish ? "Özet panoya kopyalandı" : "Summary copied to the clipboard"
    }

    var quickPasteMenuTitle: String {
        isTurkish ? "Hızlı Yapıştır (⌘⇧V)" : "Quick Paste (⌘⇧V)"
    }

    var quickPasteNoText: String {
        isTurkish ? "Panoda metin yok" : "No text on the clipboard"
    }

    var quickPasteNeedsAccessibility: String {
        isTurkish
            ? "Hızlı yapıştırma için Erişilebilirlik izni gerekli (Sistem Ayarları → Gizlilik ve Güvenlik)."
            : "Quick paste needs Accessibility permission (System Settings → Privacy & Security)."
    }

    // MARK: - Pomodoro

    var startPomodoro: String { isTurkish ? "Pomodoro (25/5)" : "Pomodoro (25/5)" }

    var pomodoroFocus: String { isTurkish ? "Odak" : "Focus" }

    var pomodoroBreak: String { isTurkish ? "Mola" : "Break" }

    var pomodoroFocusDone: String {
        isTurkish ? "Odak süresi bitti, mola zamanı!" : "Focus finished — break time!"
    }

    var pomodoroBreakDone: String {
        isTurkish ? "Mola bitti, odaklanmaya devam." : "Break over — back to focus."
    }

    func pomodoroRoundText(_ round: Int) -> String {
        isTurkish ? "Tur \(round)" : "Round \(round)"
    }

    // MARK: - Closed island activities

    var nextEventLabel: String { isTurkish ? "Sıradaki etkinlik" : "Next event" }

    var closedIslandSettingsTitle: String { isTurkish ? "Kapalı Ada" : "Closed Island" }

    var showClosedShelfCount: String {
        isTurkish ? "Raf öğe sayısını göster" : "Show shelf item count"
    }

    var showClosedTimer: String { isTurkish ? "Zamanlayıcıyı göster" : "Show timer" }

    var showClosedMusic: String { isTurkish ? "Müziği göster" : "Show music" }

    var showClosedIntelligence: String {
        isTurkish
            ? "Intelligence isteğini kanatta göster"
            : "Show intelligence requests in a wing"
    }

    var intelligenceCompletionSound: String {
        isTurkish
            ? "Yanıt bitince küçük bir ses çal"
            : "Play a small sound when a response finishes"
    }

    var intelligenceNotificationsSectionTitle: String {
        isTurkish ? "Bildirimler" : "Notifications"
    }

    var showClosedCalendar: String {
        isTurkish ? "Sıradaki takvimi göster" : "Show next calendar event"
    }

    var showClosedBattery: String { isTurkish ? "Pili göster" : "Show battery" }

    var showClosedCPU: String { isTurkish ? "CPU kullanımını göster" : "Show CPU usage" }

    var showClosedMemory: String { isTurkish ? "RAM kullanımını göster" : "Show memory usage" }

    var showClosedNetwork: String { isTurkish ? "Ağ kullanımını göster" : "Show network usage" }

    var systemStatsRefreshInterval: String {
        isTurkish
            ? "Sistem istatistikleri yenileme aralığı"
            : "System stats refresh interval"
    }

    func systemStatsIntervalText(seconds: Int) -> String {
        if seconds >= 60 {
            let minutes = seconds / 60
            return isTurkish
                ? "\(minutes) dakika"
                : (minutes == 1 ? "1 minute" : "\(minutes) minutes")
        }
        if isTurkish {
            return seconds == 1 ? "1 saniye" : "\(seconds) saniye"
        }
        return seconds == 1 ? "1 second" : "\(seconds) seconds"
    }

    var batteryOnlyWhenChargingOrLow: String {
        isTurkish
            ? "Pili yalnızca şarj olurken veya eşik altında göster"
            : "Show battery only while charging or below threshold"
    }

    func batteryThresholdText(_ percent: Int) -> String {
        isTurkish ? "Pil eşiği: %\(percent)" : "Battery threshold: \(percent)%"
    }

    var batteryShowPercentText: String {
        isTurkish ? "Yüzde metnini göster" : "Show percent text"
    }

    func calendarLookaheadText(_ minutes: Int) -> String {
        if minutes >= 24 * 60 {
            return isTurkish ? "Takvim ufkı: 24 saat" : "Calendar lookahead: 24 hours"
        }
        if minutes >= 60 {
            let hours = minutes / 60
            return isTurkish ? "Takvim ufkı: \(hours) saat" : "Calendar lookahead: \(hours) hours"
        }
        return isTurkish ? "Takvim ufkı: \(minutes) dk" : "Calendar lookahead: \(minutes) min"
    }

    var closedWingLeft: String { isTurkish ? "Sol kanat" : "Left wing" }

    var closedWingRight: String { isTurkish ? "Sağ kanat" : "Right wing" }

    var closedWingPlacement: String { isTurkish ? "Kanat" : "Wing" }

    var closedWidgetOrder: String { isTurkish ? "Sıra (öncelik)" : "Order (priority)" }

    var moveWidgetUp: String { isTurkish ? "Yukarı taşı" : "Move up" }

    var moveWidgetDown: String { isTurkish ? "Aşağı taşı" : "Move down" }

    func wingWidthText(_ points: Int) -> String {
        isTurkish ? "Kanat genişliği: \(points) pt" : "Wing width: \(points) pt"
    }

    var batteryThresholdTitle: String {
        isTurkish ? "Pil eşiği" : "Battery threshold"
    }

    var wingWidthTitle: String {
        isTurkish ? "Kanat genişliği" : "Wing width"
    }

    var wingOuterInsetTitle: String {
        isTurkish ? "Kanat dış boşluğu" : "Wing outer inset"
    }

    var widgetSpacingTitle: String {
        isTurkish ? "Widget aralığı" : "Widget spacing"
    }

    var closedIslandHeightTitle: String {
        isTurkish ? "Kapalı ada yüksekliği (0 = Otomatik)" : "Closed island height (0 = Auto)"
    }

    func wingPaddingText(_ points: Int) -> String {
        isTurkish ? "Kanat dış boşluğu: \(points) pt" : "Wing outer inset: \(points) pt"
    }

    func widgetSpacingText(_ points: Int) -> String {
        isTurkish ? "Widget aralığı: \(points) pt" : "Widget spacing: \(points) pt"
    }

    func closedIslandHeightText(_ points: Int) -> String {
        if points <= 0 {
            return isTurkish ? "Kapalı ada yüksekliği: Otomatik" : "Closed island height: Auto"
        }
        return isTurkish ? "Kapalı ada yüksekliği: \(points) pt" : "Closed island height: \(points) pt"
    }

    var closedActivitiesCanOpenPeek: String {
        isTurkish
            ? "Takvim/pil adayı tek başına açabilsin"
            : "Let calendar/battery open the island on their own"
    }

    var closedIslandNeedsPeekHint: String {
        isTurkish
            ? "Etkinlikler, en az bir kapalı ada öğesi görünürken kanatta görünür."
            : "Activities appear in a wing while at least one closed-island item is visible."
    }

    // MARK: - Closed island layout mode (auto/custom)

    var layoutModeTitle: String { isTurkish ? "Kanat düzeni" : "Wing layout" }

    var layoutAuto: String { isTurkish ? "Otomatik" : "Auto" }

    var layoutCustom: String { isTurkish ? "Özel" : "Custom" }

    var layoutAutoDescription: String {
        isTurkish
            ? "Kanat genişliği, iç boşluk ve aralık, notch boyutundan otomatik türetilir. Önerilen ayar budur."
            : "Wing width, inset, and spacing are derived automatically from your notch size. Recommended."
    }

    var layoutCustomDescription: String {
        isTurkish
            ? "Kanat genişliği, iç boşluk, aralık ve yüksekliği elle ayarlarsın."
            : "Set wing width, inset, spacing, and height yourself."
    }

    var layoutAutoLockedHint: String {
        isTurkish
            ? "Otomatik düzen seçili: bu değerler notch boyutuna göre hesaplanıyor. Elle ayarlamak için “Özel”i seç."
            : "Auto layout is on: these values follow your notch size. Choose Custom to edit them manually."
    }

    func autoLayoutValuesText(width: Int, inset: Int, spacing: Int) -> String {
        isTurkish
            ? "Otomatik değerler — genişlik: \(width) pt, dış boşluk: \(inset) pt, aralık: \(spacing) pt"
            : "Automatic values — width: \(width) pt, outer inset: \(inset) pt, spacing: \(spacing) pt"
    }

    func notchSizeText(width: Int, height: Int) -> String {
        isTurkish
            ? "Algılanan notch: \(width) × \(height) pt"
            : "Detected notch: \(width) × \(height) pt"
    }

    // MARK: - Onboarding

    var onboardingWindowTitle: String { isTurkish ? "Raf'a Hoş Geldin" : "Welcome to Raf" }

    var onboardingWelcomeTitle: String { isTurkish ? "Raf'a hoş geldin" : "Welcome to Raf" }

    var onboardingWelcomeBody: String {
        isTurkish
            ? "Dosyalarını, panonu, müziğini ve zamanlayıcını tek bir ada altında topla. Bir dakikadan kısa sürer."
            : "Keep your files, clipboard, music, and timers in one island. This takes less than a minute."
    }

    var onboardingOpenTip: String {
        isTurkish
            ? "Açmak için imleci ekranın üst ortasındaki notch'a getir — ya da ⌥Space'e bas."
            : "Hover over the notch at the top center of the screen to open Raf — or press ⌥Space."
    }

    var onboardingDropTip: String {
        isTurkish
            ? "Dosya, görsel ve metinleri adanın üzerine sürükleyip bırak. Kaynak dosyalar hiç değişmez."
            : "Drag files, images, and text onto the island. The original files are never touched."
    }

    var onboardingMenuTip: String {
        isTurkish
            ? "Menü çubuğundaki tepsi simgesi rafı açar; sağ tıklama hızlı eylemleri gösterir."
            : "The tray icon in the menu bar opens the shelf; right-click it for quick actions."
    }

    var onboardingFeaturesTitle: String {
        isTurkish ? "İçinde neler var?" : "What's inside"

    }

    var onboardingTimerFeature: String {
        isTurkish
            ? "Zamanlayıcı ve Pomodoro (25/5) — süre dolunca bildirim gelir, simge kapalı adada görünür."
            : "Timer and Pomodoro (25/5) — you'll get notified when time is up, and the countdown shows in the closed island."
    }

    var onboardingClipboardFeature: String {
        isTurkish
            ? "Pano geçmişi: son metin, görsel ve dosyalar; sabitleme, OCR ve hızlı yapıştırma (⌘⇧V)."
            : "Clipboard history: recent text, images, and files — with pinning, OCR, and quick paste (⌘⇧V)."
    }

    var onboardingMusicFeature: String {
        isTurkish
            ? "Şimdi Çalıyor müziği ve sıradaki takvim etkinliği / pil bilgisi kapalı adada."
            : "Now Playing music, plus your next calendar event and battery, right in the closed island."
    }

    var onboardingIntelligenceFeature: String {
        isTurkish
            ? "Apple Intelligence sohbeti ve pano metni özetleri — hepsi bu Mac'te, cihaz içinde."
            : "Apple Intelligence chat and clipboard summaries — all on-device, right on this Mac."
    }

    var onboardingLayoutTitle: String {
        isTurkish ? "Kapalı ada görünümü" : "Closed island look"
    }

    var onboardingLayoutBody: String {
        isTurkish
            ? "Otomatik, her notch boyutunda dengeli durur. Özel seçersen değerleri kendin belirlersin; sonra Ayarlar'dan değiştirebilirsin."
            : "Auto looks balanced on any notch size. Pick Custom to set the values yourself — you can change this later in Settings."
    }

    var onboardingFinishTitle: String { isTurkish ? "Hazırsın" : "You're all set" }

    var onboardingBack: String { isTurkish ? "Geri" : "Back" }

    var onboardingContinue: String { isTurkish ? "Devam" : "Continue" }

    var onboardingSkip: String { isTurkish ? "Atla" : "Skip" }

    var onboardingGetStarted: String { isTurkish ? "Başlayalım" : "Get Started" }

    var showOnboardingAgain: String {
        isTurkish ? "Hoş geldin ekranını tekrar göster" : "Show welcome screen again"
    }

    // MARK: - Settings

    var settingsTitle: String { isTurkish ? "Raf Ayarları" : "Raf Settings" }

    var settingsMenuItem: String { isTurkish ? "Ayarlar…" : "Settings…" }

    var generalSettingsTitle: String { isTurkish ? "Genel" : "General" }

    var appearanceSettingsTitle: String { isTurkish ? "Görünüm" : "Appearance" }

    var musicSettingsTitle: String { isTurkish ? "Müzik ve Ada" : "Music & Island" }

    var clipboardSettingsTitle: String { isTurkish ? "Pano" : "Clipboard" }

    var intelligenceSettingsTitle: String {
        isTurkish ? "Apple Intelligence" : "Apple Intelligence"
    }

    var aboutSettingsTitle: String { isTurkish ? "Hakkında" : "About" }

    var languageSetting: String { isTurkish ? "Dil" : "Language" }

    var intelligenceAvailable: String {
        isTurkish ? "Kullanılabilir" : "Available on this Mac"
    }

    var intelligenceUnavailable: String {
        isTurkish
            ? "Bu Mac'te kullanılamıyor (macOS 26+ ve Apple Intelligence gerekir)"
            : "Unavailable on this Mac (requires macOS 26+ with Apple Intelligence)"
    }

    var intelligenceDescription: String {
        isTurkish
            ? "Pano geçmişindeki metinleri Apple dönem içi modeliyle özetleyebilir ve Raf içinden sohbet edebilirsin. Her şey cihazda kalır."
            : "Summarize clipboard text with Apple's on-device model, or chat from inside Raf. Everything stays on this Mac."
    }

    var intelligenceChatTitle: String {
        isTurkish ? "Apple Intelligence ile Sohbet" : "Chat with Apple Intelligence"
    }

    var intelligenceChatPlaceholder: String {
        isTurkish ? "Apple Intelligence'a sor…" : "Ask Apple Intelligence…"
    }

    var intelligenceChatSend: String { isTurkish ? "Gönder" : "Send" }

    var intelligenceChatClear: String { isTurkish ? "Sohbeti temizle" : "Clear chat" }

    var intelligenceChatThinking: String { isTurkish ? "Düşünüyor…" : "Thinking…" }

    var intelligenceChatUnavailable: String {
        isTurkish
            ? "Sohbet bu Mac'te kullanılamıyor (macOS 26+ ve Apple Intelligence gerekir)."
            : "Chat is unavailable on this Mac (requires macOS 26+ with Apple Intelligence)."
    }

    var intelligenceChatError: String {
        isTurkish ? "Yanıt alınamadı. Tekrar dener misin?" : "Couldn't get a response. Try again?"
    }

    var intelligenceChatHelp: String {
        isTurkish ? "Apple Intelligence sohbeti" : "Apple Intelligence chat"
    }

    var intelligenceChatEmptyHint: String {
        isTurkish
            ? "Bir şey sor — yanıtlar bu Mac'teki cihaz içi modelden gelir."
            : "Ask anything — answers come from the on-device model on this Mac."
    }

    var intelligenceChatSuggestions: [String] {
        isTurkish
            ? ["Merhaba!", "Bana bir fikir ver", "Kısa bir özet yaz"]
            : ["Say hello", "Give me an idea", "Write a short summary"]
    }

    // MARK: - Chat expansion (attachments, history, local LLMs)

    var chatTitle: String { isTurkish ? "Raf Sohbet" : "Raf Chat" }

    var claudeCodePlaceholder: String { isTurkish ? "Claude'a mesaj yaz…" : "Message Claude…" }

    var claudeCodeEmptyHint: String {
        isTurkish
            ? "Bir şey sor — yanıtlar Claude Code üzerinden gelir."
            : "Ask anything — answers come through Claude Code."
    }

    var claudeCodeMissing: String {
        isTurkish
            ? "claude komutu bulunamadı. Claude Code'u kurup giriş yap."
            : "The claude command was not found. Install Claude Code and sign in."
    }

    var claudeCodeActivityToggle: String {
        isTurkish ? "Claude Code çalışırken kediyi göster" : "Show the cat while Claude Code is working"
    }

    var chatLocalPlaceholder: String {
        isTurkish ? "Yerel modele mesaj yaz…" : "Message your local model…"
    }

    var chatLocalEmptyHint: String {
        isTurkish
            ? "Bir şey sor — yanıtlar seçili yerel modelinden gelir."
            : "Ask anything — answers come from your selected local model."
    }

    var chatAttachFile: String { isTurkish ? "Dosya ekle…" : "Attach file…" }

    var chatDropToAttach: String {
        isTurkish
            ? "Eklemek için dosyaları buraya bırak"
            : "Drop files here to attach them"
    }

    var chatRemoveAttachment: String {
        isTurkish ? "Eki kaldır" : "Remove attachment"
    }

    var chatExtracting: String { isTurkish ? "Okunuyor…" : "Extracting…" }

    var chatHistoryTitle: String { isTurkish ? "Sohbet Geçmişi" : "Chat History" }

    var chatNewChat: String { isTurkish ? "Yeni Sohbet" : "New Chat" }

    var chatDeleteCurrent: String {
        isTurkish ? "Bu sohbeti sil" : "Delete this chat"
    }

    var chatDelete: String { isTurkish ? "Sil" : "Delete" }

    var chatFork: String { isTurkish ? "Fork Oluştur" : "Fork" }

    var chatForkHere: String {
        isTurkish ? "Buradan fork oluştur" : "Fork here"
    }

    var chatRegenerate: String {
        isTurkish ? "Yeniden üret" : "Regenerate"
    }

    var chatEdit: String { isTurkish ? "Düzenle" : "Edit" }

    var chatResend: String { isTurkish ? "Tekrar gönder" : "Resend" }

    var chatEditMessage: String {
        isTurkish ? "Mesajı düzenle" : "Edit message"
    }

    var chatToolArguments: String {
        isTurkish ? "Parametreler" : "Arguments"
    }

    var chatToolResult: String {
        isTurkish ? "Sonuç" : "Result"
    }

    var chatToolRunning: String {
        isTurkish ? "Çalıştırılıyor…" : "Running…"
    }

    func chatToolCalls(_ count: Int) -> String {
        isTurkish ? "\(count) araç çağrısı" : "\(count) tool calls"
    }

    var chatScrollToBottom: String {
        isTurkish ? "En alta in" : "Scroll to bottom"
    }

    var chatSave: String { isTurkish ? "Kaydet" : "Save" }

    var chatCancel: String { isTurkish ? "Vazgeç" : "Cancel" }

    var chatRename: String { isTurkish ? "Yeniden Adlandır…" : "Rename…" }

    var chatRenamePrompt: String {
        isTurkish ? "Sohbet başlığı" : "Chat title"
    }

    var chatMoveToGroup: String { isTurkish ? "Gruba Taşı" : "Move to Group" }

    var chatNewGroup: String { isTurkish ? "Yeni Grup…" : "New Group…" }

    var chatNewGroupPrompt: String {
        isTurkish ? "Grup adı" : "Group name"
    }

    var chatUngrouped: String { isTurkish ? "Gruplanmamış" : "Ungrouped" }

    var chatNoHistory: String {
        isTurkish
            ? "Henüz kayıtlı sohbet yok. Bir sohbet başlat, burada görünsün."
            : "No saved chats yet. Start a conversation and it will appear here."
    }

    var chatUntitled: String { isTurkish ? "Başlıksız sohbet" : "Untitled chat" }

    var chatBackend: String { isTurkish ? "Sohbet Modeli" : "Chat Backend" }

    var chatBaseURL: String { isTurkish ? "Sunucu Adresi" : "Base URL" }

    var chatModelName: String { isTurkish ? "Model Adı" : "Model Name" }

    var chatModelAutoPlaceholder: String {
        isTurkish
            ? "Otomatik (bulunan ilk model)"
            : "Auto (first available model)"
    }

    var chatModelAuto: String { isTurkish ? "Otomatik" : "Auto" }

    var chatModelsLoading: String {
        isTurkish ? "Modeller yükleniyor…" : "Loading models…"
    }

    var chatModelsUnavailable: String {
        isTurkish
            ? "Model listesi alınamadı (sunucu kapalı olabilir)"
            : "Couldn't load the model list (server may be off)"
    }

    var chatRefreshModels: String {
        isTurkish ? "Model listesini yenile" : "Refresh model list"
    }

    var chatLocalLLMDescription: String {
        isTurkish
            ? "Yerel bir LLM sunucusuna bağlan (Ollama, LM Studio veya OpenAI uyumlu). Model adı boş bırakılırsa sunucunun bulduğu ilk model kullanılır."
            : "Connect to a local LLM server (Ollama, LM Studio, or any OpenAI-compatible endpoint). Leave the model name empty to use the first model the server advertises."
    }

    var chatLocalServerTitle: String {
        isTurkish ? "Yerel Sunucu" : "Local Server"
    }

    var llmResetPreset: String {
        isTurkish ? "Varsayılana Dön" : "Reset to Preset"
    }

    // MARK: - Chat tools settings

    var chatToolsFolderSectionTitle: String {
        isTurkish ? "Dosyalar ve Arama" : "Files & Search"
    }

    var chatToolsComputerSectionTitle: String {
        isTurkish ? "Bu Mac" : "This Mac"
    }

    var chatToolsEnableAll: String {
        isTurkish ? "Tümünü Aç" : "Enable All"
    }

    var chatToolsDisableAll: String {
        isTurkish ? "Tümünü Kapat" : "Disable All"
    }

    var chatToolsFooter: String {
        isTurkish
            ? "Kapalı araçlar modele sunulmaz ve çalıştırılmaz. Dosya araçları, klasör eklenmeden de Desktop, Documents ve Downloads gibi standart ev klasörlerinde çalışır."
            : "Disabled tools are not offered to the model and never run. File tools also work without an attachment inside standard home folders such as Desktop, Documents, and Downloads."
    }

    func chatBackendHint(_ backend: ChatBackend) -> String {
        switch backend {
        case .appleIntelligence:
            return isTurkish
                ? "Bu Mac'teki cihaz içi model — internet gerekmez, her şey cihazda kalır."
                : "On-device model on this Mac — no internet needed, everything stays local."
        case .ollama:
            return isTurkish
                ? "Ollama ile indirdiğin modelleri bu Mac'te çalıştır."
                : "Run models you've pulled with Ollama, right on this Mac."
        case .lmStudio:
            return isTurkish
                ? "LM Studio'da yüklediğin modeli yerel sunucudan kullan."
                : "Use the model loaded in LM Studio via its local server."
        case .openAICompatible:
            return isTurkish
                ? "OpenAI uyumlu /v1/chat/completions API'si sunan herhangi bir yerel sunucu."
                : "Any local server offering an OpenAI-compatible /v1/chat/completions API."
        case .claudeCode:
            return isTurkish
                ? "Bu Mac'teki Claude Code'u kullanır. Mesajların Anthropic'e gönderilir ve planından düşer."
                : "Uses Claude Code on this Mac. Messages are sent to Anthropic and count against your plan."
        }
    }

    var llmTestConnection: String {
        isTurkish ? "Bağlantıyı Test Et" : "Test Connection"
    }

    var llmTesting: String { isTurkish ? "Test ediliyor…" : "Testing…" }

    var llmConnected: String { isTurkish ? "Bağlantı başarılı" : "Connected" }

    var llmConnectionFailed: String {
        isTurkish
            ? "Bağlanılamadı — sunucunun çalıştığını ve adresi kontrol et."
            : "Couldn't connect — check that the server is running and the URL is right."
    }

    func chatBackendTitle(_ backend: ChatBackend) -> String {
        switch backend {
        case .appleIntelligence: return "Apple Intelligence"
        case .ollama: return "Ollama"
        case .lmStudio: return "LM Studio"
        case .openAICompatible: return isTurkish ? "OpenAI Uyumlu" : "OpenAI-Compatible"
        case .claudeCode: return "Claude Code"
        }
    }

    var checkForUpdates: String { isTurkish ? "Güncellemeleri Denetle" : "Check for Updates" }

    var pickColorHelp: String {
        isTurkish ? "Ekrandan renk kodu kopyala" : "Pick color from screen"
    }

    var screenshotHelp: String {
        isTurkish ? "Ekran görüntüsü alıp rafa ekle" : "Capture screenshot to shelf"
    }

    var headerToolsSectionTitle: String {
        isTurkish ? "Üst Çubuk Araçları" : "Header Bar Tools"
    }

    var islandCatToggleTitle: String {
        isTurkish ? "Kapalı adada kedi gezsin" : "Show island cat"
    }

    var dropRingToggleTitle: String {
        isTurkish
            ? "Dosyayı bekletince işlem halkası göster"
            : "Show action ring when a drag pauses"
    }

    var dropRingConverting: String {
        isTurkish ? "İşleniyor…" : "Processing…"
    }

    var dropRingDone: String {
        isTurkish ? "Tamamlandı" : "Done"
    }

    var dropRingFailed: String {
        isTurkish ? "İşlem başarısız" : "Processing failed"
    }

    var catAmbientToggleTitle: String {
        isTurkish
            ? "Kedinin etrafında mevsim parçacıkları (kar, yaprak…)"
            : "Seasonal particles around the cat (snow, leaves…)"
    }

    var catAnimationIntensityTitle: String {
        isTurkish ? "Animasyon yoğunluğu" : "Animation intensity"
    }

    var catAnimationGentle: String { isTurkish ? "Sakin" : "Gentle" }
    var catAnimationNormal: String { isTurkish ? "Normal" : "Normal" }
    var catAnimationLively: String { isTurkish ? "Canlı" : "Lively" }

    var islandCatTestButton: String {
        isTurkish ? "Kediyi Şimdi Çıkar (Test)" : "Summon Cat Now (Test)"
    }

    var catColorTitle: String {
        isTurkish ? "Kedi Rengi" : "Cat Color"
    }

    var catFurWhite: String {
        isTurkish ? "Beyaz" : "White"
    }

    var catFurOrange: String {
        isTurkish ? "Turuncu" : "Orange"
    }

    var catFurGrey: String {
        isTurkish ? "Gri" : "Grey"
    }

    var catFurBlack: String {
        isTurkish ? "Siyah" : "Black"
    }

    var catOutfitTitle: String {
        isTurkish ? "Kedi Kıyafeti" : "Cat Outfit"
    }

    var catOutfitAuto: String {
        isTurkish ? "Otomatik (Mevsime Göre)" : "Automatic (Seasonal)"
    }

    var catOutfitNone: String {
        isTurkish ? "Yok" : "None"
    }

    var catOutfitChristmas: String {
        isTurkish ? "Yılbaşı Şapkası" : "Christmas Hat"
    }

    var catOutfitHalloween: String {
        isTurkish ? "Cadılar Bayramı Şapkası" : "Halloween Hat"
    }

    var catOutfitParty: String {
        isTurkish ? "Parti Şapkası" : "Party Hat"
    }

    var catOutfitSpring: String {
        isTurkish ? "İlkbahar Çiçeği" : "Spring Flower"
    }

    var catOutfitAutumn: String {
        isTurkish ? "Sonbahar Yaprağı" : "Autumn Leaf"
    }

    var catOutfitWinter: String {
        isTurkish ? "Kış Beresi" : "Winter Beanie"
    }

    var catOutfitSummer: String {
        isTurkish ? "Yaz Gözlüğü" : "Summer Sunglasses"
    }

    var catOutfitGlasses: String {
        isTurkish ? "Gözlük" : "Glasses"
    }

    var updateAvailableTitle: String { isTurkish ? "Yeni Raf sürümü var" : "A new Raf version is available" }

    func updateAvailableBody(_ version: String) -> String {
        isTurkish
            ? "\(version) sürümü çıktı. Şimdi güncellemek ister misin?"
            : "Version \(version) is available. Update now?"
    }

    var updateNotAvailable: String {
        isTurkish ? "Raf güncel görünüyor." : "Raf is up to date."
    }

    var updateCheckFailed: String {
        isTurkish ? "Güncelleme denetlenemedi." : "Couldn't check for updates."
    }

    var openReleasePage: String { isTurkish ? "Yayın Sayfasını Aç" : "Open Release Page" }

    var updateNow: String { isTurkish ? "Şimdi Güncelle" : "Update Now" }

    var updateLater: String { isTurkish ? "Sonra" : "Later" }

    /// Opt-in checkbox on the update prompt: when ticked (it starts
    /// ticked the first time), approving also turns on automatic
    /// updates for future periodic checks.
    var autoUpdateCheckbox: String {
        isTurkish
            ? "İlerideki denetimlerde de otomatik güncelle"
            : "Also update automatically in future checks"
    }

    var autoUpdateTitle: String { isTurkish ? "Otomatik güncellemeler" : "Automatic updates" }

    var developerTitle: String { isTurkish ? "Geliştirici" : "Developer" }

    var updatingTitle: String { isTurkish ? "Güncelleniyor…" : "Updating…" }

    var updateInstallFailed: String {
        isTurkish
            ? "Güncelleme kurulamadı. Yayın sayfasından indirip elle güncelleyebilirsiniz."
            : "Couldn't install the update. Download it from the release page instead."
    }

    // MARK: - Help alert

    var helpTitle: String { isTurkish ? "Raf nasıl kullanılır?" : "How to use Raf?" }

    var helpBody: String {
        if isTurkish {
            return """
                Rafı açmak için fareyi ekranın üst ortasına getirin.

                Dosyaları veya klasörleri rafın üzerine sürükleyip bırakın. Bir öğenin \
                üzerine geldiğinizde kopyalama, kesme ve kaldırma düğmeleri görünür. \
                Öğeleri rafın dışına sürükleyerek de kopyalayabilirsiniz.

                Saat simgesiyle hızlı bir geri sayım başlatabilir, pano simgesiyle son \
                kopyaladığınız metin, görsel ve dosyaları görebilirsiniz.

                Menü çubuğundaki Raf simgesine tıklayarak rafı açabilir, sağ tıklayarak \
                diğer işlemlere ulaşabilirsiniz. Menüden kapalıyken müziğin görünmesini \
                ve tam ekran uygulamalarda rafın gizlenmesini ayarlayabilirsiniz.
                """
        }
        return """
            Move the mouse to the top center of the screen to open Raf.

            Drag and drop files or folders onto the shelf. When you hover an item, \
            copy, cut, and remove buttons appear. You can also drag items out of \
            the shelf to copy them.

            Use the timer icon for a quick countdown and the clipboard icon to see \
            recent text, images, and files.

            Click the Raf icon in the menu bar to open the shelf, or right-click it \
            for more actions. The menu also controls whether music appears while the \
            shelf is closed and whether Raf hides over full-screen apps.
            """
    }

    var ok: String { isTurkish ? "Tamam" : "OK" }
}
