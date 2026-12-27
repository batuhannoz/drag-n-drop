import SwiftUI

/// Small hands-on demos for the welcome flow. Each one is a toy copy of
/// a real feature: nothing here touches files, the clipboard or a model.
@MainActor private func tr(_ model: ShelfModel, _ english: String, _ turkish: String) -> String {
    model.language == .turkish ? turkish : english
}

/// Title, instruction, a stage to play on and a tick once it was tried.
struct OnboardingDemoPage<Stage: View>: View {
    let title: String
    let instruction: String
    let success: String
    let isDone: Bool
    @ViewBuilder let stage: () -> Stage

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
            Text(instruction)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            stage()
                .frame(width: 520, height: 300)
                .background(
                    LinearGradient(
                        colors: [Color(red: 0.28, green: 0.36, blue: 0.62), Color(red: 0.50, green: 0.38, blue: 0.60)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .environment(\.colorScheme, .dark)

            Label(success, systemImage: "checkmark.circle.fill")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.green)
                .opacity(isDone ? 1 : 0)
        }
        .padding(.top, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(RafAnimation.snappy, value: isDone)
    }
}

/// The black island hanging from the top of a demo stage.
private struct DemoIsland<Content: View>: View {
    let width: CGFloat
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(width: width, height: height, alignment: .top)
            .background(Color.black)
            .clipShape(
                UnevenRoundedRectangle(
                    bottomLeadingRadius: height > 60 ? 22 : 10, bottomTrailingRadius: height > 60 ? 22 : 10,
                    style: .continuous))
    }
}

// MARK: - 1. Open

struct OpenIslandDemo: View {
    @ObservedObject var model: ShelfModel
    @State private var isOpen = false
    @State private var didOpen = false

    var body: some View {
        OnboardingDemoPage(
            title: tr(model, "Raf lives in the notch", "Raf çentikte yaşar"),
            instruction: tr(
                model, "Move the pointer to the little notch below. Move away to close it.",
                "İmleci aşağıdaki küçük çentiğe götür. Uzaklaşınca kapanır."),
            success: tr(model, "That's it. ⌥Space works too.", "Bu kadar. ⌥Space de açar."),
            isDone: didOpen
        ) {
            ZStack(alignment: .top) {
                Color.clear
                DemoIsland(width: isOpen ? 340 : 140, height: isOpen ? 150 : 26) {
                    VStack(spacing: 10) {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 30))
                        Text(tr(model, "Drop files here", "Dosyaları buraya bırak"))
                            .font(.system(size: 13, weight: .medium))
                    }
                    .foregroundStyle(RafColor.secondaryLabel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .opacity(isOpen ? 1 : 0)
                }
                .onHover { hovering in
                    isOpen = hovering
                    if hovering { didOpen = true }
                }
                .animation(RafAnimation.snappy, value: isOpen)
            }
        }
    }
}

// MARK: - 2. Ring

struct DropRingDemo: View {
    @ObservedObject var model: ShelfModel
    @State private var chip = DropRingDemo.home
    @State private var isRingOpen = false
    @State private var selected: Int?
    @State private var result: String?
    @State private var dwell: Task<Void, Never>?

    private static let home = CGPoint(x: 90, y: 240)
    private static let center = CGPoint(x: 300, y: 140)
    private let actions: [DropRingAction] = [.toPNG, .toHEIC, .resizeHalf, .compressImage, .toPDF, .zip]

