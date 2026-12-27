import SwiftUI

/// A compact glass pill button used for the island's inline actions
/// (selection bar, footer, empty state). The tinted fill brightens on
/// hover and the pill shrinks slightly while pressed.
struct ShelfTextButton: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentColor
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background {
                Capsule()
                    .fill(tint.opacity(isHovered ? 0.26 : 0.16))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(RafPressButtonStyle(scale: 0.94))
        .onHover { hovering in
            withAnimation(RafAnimation.snappy) {
                isHovered = hovering
            }
        }
        .help(title)
    }
}
