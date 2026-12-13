import AppKit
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
                HStack(spacing: 7) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(LinearGradient.rafAccent)
                        }
                        .overlay {
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                        }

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
        RafIconButton(systemImage: symbol, size: 24, iconSize: 10, help: help) {
            action()
        }
    }

    // MARK: - Editor

    private func editor(for notebook: Notebook) -> some View {
        ZStack(alignment: .topLeading) {
            NotepadTextEditor(
                // Look the text up live by id instead of capturing
                // the notebook value: the representable (and its
                // coordinator) is reused across notebook switches,
                // and a captured snapshot would keep reading/writing
                // the previously selected notebook.
                text: Binding(
                    get: { store.notebooks.first(where: { $0.id == notebook.id })?.text ?? "" },
                    set: { store.updateText(id: notebook.id, text: $0) }
                )
            )
            .background {
                RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.055),
                                Color.white.opacity(0.025),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .overlay {
                RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
            }
            .clipShape(RoundedRectangle(cornerRadius: RafRadius.row, style: .continuous))

            if notebook.text.isEmpty {
                // Matches the text view's inset (12pt) plus its default
                // 5pt line-fragment padding, horizontally; 10pt vertically.
                Text(strings.notepadPlaceholder)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.35))
                    .padding(.leading, 17)
                    .padding(.top, 10)
                    .allowsHitTesting(false)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "note.text")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient.rafAccent)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.2), lineWidth: 1)
                }
                .shadow(color: Color.accentColor.opacity(0.3), radius: 8, y: 3)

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

/// AppKit-backed editor for the notepad. SwiftUI's `TextEditor` hugs
/// its edges and offers no link styling controls; an `NSTextView`
/// gives real side/top insets (`textContainerInset`) and automatic
/// link detection with clickable, underlined links.
private struct NotepadTextEditor: NSViewRepresentable {
    @Binding var text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.font = .systemFont(ofSize: 12)
        textView.textColor = NSColor.white.withAlphaComponent(0.92)
        textView.drawsBackground = false
        textView.isRichText = false
        textView.isAutomaticLinkDetectionEnabled = true
        textView.isAutomaticTextCompletionEnabled = false
        textView.textContainerInset = NSSize(width: 12, height: 10)
        textView.linkTextAttributes = [
            .foregroundColor: NSColor.controlAccentColor,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ]
        textView.delegate = context.coordinator
        textView.string = text
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        // `makeCoordinator` runs only once, so point its binding at
        // the currently selected notebook on every update. Without
        // this, keystrokes after a switch were written into the
        // previous notebook's binding — and the re-render then reset
        // the editor to the new notebook's saved text, so typed
        // characters appeared and immediately vanished.
        context.coordinator.rebind(to: $text)

        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.window?.firstResponder === textView {
            context.coordinator.editorHadFocus = true
        }
        guard textView.string != text else { return }

        // Preserve the caret/selection across external text changes
        // (e.g. switching notebooks); our own keystrokes arrive here
        // with identical strings and never reach this branch.
        let selected = textView.selectedRange()
        let length = (text as NSString).length
        textView.string = text
        let location = min(selected.location, length)
        let selectionLength = min(selected.length, length - location)
        textView.setSelectedRange(NSRange(location: location, length: selectionLength))

        // Switching notebooks happens via the toolbar menu, which
        // can drop first-responder status; put the caret back so
        // writing can continue without an extra click.
        if context.coordinator.editorHadFocus {
            DispatchQueue.main.async { [weak textView] in
                guard let textView, textView.window?.firstResponder !== textView else { return }
                textView.window?.makeFirstResponder(textView)
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        @Binding var text: String
        /// Set once the user has typed (or focuses the editor), so a
        /// notebook switch can restore first-responder status.
        var editorHadFocus = false

        init(text: Binding<String>) {
            _text = text
        }

        /// Points the delegate's binding at the currently selected
        /// notebook (called from `updateNSView` on every pass, since
        /// the coordinator is created only once per editor).
        func rebind(to binding: Binding<String>) {
            _text = binding
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            editorHadFocus = true
            text = textView.string
        }

        func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
            let url: URL?
            if let value = link as? URL {
                url = value
            } else if let string = link as? String {
                url = URL(string: string)
            } else {
                url = nil
            }
            guard let url else { return false }
            NSWorkspace.shared.open(url)
            return true
        }
    }
}