    var body: some View {
        OnboardingDemoPage(
            title: tr(model, "Hold a file, get actions", "Dosyayı tut, işlemleri gör"),
            instruction: tr(
                model, "Drag the photo to the circle, wait a moment, then release it on an action.",
                "Fotoğrafı daireye sürükle, bir an bekle, sonra bir işlemin üzerinde bırak."),
            success: result ?? " ",
            isDone: result != nil
        ) {
            ZStack {
                Color.clear
                if isRingOpen {
                    ring.position(Self.center).transition(.scale(scale: 0.8).combined(with: .opacity))
                } else {
                    Circle()
                        .strokeBorder(.white.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                        .frame(width: 96, height: 96)
                        .position(Self.center)
                }
                VStack(spacing: 4) {
                    Image(systemName: "photo.fill")
                        .font(.system(size: 28))
                    Text(tr(model, "Holiday.jpg", "Tatil.jpg"))
                        .font(.system(size: 10.5, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 10).fill(.black.opacity(0.55)))
                .position(chip)
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .named("ringStage"))
                        .onChanged { drag($0.location) }
                        .onEnded { _ in drop() })
            }
            .coordinateSpace(name: "ringStage")
            .animation(RafAnimation.snappy, value: isRingOpen)
        }
    }

    private var ring: some View {
        ZStack {
            Circle().fill(Color(white: 0.09).opacity(0.96)).frame(width: 250, height: 250)
            ForEach(actions.indices, id: \.self) { index in
                let angle = DropRingController.sliceMidAngle(index: index, count: actions.count)
                VStack(spacing: 3) {
                    Image(systemName: actions[index].symbol).font(.system(size: 17, weight: .medium))
                    Text(model.strings.dropRingTitle(actions[index])).font(.system(size: 9, weight: .medium))
                }
                .foregroundStyle(.white)
                .frame(width: 66, height: 50)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(selected == index ? Color.accentColor : Color.white.opacity(0.09)))
                .offset(x: cos(angle) * 86, y: -sin(angle) * 86)
            }
        }
    }

    private func drag(_ point: CGPoint) {
        chip = point
        if result != nil { result = nil }
        let dx = point.x - Self.center.x
        let dy = Self.center.y - point.y
        let distance = hypot(dx, dy)
        if isRingOpen {
            guard distance > 45 else { return selected = nil }
            let angle = atan2(dy, dx)
            selected = actions.indices.min { first, second in
                gap(angle, first) < gap(angle, second)
            }
        } else if distance < 50 {
            guard dwell == nil else { return }
            dwell = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                if !Task.isCancelled { isRingOpen = true }
            }
        } else {
            dwell?.cancel()
            dwell = nil
        }
    }

    private func gap(_ angle: Double, _ index: Int) -> Double {
        let difference = angle - DropRingController.sliceMidAngle(index: index, count: actions.count)
        return abs(atan2(sin(difference), cos(difference)))
    }

    private func drop() {
        dwell?.cancel()
        dwell = nil
        if isRingOpen {
            result =
                selected.map {
                    tr(model, "Done: ", "Tamam: ") + model.strings.dropRingTitle(actions[$0])
                        + tr(model, ". The original stays untouched.", ". Asıl dosya değişmez.")
                } ?? tr(model, "Added to the shelf.", "Rafa eklendi.")
        }
        isRingOpen = false
        selected = nil
        withAnimation(RafAnimation.snappy) { chip = Self.home }
    }
}

// MARK: - 3. Tabs

struct TabsDemo: View {
    @ObservedObject var model: ShelfModel
    @State private var tab = ShelfTab.files
    @State private var visited: Set<ShelfTab> = [.files]
    @State private var copied: String?
    @State private var note = ""
    @State private var question: String?

