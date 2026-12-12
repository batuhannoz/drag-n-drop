import Combine
import Foundation

/// One notebook in the notepad: a titled, free-form text the user
/// writes into. Notebooks are created, renamed, and deleted from the
/// notepad panel; their text is autosaved as the user types.
struct Notebook: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var text: String = ""
    var createdAt = Date()
    var updatedAt = Date()
}

/// Persists the user's notebooks (and which one was open last) as a
/// single JSON file in Application Support. All operations are
/// synchronous and tiny — one small file.
@MainActor
final class NotepadStore: ObservableObject {
    @Published private(set) var notebooks: [Notebook] = []
    @Published private(set) var selectedNotebookID: UUID?

    let fileURL: URL

    private struct PersistedState: Codable {
        var notebooks: [Notebook]
        var selectedNotebookID: UUID?
    }

    init(fileURL: URL = NotepadStore.defaultFileURL()) {
        self.fileURL = fileURL
        load()
    }

    static func defaultFileURL() -> URL {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Raf", isDirectory: true)
            .appendingPathComponent("notebooks.json")
    }

    /// The notebook the editor shows: the selected one when it still
    /// exists, otherwise the first notebook.
    var selectedNotebook: Notebook? {
        notebooks.first(where: { $0.id == selectedNotebookID }) ?? notebooks.first
    }

    // MARK: - CRUD

    @discardableResult
    func createNotebook(named name: String) -> Notebook {
        let notebook = Notebook(name: name)
        notebooks.append(notebook)
        selectedNotebookID = notebook.id
        save()
        return notebook
    }

    func deleteNotebook(id: UUID) {
        let wasSelected = selectedNotebook?.id == id
        notebooks.removeAll { $0.id == id }
        if wasSelected {
            selectedNotebookID = notebooks.first?.id
        }
        save()
    }

    func renameNotebook(id: UUID, name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
            let index = notebooks.firstIndex(where: { $0.id == id })
        else { return }
        notebooks[index].name = trimmed
        notebooks[index].updatedAt = Date()
        save()
    }

    func updateText(id: UUID, text: String) {
        guard let index = notebooks.firstIndex(where: { $0.id == id }),
            notebooks[index].text != text
        else { return }
        notebooks[index].text = text
        notebooks[index].updatedAt = Date()
        save()
    }

    func selectNotebook(id: UUID) {
        guard notebooks.contains(where: { $0.id == id }), selectedNotebookID != id else { return }
        selectedNotebookID = id
        save()
    }

    // MARK: - Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode(PersistedState.self, from: data)
        else { return }
        notebooks = decoded.notebooks
        selectedNotebookID = decoded.selectedNotebookID
    }

    private func save() {
        let state = PersistedState(notebooks: notebooks, selectedNotebookID: selectedNotebookID)
        guard let data = try? JSONEncoder().encode(state) else { return }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: [.atomic])
    }
}
