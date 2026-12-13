import SwiftUI

/// First-launch onboarding: teaches the basics, then lets the user pick the
/// closed-island layout — Automatic (derived from the notch size, fields
/// locked) or Custom (manual numeric fields). Reaching Get Started or Skip
/// marks onboarding complete via the finish closure.
struct OnboardingView: View {
    @ObservedObject var model: ShelfModel
    let onFinish: () -> Void

    @State private var page = 0
    private let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(RafAnimation.gentle, value: page)
                .transition(.opacity.combined(with: .scale(scale: 0.985)))

            Divider()
            footer
        }
        .frame(width: 580, height: 480)
        .tint(Color.accentColor)
        .background {
            ZStack {
                Color(nsColor: .windowBackgroundColor)

                RadialGradient(
                    colors: [Color.accentColor.opacity(0.16), .clear],
                    center: .topLeading,
                    startRadius: 10,
                    endRadius: 340
                )

                RadialGradient(
                    colors: [Color(red: 0.62, green: 0.35, blue: 0.98).opacity(0.10), .clear],
                    center: .bottomTrailing,
                    startRadius: 10,
                    endRadius: 340
                )
            }
            .ignoresSafeArea()
        }
    }

    // MARK: - Pages

    @ViewBuilder
    private var content: some View {
        switch page {
        case 0: welcomePage
        case 1: featuresPage
        default: layoutPage
        }
    }

    private var welcomePage: some View {
        VStack(spacing: 16) {
            Image(systemName: "tray.full.fill")
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 68, height: 68)
                .background {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(LinearGradient.rafAccent)
                        .shadow(color: Color.accentColor.opacity(0.4), radius: 12, y: 5)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.25), lineWidth: 1)
                }

            VStack(spacing: 6) {
                Text(model.strings.onboardingWelcomeTitle)
                    .font(.system(size: 24, weight: .bold))

                Text(model.strings.onboardingWelcomeBody)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 430)
            }

            Picker("", selection: languageBinding) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(language.displayName).tag(language)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)

            VStack(alignment: .leading, spacing: 8) {
                tipRow(symbol: "cursorarrow.rays", text: model.strings.onboardingOpenTip)
                tipRow(symbol: "tray.and.arrow.down", text: model.strings.onboardingDropTip)
                tipRow(symbol: "menubar.dock.rectangle", text: model.strings.onboardingMenuTip)
            }
            .padding(14)
            .frame(maxWidth: 440, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.regularMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.secondary.opacity(0.16), lineWidth: 1)
            }
        }
        .padding(28)
    }

    private func tipRow(symbol: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 26, height: 26)
                .background {
                    Circle().fill(Color.accentColor.opacity(0.12))
                }

            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var featuresPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.strings.onboardingFeaturesTitle)
                .font(.system(size: 20, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 10) {
                featureRow(
                    symbol: "timer",
                    color: .orange,
                    text: model.strings.onboardingTimerFeature
                )
                featureRow(
                    symbol: "list.clipboard",
                    color: .blue,
                    text: model.strings.onboardingClipboardFeature
                )
                featureRow(
                    symbol: "music.note",
                    color: .pink,
                    text: model.strings.onboardingMusicFeature
                )
                featureRow(
                    symbol: "sparkles",
                    color: .purple,
                    text: model.strings.onboardingIntelligenceFeature
                )
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func featureRow(symbol: String, color: Color, text: String) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(color.gradient)
                }

            Text(text)
                .font(.system(size: 12.5))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 0)
        }
        .padding(11)
        .background {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.16), lineWidth: 1)
        }
    }

    private var layoutPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.strings.onboardingLayoutTitle)
                .font(.system(size: 20, weight: .bold))

            Text(model.strings.onboardingLayoutBody)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Text(
                model.strings.notchSizeText(
                    width: Int(model.compactSize.width.rounded()),
                    height: Int(model.compactSize.height.rounded())
                )
            )
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                modeCard(.auto, description: model.strings.layoutAutoDescription)
                modeCard(.custom, description: model.strings.layoutCustomDescription)
            }

            islandPreview

            if model.closedIslandLayoutMode == .auto {
                let geometry = model.closedIslandGeometry
                Text(
                    model.strings.autoLayoutValuesText(
                        width: Int(geometry.wingWidth.rounded()),
                        inset: Int(geometry.outerInset.rounded()),
                        spacing: Int(geometry.widgetSpacing.rounded())
                    )
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    NumericFieldRow(
                        title: model.strings.wingWidthTitle,
                        unit: "pt",
                        range: 0...160,
                        value: Binding(
                            get: { model.closedWingWidth },
                            set: { model.setClosedWingWidth($0) }
                        )
                    )
                    NumericFieldRow(
                        title: model.strings.wingOuterInsetTitle,
                        unit: "pt",
                        range: 0...28,
                        value: Binding(
                            get: { model.closedWingPadding },
                            set: { model.setClosedWingPadding($0) }
                        )
                    )
                    NumericFieldRow(
                        title: model.strings.widgetSpacingTitle,
                        unit: "pt",
                        range: 0...24,
                        value: Binding(
                            get: { model.closedWidgetSpacing },
                            set: { model.setClosedWidgetSpacing($0) }
                        )
                    )
                    NumericFieldRow(
                        title: model.strings.closedIslandHeightTitle,
                        unit: "pt",
                        range: 0...96,
                        value: Binding(
                            get: { model.closedIslandHeight },
                            set: { model.setClosedIslandHeight($0) }
                        )
                    )
                }
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func modeCard(_ mode: ClosedIslandLayoutMode, description: String) -> some View {
        let isSelected = model.closedIslandLayoutMode == mode
        let title = mode == .auto ? model.strings.layoutAuto : model.strings.layoutCustom

        return Button {
            model.setClosedIslandLayoutMode(mode)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        .contentTransition(.symbolEffect(.replace))

                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                }

                Text(description)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(.regularMaterial)
            }
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.secondary.opacity(0.3),
                        lineWidth: isSelected ? 2 : 1
                    )
            }
        }
        .buttonStyle(RafPressButtonStyle(scale: 0.98))
        .animation(RafAnimation.snappy, value: isSelected)
    }

    /// A proportional sketch of the closed island for the current values:
    /// black body, grey notch block in the middle, sample wing content.
    private var islandPreview: some View {
        let geometry = model.closedIslandGeometry
        let height = model.closedDisplayHeight(compactHeight: model.compactSize.height)
        let totalWidth = model.compactSize.width + geometry.wingWidth * 2
        let scale = min(1, 480 / max(totalWidth, 1))

        return HStack {
            Spacer()

            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black)
                    .frame(width: totalWidth * scale, height: height * scale)
                    .overlay {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 5)

                // The physical notch.
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(white: 0.16))
                    .frame(width: model.compactSize.width * scale, height: height * scale)

                HStack(spacing: 4 * scale) {
                    HStack(spacing: 3) {
                        Image(systemName: "tray.full.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.accentColor)
                        Text("2")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                    }
                    .padding(.trailing, model.compactSize.width * scale / 2)

                    Spacer(minLength: 0)

                    HStack(spacing: 3) {
                        Image(systemName: "battery.75.bolt")
                            .font(.system(size: 9))
                            .foregroundStyle(Color.green)
                        Text("%60")
                            .font(.system(size: 8.5, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                    .padding(.leading, model.compactSize.width * scale / 2)
                }
                .padding(.horizontal, max(geometry.outerInset * scale, 2))
                .frame(width: totalWidth * scale, height: height * scale)
            }

            Spacer()
        }
        .padding(.vertical, 4)
    }

    // MARK: - Footer

    private var footer: some View {
        // The side groups take equal flexible width so the page dots
        // sit at the exact center: with spacers alone they drifted
        // because the left side (Back only, sometimes absent) and
        // the right side (Skip + Continue) are different widths.
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                if page > 0 {
                    Button(model.strings.onboardingBack) {
                        page -= 1
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 5) {
                ForEach(0..<pageCount, id: \.self) { index in
                    Capsule()
                        .fill(index == page ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: index == page ? 20 : 7, height: 7)
                }
            }
            .animation(RafAnimation.snappy, value: page)

            HStack(spacing: 10) {
                if page < pageCount - 1 {
                    Button(model.strings.onboardingSkip) {
                        onFinish()
                    }
                }

                Button(page == pageCount - 1 ? model.strings.onboardingGetStarted : model.strings.onboardingContinue) {
                    if page == pageCount - 1 {
                        onFinish()
                    } else {
                        page += 1
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var languageBinding: Binding<AppLanguage> {
        Binding(get: { model.language }, set: { model.setLanguage($0) })
    }
}
