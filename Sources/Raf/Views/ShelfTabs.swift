import SwiftUI

/// The sections of the expanded island. Exactly one shows at a time.
enum ShelfTab: String, CaseIterable, Sendable {
    case files
    case clipboard
    case notes
    case chat

    /// The header tool that switches a tab off in Settings; files is
    /// always available.
    var headerTool: HeaderTool? {
        switch self {
        case .files: return nil
        case .clipboard: return .clipboard
        case .notes: return .notepad
        case .chat: return .intelligenceChat
        }
    }

    func title(strings: AppStrings) -> String {
        let turkish = strings.language == .turkish
        switch self {
        case .files: return turkish ? "Dosyalar" : "Files"
        case .clipboard: return turkish ? "Pano" : "Clipboard"
        case .notes: return turkish ? "Notlar" : "Notes"
        case .chat: return turkish ? "Sohbet" : "Chat"
        }
    }
}

/// Apple-style segmented control with a sliding selection pill.
struct ShelfTabBar: View {
    let tabs: [ShelfTab]
    let selection: ShelfTab
    let strings: AppStrings
    let onSelect: (ShelfTab) -> Void

    @Namespace private var pill

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.self) { tab in
                let selected = tab == selection
                Button {
                    onSelect(tab)
                } label: {
                    Text(tab.title(strings: strings))
                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? RafColor.label : RafColor.secondaryLabel)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(RafColor.fill)
                                    .matchedGeometryEffect(id: "pill", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(RafColor.quaternaryFill))
        .animation(RafAnimation.snappy, value: selection)
    }
}
