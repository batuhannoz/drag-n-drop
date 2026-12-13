import Foundation
import Testing

@testable import Raf

@Suite("App strings")
struct AppStringsTests {
    @Test("English is available and named in its own language")
    func englishLanguage() {
        #expect(AppLanguage.english.displayName == "English")
        #expect(AppLanguage.turkish.displayName == "Türkçe")
    }

    @Test("English strings are resolved for the default language")
    func englishStrings() {
        let strings = AppStrings(language: .english)
        #expect(strings.pasteShelfItems == "Paste")
        #expect(strings.dropFilesHere == "Drop files here")
        #expect(strings.countText(1) == "1 item")
        #expect(strings.countText(3) == "3 items")
        #expect(strings.openShelf == "Open Raf")
        #expect(strings.folder == "Folder")
        #expect(strings.updateNow == "Update Now")
        #expect(strings.chatEdit == "Edit")
        #expect(strings.showClosedCPU == "Show CPU usage")
        #expect(strings.systemStatsRefreshInterval == "System stats refresh interval")
        #expect(strings.systemStatsIntervalText(seconds: 1) == "1 second")
        #expect(strings.systemStatsIntervalText(seconds: 5) == "5 seconds")
        #expect(strings.systemStatsIntervalText(seconds: 60) == "1 minute")
        #expect(strings.showClosedMemory == "Show memory usage")
        #expect(strings.showClosedNetwork == "Show network usage")
        #expect(strings.chatResend == "Resend")
        #expect(strings.autoUpdateCheckbox == "Also update automatically in future checks")
        #expect(strings.autoUpdateTitle == "Automatic updates")
    }

    @Test("Turkish strings are resolved on request")
    func turkishStrings() {
        let strings = AppStrings(language: .turkish)
        #expect(strings.pasteShelfItems == "Yapıştır")
        #expect(strings.dropFilesHere == "Dosyaları buraya bırakın")
        #expect(strings.countText(1) == "1 öğe")
        #expect(strings.countText(3) == "3 öğe")
        #expect(strings.openShelf == "Rafı Aç")
        #expect(strings.folder == "Klasör")
        #expect(strings.updateNow == "Şimdi Güncelle")
        #expect(strings.chatEdit == "Düzenle")
        #expect(strings.showClosedCPU == "CPU kullanımını göster")
        #expect(strings.systemStatsRefreshInterval == "Sistem istatistikleri yenileme aralığı")
        #expect(strings.systemStatsIntervalText(seconds: 1) == "1 saniye")
        #expect(strings.systemStatsIntervalText(seconds: 5) == "5 saniye")
        #expect(strings.systemStatsIntervalText(seconds: 60) == "1 dakika")
        #expect(strings.showClosedMemory == "RAM kullanımını göster")
        #expect(strings.showClosedNetwork == "Ağ kullanımını göster")
        #expect(strings.chatResend == "Tekrar gönder")
        #expect(strings.autoUpdateCheckbox == "İlerideki denetimlerde de otomatik güncelle")
        #expect(strings.autoUpdateTitle == "Otomatik güncellemeler")
    }

    @Test("File type descriptions follow the app language, not the system")
    func fileTypeDescriptions() {
        let english = AppStrings(language: .english)
        let turkish = AppStrings(language: .turkish)

        func type(_ name: String, _ strings: AppStrings, isDirectory: Bool = false) -> String {
            strings.fileTypeDescription(
                for: URL(fileURLWithPath: "/tmp/\(name)"),
                isDirectory: isDirectory
            )
        }

        #expect(type("report.pdf", english) == "PDF document")
        #expect(type("report.pdf", turkish) == "PDF belgesi")
        #expect(type("photo.jpg", english) == "JPEG image")
        #expect(type("photo.jpg", turkish) == "JPEG görseli")
        #expect(type("photo.heic", turkish) == "HEIC görseli")
        #expect(type("clip.mp4", english) == "MP4 video")
        #expect(type("clip.mp4", turkish) == "MP4 videosu")
        #expect(type("song.mp3", english) == "MP3 audio file")
        #expect(type("song.mp3", turkish) == "MP3 ses dosyası")
        #expect(type("notes.zip", english) == "ZIP archive")
        #expect(type("notes.zip", turkish) == "ZIP arşivi")
        #expect(type("letter.docx", turkish) == "Word belgesi")
        #expect(type("data.xyzq", english) == "XYZQ file")
        #expect(type("data.xyzq", turkish) == "XYZQ dosyası")
        #expect(type("LICENSE", turkish) == "Dosya")
        #expect(type("projects", turkish, isDirectory: true) == "Klasör")
        #expect(type("projects", english, isDirectory: true) == "Folder")
        #expect(type("Raf.app", turkish, isDirectory: true) == "Uygulama")
        #expect(type("Raf.app", english, isDirectory: true) == "Application")
    }

    @Test("A fresh model defaults to English")
    @MainActor
    func modelDefaultsToEnglish() {
        let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
        let model = ShelfModel(defaults: defaults)
        #expect(model.language == .english)
        #expect(model.strings.pasteShelfItems == "Paste")
        #expect(!model.autoUpdateEnabled)
        model.setAutoUpdateEnabled(true)
        #expect(model.autoUpdateEnabled)
    }
}
