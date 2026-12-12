import SwiftUI

/// Notepad panel inside Raf: the user keeps several titled notebooks
/// and writes free-form text into the selected one. Text autosaves as
/// they type (see `NotepadStore`).
struct NotepadView: View {
    @ObservedObject var store: NotepadStore
    let strings: AppStrings

    @State private var renameText = ""
    @State private var showingRename = false
    @State private var showingDeleteConfirmation = false

    private var selected: Notebook? { store.selectedNotebook }

    var body: some View {
        VStack(spacing: 8) {
            toolbar

            if let selected {
                editor(for: selected)
            } else {
                emptyState
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(height: ShelfLayout.notepadHeight)
        .alert(strings.notepadRenameNotebook, isPresented: $showingRename) {
            TextField(strings.notepadRenameNotebook, text: $renameText)
            Button(strings.chatSave) {
                if let selected {
                    store.renameNotebook(id: selected.id, name: renameText)
                }
            }
            Button(strings.chatCancel, role: .cancel) {}
        }
        .alert(strings.notepadDeleteNotebook, isPresented: $showingDeleteConfirmation) {
            Button(strings.notepadDeleteNotebook, role: .destructive) {
                if let selected {
                    store.deleteNotebook(id: selected.id)
                }
            }
            Button(strings.chatCancel, role: .cancel) {}
        } message: {
            Text(strings.notepadDeleteConfirm)
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        HStack(spacing: 6) {
            Menu {
                ForEach(store.notebooks) { notebook in
                    Button {
                        store.selectNotebook(id: notebook.id)
                    } label: {
                        if notebook.id == selected?.id {
                            Label(notebook.name, systemImage: "checkmark")
                        } else {
                            Text(notebook.name)
                        }
                    }
                }

                Divider()

                Button {
                    createNotebook()
                } label: {
                    Label(strings.notepadNewNotebook, systemImage: "plus")
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.accentColor)

                    Text(selected?.name ?? strings.notepadTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .fixedSize(horizontal: true, vertical: false)

            Spacer(minLength: 8)

            toolbarButton(symbol: "pencil", help: strings.notepadRenameNotebook) {
                renameText = selected?.name ?? ""
                showingRename = true
            }
            .disabled(selected == nil)

            toolbarButton(symbol: "plus", help: strings.notepadNewNotebook) {
                createNotebook()
            }

            toolbarButton(symbol: "trash", help: strings.notepadDeleteNotebook) {
                showingDeleteConfirmation = true
            }
            .disabled(selected == nil)
        }
    }

    private func toolbarButton(symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.white.opacity(0.8))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: - Editor

    private func editor(for notebook: Notebook) -> some View {
        ZStack(alignment: .topLeading) {
            TextEditor(
                text: Binding(
                    get: { notebook.text },
                    set: { store.updateText(id: notebook.id, text: $0) }
                )
            )
            .font(.system(size: 12))
            .foregroundStyle(Color.white.opacity(0.92))
            .scrollContentBackground(.hidden)
            .background(Color.white.opacity(0.04))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if notebook.text.isEmpty {
                Text(strings.notepadPlaceholder)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.35))
                    .padding(.leading, 16)
                    .padding(.top, 14)
                    .allowsHitTesting(false)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "note.text")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(Color.white.opacity(0.4))

            Text(strings.notepadEmpty)
                .font(.system(size: 11.5))
                .foregroundStyle(Color.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)

            Button {
                createNotebook()
            } label: {
                Label(strings.notepadNewNotebook, systemImage: "plus")
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func createNotebook() {
        store.createNotebook(named: strings.notepadDefaultName(store.notebooks.count + 1))
    }
}
