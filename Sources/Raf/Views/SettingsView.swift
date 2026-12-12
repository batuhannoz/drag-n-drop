import AppKit
import SwiftUI

/// Settings window content. Everything that used to crowd the status item
/// menu lives here, grouped by topic in tabs.
struct SettingsView: View {
    @ObservedObject var model: ShelfModel
    @ObservedObject var clipboard: ClipboardHistoryController
    let onClearClipboardHistory: () -> Void
    let onCheckForUpdates: () -> Void
    let onShowHelp: () -> Void

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label(model.strings.generalSettingsTitle, systemImage: "gearshape")
                }

            appearanceTab
                .tabItem {
                    Label(model.strings.appearanceSettingsTitle, systemImage: "paintpalette")
                }

            musicTab
                .tabItem {
                    Label(model.strings.musicSettingsTitle, systemImage: "music.note")
                }

            clipboardTab
                .tabItem {
                    Label(model.strings.clipboardSettingsTitle, systemImage: "list.clipboard")
                }

            intelligenceTab
                .tabItem {
                    Label(model.strings.intelligenceSettingsTitle, systemImage: "sparkles")
                }

            aboutTab
                .tabItem {
                    Label(model.strings.aboutSettingsTitle, systemImage: "info.circle")
                }
        }
        .frame(width: 560, height: 420)
    }

    // MARK: - Tabs

    private var generalTab: some View {
        Form {
            Picker(model.strings.languageSetting, selection: languageBinding) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(language.displayName).tag(language)
                }
            }
            Toggle(
                model.strings.launchAtLoginMenuTitle,
                isOn: Binding(
                    get: { model.launchAtLoginEnabled },
                    set: { model.setLaunchAtLoginEnabled($0) }
                )
            )
            Toggle(
                model.strings.globalHotkeyMenuTitle,
                isOn: Binding(
                    get: { model.globalHotkeyEnabled },
                    set: { model.setGlobalHotkeyEnabled($0) }
                )
            )
            Toggle(
                model.strings.quickPasteMenuTitle,
                isOn: Binding(
                    get: { model.quickPasteEnabled },
                    set: { model.setQuickPasteEnabled($0) }
                )
            )
            Picker(model.strings.multiMonitorMenuTitle, selection: multiMonitorBinding) {
                Text(model.strings.followCursorScreen).tag(MultiMonitorBehavior.followCursor)
                Text(model.strings.primaryScreenOnly).tag(MultiMonitorBehavior.primaryOnly)
            }
        }
        .formStyle(.grouped)
    }

    private var appearanceTab: some View {
        Form {
            Picker(model.strings.appearanceSettingsTitle, selection: appearanceBinding) {
                Text(model.strings.pureBlack).tag(IslandAppearance.pureBlack)
                Text(model.strings.frostedGlass).tag(IslandAppearance.frostedGlass)
                if #available(macOS 26.0, *) {
                    Text(model.strings.liquidGlass).tag(IslandAppearance.liquidGlass)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .formStyle(.grouped)
    }

    private var musicTab: some View {
        Form {
            Toggle(
                model.strings.animateMusicMenuTitle,
                isOn: Binding(
                    get: { model.animateMusicVisualizer },
                    set: { model.setAnimateMusicVisualizer($0) }
                )
            )
            Toggle(
                model.strings.showMusicWhenClosedMenuTitle,
                isOn: Binding(
                    get: { model.showMusicWhenClosed },
                    set: { model.setShowMusicWhenClosed($0) }
                )
            )
            Toggle(
                model.strings.hideWhenFullScreenMenuTitle,
                isOn: Binding(
                    get: { model.hideWhenFullScreen },
                    set: { model.setHideWhenFullScreen($0) }
                )
            )
        }
        .formStyle(.grouped)
    }

    private var clipboardTab: some View {
        Form {
            LabeledContent(model.strings.clipboardHistoryTitle) {
                Text("\(clipboard.entries.count)")
            }
            Button(model.strings.clearClipboardHistoryMenuTitle) {
                onClearClipboardHistory()
            }
            .disabled(clipboard.entries.isEmpty)
        }
        .formStyle(.grouped)
    }

    private var intelligenceTab: some View {
        Form {
            LabeledContent(model.strings.intelligenceSettingsTitle) {
                Text(
                    AppleIntelligence.isAvailable
                        ? model.strings.intelligenceAvailable
                        : model.strings.intelligenceUnavailable
                )
                .foregroundStyle(.secondary)
            }
            Text(model.strings.intelligenceDescription)
                .foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        Form {
            LabeledContent("Raf") {
                Text(UpdateChecker.currentVersion)
                    .foregroundStyle(.secondary)
            }
            Button(model.strings.checkForUpdates) {
                onCheckForUpdates()
            }
            Button(model.strings.howToUse) {
                onShowHelp()
            }
            Button(model.strings.quit) {
                NSApp.terminate(nil)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Bindings

    private var languageBinding: Binding<AppLanguage> {
        Binding(get: { model.language }, set: { model.setLanguage($0) })
    }

    private var appearanceBinding: Binding<IslandAppearance> {
        Binding(get: { model.appearance }, set: { model.setAppearance($0) })
    }

    private var multiMonitorBinding: Binding<MultiMonitorBehavior> {
        Binding(get: { model.multiMonitorBehavior }, set: { model.setMultiMonitorBehavior($0) })
    }
}
