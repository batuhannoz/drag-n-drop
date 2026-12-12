import Foundation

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
