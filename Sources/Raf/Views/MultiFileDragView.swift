import AppKit
import SwiftUI

/// Native AppKit drag pill that drags all selected file URLs out at once.
struct MultiFileDragView: NSViewRepresentable {
    let urls: [URL]
    let title: String

    func makeNSView(context: Context) -> MultiDragPillNSView {
        MultiDragPillNSView(urls: urls, title: title)
    }

    func updateNSView(_ nsView: MultiDragPillNSView, context: Context) {
        nsView.urls = urls
        nsView.title = title
    }
}

final class MultiDragPillNSView: NSView, NSDraggingSource {
    var urls: [URL]
    var title: String {
        didSet { label.stringValue = title }
    }

    private let label = NSTextField(labelWithString: "")

    init(urls: [URL], title: String) {
        self.urls = urls
        self.title = title
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = 11
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.35).cgColor

        label.stringValue = title
        label.font = .systemFont(ofSize: 10.5, weight: .semibold)
        label.textColor = .controlAccentColor
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false

        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func mouseDragged(with event: NSEvent) {
        guard !urls.isEmpty else { return }

        let draggingItems: [NSDraggingItem] = urls.enumerated().map { index, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 32, height: 32)
            let offset = CGFloat(index) * 4
            item.setDraggingFrame(
                NSRect(x: offset, y: offset, width: 32, height: 32),
                contents: icon
            )
            return item
        }

        beginDraggingSession(with: draggingItems, event: event, source: self)
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }
}
