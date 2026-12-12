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
    }

    @Test("A fresh model defaults to English")
    @MainActor
    func modelDefaultsToEnglish() {
        let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
        let model = ShelfModel(defaults: defaults)
        #expect(model.language == .english)
        #expect(model.strings.pasteShelfItems == "Paste")
    }
}