    var body: some View {
        OnboardingDemoPage(
            title: tr(model, "Four tabs, one island", "Dört sekme, tek ada"),
            instruction: tr(
                model, "Try each tab: copy a clip, jot a note, ask something.",
                "Her sekmeyi dene: bir kaydı kopyala, not yaz, bir şey sor."),
            success: tr(model, "You've seen all four.", "Dördünü de gördün."),
            isDone: visited.count == ShelfTab.allCases.count
        ) {
            ZStack(alignment: .top) {
                Color.clear
                DemoIsland(width: 420, height: 250) {
                    VStack(spacing: 10) {
                        ShelfTabBar(tabs: ShelfTab.allCases, selection: tab, strings: model.strings) {
                            tab = $0
                            visited.insert($0)
                        }
                        content
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                    .padding(14)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch tab {
        case .files:
            VStack(spacing: 6) {
                row("doc.richtext", tr(model, "Report.pdf", "Rapor.pdf"), nil)
                row("photo", tr(model, "Holiday.jpg", "Tatil.jpg"), nil)
                Text(tr(model, "Drag them out to Finder or any app.", "Finder'a ya da uygulamalara sürükle."))
                    .font(.system(size: 11))
                    .foregroundStyle(RafColor.secondaryLabel)
            }
        case .clipboard:
            VStack(spacing: 6) {
                ForEach(["https://swift.org", tr(model, "Meeting at 3 PM", "Toplantı 15:00")], id: \.self) { clip in
                    Button {
                        copied = clip
                    } label: {
                        row("text.alignleft", clip, copied == clip ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(RafPressButtonStyle(scale: 0.97))
                }
            }
        case .notes:
            TextField(tr(model, "Write a quick note…", "Kısa bir not yaz…"), text: $note, axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .lineLimit(5, reservesSpace: true)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(RafColor.quaternaryFill))
        case .chat:
            VStack(spacing: 8) {
                if let question {
                    bubble(question, mine: true)
                    bubble(
                        tr(
                            model, "This is a demo. Pick a real model in the Chat tab.",
                            "Bu bir demo. Gerçek modeli Sohbet sekmesinden seç."), mine: false)
                } else {
                    Button(tr(model, "Ask: what can you do?", "Sor: neler yapabilirsin?")) {
                        question = tr(model, "What can you do?", "Neler yapabilirsin?")
                    }
                }
                Text("Apple Intelligence · Claude Code · Ollama · LM Studio")
                    .font(.system(size: 11))
                    .foregroundStyle(RafColor.secondaryLabel)
            }
        }
    }

    private func row(_ symbol: String, _ title: String, _ accessory: String?) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).frame(width: 18)
            Text(title).font(.system(size: 12, weight: .medium))
            Spacer()
            if let accessory { Image(systemName: accessory) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(RafColor.quaternaryFill))
        .contentShape(Rectangle())
    }

    private func bubble(_ text: String, mine: Bool) -> some View {
        Text(text)
            .font(.system(size: 12))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 12).fill(mine ? Color.accentColor : RafColor.fill))
            .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
    }
}

// MARK: - 4. Cat

struct CatDemo: View {
    @ObservedObject var model: ShelfModel
    @State private var activity = IntelligenceWingActivity.none
    @State private var didFinish = false

    var body: some View {
        OnboardingDemoPage(
            title: tr(model, "A cat that works when your AI does", "Yapay zekân çalışırken çalışan kedi"),
            instruction: tr(
                model, "While a chat reply or a Claude Code session is running, the cat plays beside the notch.",
                "Sohbet yanıtı ya da Claude Code oturumu sürerken kedi çentiğin yanında oynar."),
            success: tr(model, "It celebrates when the work is done.", "İş bitince kutlar."),
            isDone: didFinish
        ) {
            ZStack(alignment: .top) {
                Color.clear
                DemoIsland(width: 320, height: 34) {
                    HStack {
                        if activity != .none {
                            IntelligenceCatIndicatorView(
                                activity: activity, facingRight: true,
                                fur: model.catFurColor, outfit: model.catOutfitPreference.resolvedOutfit()
                            )
                            .id("\(activity)")
                        }
                        Spacer()
                    }
                    .padding(.horizontal, 20)
                    .frame(height: 34)
                }
                .scaleEffect(1.5, anchor: .top)

                Button(
                    activity == .working
                        ? tr(model, "Finish the work", "İşi bitir")
                        : tr(model, "Start working", "Çalışmaya başlat")
                ) {
                    if activity == .working {
                        activity = .finished(succeeded: true)
                        didFinish = true
                    } else {
                        activity = .working
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .frame(maxHeight: .infinity)
            }
        }
    }
}
