import AppKit
import SwiftUI

/// "Send to" strip under the shelf list: copy the selected items (or all
/// items when nothing is selected) to a folder, by mail, or via Share.
struct SendToBar: View {
    let strings: AppStrings
    let onSendToFolder: (URL) -> Void
    let onSendByMail: () -> Void
    let onShare: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            targetChip(symbol: "desktopcomputer", title: strings.sendToDesktop) {
                onSendToFolder(folderURL(for: .desktopDirectory))
            }
            targetChip(symbol: "arrow.down.circle", title: strings.sendToDownloads) {
                onSendToFolder(folderURL(for: .downloadsDirectory))
            }
            targetChip(symbol: "folder", title: strings.sendToDocuments) {
                onSendToFolder(folderURL(for: .documentDirectory))
            }
            targetChip(symbol: "envelope", title: "Mail") {
                onSendByMail()
            }
            targetChip(symbol: "square.and.arrow.up", title: strings.share.replacingOccurrences(of: "…", with: "")) {
                onShare()
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: ShelfLayout.sendBarHeight)
    }

    private func folderURL(for directory: FileManager.SearchPathDirectory) -> URL {
        FileManager.default.urls(for: directory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
    }

    private func targetChip(symbol: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(height: 22)
            .foregroundStyle(Color.white.opacity(0.85))
            .background(Color.white.opacity(0.08), in: Capsule())
            .overlay {
                Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
