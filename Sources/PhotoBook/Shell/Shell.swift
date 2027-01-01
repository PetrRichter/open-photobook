import BookCore
import SwiftUI

/// The window: the stage from edge to edge, and glass controls over it.
struct Shell: View {
    let model: BookModel, stage: Stage

    var body: some View {
        let intro = stage.intro
        ZStack {
            StageSurface(stage: stage).ignoresSafeArea()
            if model.years != nil, !model.isEmpty {
                ZStack {
                    stage.placement(for: stage.kind).overlay(stage: stage).ignoresSafeArea().modifier(GivesWay(stage: stage))
                    ToolsLayer(model: model, stage: stage)
                    VStack(spacing: 0) {
                        TopBar(model: model, stage: stage)
                        Spacer()
                        BottomBar(stage: stage).padding(.trailing, stage.inset)
                    }
                    .opacity(stage.isQuiet && stage.desk.panel == nil && !stage.shelf.isOpen ? 0 : 1).animation(.easeInOut(duration: stage.isQuiet ? 0.6 : 0.18), value: stage.isQuiet)
                    .animation(stage.barSpring, value: stage.inset)
                    .ignoresSafeArea()
                    PrintPanel(model: model, stage: stage).ignoresSafeArea()
                    // Out of the window with the intro, and a new one after each closing: closed quickly, the form for a new book was once left standing there.
                    if intro.scene == nil { Bookshelf(model: model, stage: stage).ignoresSafeArea().id(stage.shelf.sweeps).transition(.identity) }
                    PageWishPanel(model: model, stage: stage).ignoresSafeArea()
                    ShopPanel(stage: stage).ignoresSafeArea()
                    GuideLayer(stage: stage)
                }
                .opacity(intro.scene == nil ? 1 : 0).accessibilityHidden(intro.scene != nil)
                .transition(.opacity)
            } else if intro.scene == nil { Waiting(model: model) }
            if let scene = intro.scene { IntroView(scene: scene, stage: stage).ignoresSafeArea().transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(.easeOut(duration: 0.15)))) }
        }
        .animation(.smooth(duration: 0.4), value: model.years)
        .animation(.smooth(duration: 0.4), value: intro.scene)
        .onChange(of: Reading.shared.isLarge) { stage.grew() }
        .onChange(of: intro.scene, initial: true) { if intro.scene != nil { stage.view.strew() } }
        .task { await intro.start() }
        .task { await stage.shop.look() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.saveAgain()  // somebody may have made room on the disk meanwhile
            Task { if intro.scene != nil { await intro.lookAgain() } else { await stage.lookAgain() } }
        }
        // "Connect its disk" may be done without leaving the app.
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            Task { if intro.scene != nil { await intro.lookAgain() } else { await stage.lookAgain() } }
        }
        .shelfQuestions(model, stage.shelf)
        .pageQuestion(stage)
        .alert("Open Photobook", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {} message: { Text(model.problem ?? "") }
    }
}

private extension View {
    /// View > Go to Page: a number as it is printed on the pages.
    func pageQuestion(_ stage: Stage) -> some View {
        @Bindable var stage = stage
        return alert("Go to Page", isPresented: $stage.asksForPage) {
            TextField("Page Number", text: $stage.wantedPage)
            Button("Go") { if let number = Int(stage.wantedPage.trimmingCharacters(in: .whitespaces)) { (stage.tools as? Tools)?.go(toPage: number) } else { NSSound.beep() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            let year = stage.model.year, first = year.firstNumber
            Text("Pages \(first) to \(first + max(year.pages.count, 1) - 1)")
        }
    }
}

/// Before the first book is there. The first look at a large folder takes minutes, and says how far it is; Apple Photos does not tell how far.
private struct Waiting: View {
    let model: BookModel
    @State private var look: FolderPhotos.Look?
    @State private var isLong = false

    var body: some View {
        ProgressView().controlSize(.small)
            .overlay(alignment: .top) {
                if look != nil || isLong && model.access == true {
                    Group {
                        if let look, let all = look.all { Text("Looking at your folder… \(look.done) of \(all)") }
                        else if look != nil || model.photoFolder != nil { Text("Looking at your folder…") }
                        else { Text("Looking through your photos…") }
                    }
                        .font(.ui(size: 13)).monospacedDigit().foregroundStyle(.secondary).fixedSize().padding(.top, ui(34))
                }
            }
            .task {
                try? await Task.sleep(for: .seconds(1))
                isLong = true
                while !Task.isCancelled { look = model.looking; try? await Task.sleep(for: .milliseconds(250)) }
            }
    }
}

struct StageSurface: NSViewRepresentable {
    let stage: Stage
    func makeNSView(context: Context) -> StageView { stage.view }
    func updateNSView(_ view: StageView, context: Context) {}
}

/// Out of sight while a photo is looked at closely, which takes the whole window.
private struct GivesWay: ViewModifier {
    let stage: Stage
    func body(content: Content) -> some View {
        let isLooking = (stage.tools as? Tools)?.closer != nil
        content.opacity(isLooking ? 0 : 1).allowsHitTesting(!isLooking).animation(.easeInOut(duration: 0.18), value: isLooking)
    }
}

struct TopBar: View {
    static let height = 40.0
    let model: BookModel, stage: Stage
    /// How wide the way back, the title and all at the right are now, and Undo and Redo alone.
    @State private var backWidth = 0.0
    @State private var titleWidth = 0.0
    @State private var groupWidth = 0.0
    @State private var stepsWidth = 0.0
    /// How wide those two are with their names.
    @State private var namedWidth = 0.0

    /// The names under Undo and Redo go before the page numbers beside the title do. `rest` is what else stands in the bar, with the spaces between.
    static func hasRoomForNames(_ window: Double, title: Double, named: Double, rest: Double) -> Bool { title + named + rest <= window }
    private var hasNames: Bool {
        let edges = 90.0 + 18, spaces = 10.0 + 2  // between the title and the group, and a little for roundings
        let before: Double = stage.hasBack ? backWidth + 10 : 0, others: Double = groupWidth - stepsWidth
        return Self.hasRoomForNames(Double(stage.windowSize.width), title: titleWidth, named: namedWidth, rest: edges + spaces + before + others)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            if stage.hasBack {
                Button { stage.back() } label: { Label("Back", systemImage: "chevron.left").font(.ui(size: 13, weight: .semibold)).padding(.leading, ui(11)).padding(.trailing, ui(14)).frame(height: ui(TopBar.height)).contentShape(.capsule) }
                    .buttonStyle(.plain).pointed(Capsule()).glassEffect(.regular.interactive(), in: .capsule).help("Back").fixedSize()
                    .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { backWidth = $0 }
            }
            if !stage.hasBack {
                Button { stage.shelf.toggle() } label: { title.contentShape(.capsule) }
                    .buttonStyle(.plain).pointed(Capsule()).disabled(!model.canChange).help(model.fills.isEmpty ? Text("Your books, and new ones") : Self.later)
                    .accessibilityLabel("Your Books").accessibilityValue(model.year.title).accessibilityHint(model.fills.isEmpty ? Text(verbatim: "") : Self.later)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else { title.frame(maxWidth: .infinity, alignment: .leading) }  // no `Spacer`: with the spaces around it, the page numbers went while there was room for them
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if model.isUnsaved { GlassButton("Not Saved", "exclamationmark.triangle", hint: Text("Your last change is not saved. Click to try again."), sign: .orange) { _ = model.saveAll() } }
                    // While pages are being made they may have to wait, but they do not go away.
                    if model.hasUndo || model.hasRedo {
                        // The names are the first to go: a bar wider than the window would push everything in it aside.
                        ViewThatFits(in: .horizontal) { if hasNames { steps(named: true) }; steps(named: false) }
                        .buttonStyle(.plain).padding(.horizontal, ui(3)).glassEffect(.regular.interactive(), in: .capsule)
                        .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { stepsWidth = $0 }
                        .onDisappear { stepsWidth = 0 }
                    }
                    // For the whole book, so it stands there only while the whole book is in sight.
                    if stage.kind == .canvas, stage.isHome {
                        if model.fills.count > 1 { GlassButton("Stop Making Pages", "xmark", word: "Cancel") { model.cancelFills() } }
                        // One step at a time: the guide has just asked for the pages of one month.
                        else if model.fills.isEmpty, stage.guide.step != .pages, model.empty.count > 1 { GlassButton("Make All Pages", "sparkles", word: "All Pages") { model.fillEmpty() } }
                    }
                    // Before the first page is the best moment: later all pages are laid out anew.
                    if model.year.pages.isEmpty, model.fills.isEmpty, !model.year.unreadable.contains(.cover) { GlassButton("Size and Printer", "ruler", word: "Size") { stage.desk.toggleSizes() } }
                    if !model.year.pages.isEmpty, let tools = stage.tools as? Tools { GlassButton("Looks", "paintpalette") { tools.showLooks() } }
                    // Nothing at all without them, or the space before it would stay.
                    if !model.year.pages.isEmpty || !model.year.unreadable.isEmpty {
                        HStack(spacing: 8) {
                            PrintCheckButton(model: model, stage: stage)
                            if !model.year.pages.isEmpty { PrintButton(model: model, stage: stage) }
                        }
                        .guideMark(.save, stage)
                    }
                }
                .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { groupWidth = $0 }
            }
            .layoutPriority(1)
        }
        .background { measured }
        .padding(.leading, 90).padding(.trailing, 18).padding(.top, 10)
        .animation(stage.reduceMotion ? nil : .smooth(duration: 0.3), value: model.hasUndo)
        .animation(stage.reduceMotion ? nil : .smooth(duration: 0.3), value: model.hasRedo)
    }

    /// Why the bookshelf and Save are off while pages are being made.
    static let later = Text("Pages are being made. This is possible again afterwards.")

    /// The title with its page numbers, and Undo and Redo with their names, whole and never seen: only to know how wide they are.
    private var measured: some View {
        ZStack {
            words(stage.whereabouts.short).padding(.horizontal, ui(14)).fixedSize().onGeometryChange(for: Double.self) { Double($0.size.width) } action: { titleWidth = $0 }
            HStack(spacing: 0) {
                if model.hasUndo || model.hasRedo { step("Undo", "arrow.uturn.backward", true) }
                if model.hasRedo { step("Redo", "arrow.uturn.forward", true) }
            }
            .padding(.horizontal, ui(3)).fixedSize().onGeometryChange(for: Double.self) { Double($0.size.width) } action: { namedWidth = $0 }
        }
        .hidden()
    }

    private func steps(named: Bool) -> some View {
        HStack(spacing: 0) {
            Button { model.undo() } label: { step("Undo", "arrow.uturn.backward", named) }.pointed(Capsule()).opacity(model.canUndo ? 1 : 0.4).disabled(!model.canUndo).accessibilityLabel("Undo").help("Undo")
            if model.hasRedo { Button { model.redo() } label: { step("Redo", "arrow.uturn.forward", named) }.pointed(Capsule()).opacity(model.canRedo ? 1 : 0.4).disabled(!model.canRedo).accessibilityLabel("Redo").help("Redo") }
        }
    }
    private func step(_ name: LocalizedStringResource, _ icon: String, _ named: Bool) -> some View {
        Group { if named { NamedIcon(name, icon) } else { Image(systemName: icon).font(.ui(size: 13, weight: .medium)).frame(width: ui(32)) } }.frame(height: ui(Self.height)).contentShape(.rect)
    }

    /// Changes at once: animating glass costs 5 to 10 ms a frame, and this changes in the middle of flights.
    private var title: some View {
        let now = stage.whereabouts
        // The trip's name is there whole or not at all, and so are the page numbers.
        return ViewThatFits(in: .horizontal) {
            words(now.detail)
            if now.short != now.detail { words(now.short) }
            if !now.short.isEmpty { words("") }
        }
        .padding(.horizontal, ui(14)).frame(height: ui(Self.height))
        .glassEffect(.regular, in: .capsule)
        // VoiceOver says the trip's name also where there is no room for it.
        .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: now.detail.isEmpty ? now.title : now.title + ", " + now.detail)).accessibilityAddTraits(.isHeader)
    }
    private func words(_ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if !stage.hasBack { Image(systemName: "books.vertical").font(.ui(size: 14, weight: .semibold)).foregroundStyle(.secondary).accessibilityHidden(true) }
            Text(stage.whereabouts.title).font(.ui(size: 20, weight: .bold)).monospacedDigit().lineLimit(1).truncationMode(.middle).frame(maxWidth: 420).fixedSize(horizontal: true, vertical: false).layoutPriority(1)
            if !detail.isEmpty { Text(detail).font(.ui(size: 13, weight: .medium)).foregroundStyle(.secondary).lineLimit(1) }
            if !stage.hasBack { Image(systemName: "chevron.down").font(.ui(size: 9, weight: .bold)).foregroundStyle(.secondary).baselineOffset(2).accessibilityHidden(true) }
        }
    }
}

struct GlassButton: View {
    let name: LocalizedStringResource, icon: String, word: LocalizedStringResource?, hint: Text?, sign: Color?, action: () -> Void
    /// `word` stands under the symbol where the whole name is too long for it. `hint` says more than the name, for example why the button is off, and `sign` is the colour of a symbol that is a warning.
    init(_ name: LocalizedStringResource, _ icon: String, word: LocalizedStringResource? = nil, hint: Text? = nil, sign: Color? = nil, action: @escaping () -> Void) {
        self.name = name; self.icon = icon; self.word = word; self.hint = hint; self.sign = sign; self.action = action
    }
    var body: some View {
        Button(action: action) { NamedIcon(word ?? name, icon, sign: sign).padding(.horizontal, ui(3)).frame(height: ui(TopBar.height)).contentShape(.capsule) }
            .buttonStyle(.plain).pointed(Capsule()).glassEffect(.regular.interactive(), in: .capsule).accessibilityLabel(Text(name)).accessibilityHint(hint ?? Text(verbatim: "")).help(hint ?? Text(name))
    }
}

struct Ring: View {
    let part: Double
    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.15), lineWidth: 2.5)
            Circle().trim(from: 0, to: max(part, 0.02)).stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .animation(.linear(duration: 0.2), value: part)
        .accessibilityElement().accessibilityLabel("Progress").accessibilityValue(part.formatted(.percent.precision(.fractionLength(0))))
    }
}

struct BottomBar: View {
    let stage: Stage

    var body: some View {
        VStack(spacing: 10) {
            stage.placement(for: stage.kind).shelf(stage: stage).modifier(GivesWay(stage: stage)).transition(.opacity)
            GlassEffectContainer(spacing: 10) {
                HStack(spacing: 10) {
                    ViewSwitch(stage: stage)
                    stage.placement(for: stage.kind).controls(stage: stage)
                        .transition(stage.reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                }
                .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { stage.barWidth = $0 }
            }
        }
        // Over the bar, always at the same place, so that the words change under a pointer that goes along it.
        .overlay(alignment: .top) {
            // Above the guide's card, if that stands over the bar, for it would hide the words.
            let above: Double = max(ui(46), stage.guide.overTheBar - 20) + 10
            let width = Notice.width(bar: stage.barWidth, room: stage.roomWidth, isBesideCard: stage.guide.isInSight && stage.guide.overTheBar == 0)
            if let words = stage.notice, stage.guide.notice == nil { Notice(words: words).frame(width: width).padding(.bottom, above).frame(height: 0, alignment: .bottom).frame(maxHeight: .infinity, alignment: .bottom).transition(.opacity) }
            else if let view = stage.pointedView, !stage.guide.isOn { ViewWords(kind: view).padding(.bottom, ui(46) + 10).frame(height: 0, alignment: .bottom).frame(maxHeight: .infinity, alignment: .bottom).transition(.opacity) }
        }
        .padding(.bottom, 20)
        .animation(stage.reduceMotion ? nil : .smooth(duration: 0.35), value: stage.kind)
        .animation(.easeOut(duration: 0.12), value: stage.pointedView == nil)
        .animation(.easeOut(duration: 0.2), value: stage.notice)
    }
}

/// `Stage.notice`, as wide as its words, on one line where there is room.
struct Notice: View {
    let words: String
    /// The most it may take: more than a short bar below it, but clear of the small map at the right, and of the guide's card where that stands beside the bar.
    static func width(bar: Double, room: Double, isBesideCard: Bool) -> Double {
        isBesideCard ? bar : max(bar, min(ui(520), room - 2 * ui(196)))
    }
    var body: some View {
        Text(words).font(.ui(size: 14, weight: .medium)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, ui(16)).padding(.vertical, ui(10))
            .background { RoundedRectangle(cornerRadius: ui(19)).fill(.background.opacity(0.88)) }
            .background { Color.clear.glassEffect(.regular, in: .rect(cornerRadius: ui(19))) }
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// What a view is for, while the pointer is on its button.
private struct ViewWords: View {
    let kind: ViewKind
    var body: some View {
        HStack(spacing: ui(9)) {
            Text(kind.name).fontWeight(.bold)
            Text(kind.words)
            Text("⌘\(kind.rawValue + 1)").foregroundStyle(.secondary)
        }
        .font(.ui(size: 14)).lineLimit(1).fixedSize().padding(.horizontal, ui(16)).frame(height: ui(38))
        // The strip of pages may lie under it.
        .background { Capsule().fill(.background.opacity(0.88)) }
        .background { Color.clear.glassEffect(.regular, in: .capsule) }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ViewSwitch: View {
    let stage: Stage
    @Namespace private var space
    /// How far the four names reach to each side of the middle.
    static func reach(_ width: Double) -> Double { ui(width < ui(800) ? 120 : 172) }

    var body: some View {
        let isTight = stage.roomWidth < ui(800)
        HStack(spacing: 2) {
            ForEach(ViewKind.allCases) { kind in
                let isOn = stage.kind == kind
                Button { stage.pointedView = nil; stage.show(kind) } label: {
                    HStack(spacing: ui(6)) { if !isTight { Image(systemName: kind.icon) }; Text(kind.name) }.fixedSize()
                        .font(.ui(size: 13, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary)
                        .padding(.horizontal, ui(isTight ? 11 : 15)).frame(height: ui(36)).contentShape(.capsule)
                        .background { if isOn { Ground(Capsule(), 0.09).matchedGeometryEffect(id: "on", in: space) } }
                }
                .buttonStyle(.plain).pointed(Capsule(), unless: isOn).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityHint(kind.words)
                .onHover { if $0 { stage.pointedView = kind } else if stage.pointedView == kind { stage.pointedView = nil } }.guideMark(.view(kind), stage)
            }
        }
        .padding(5).glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityElement(children: .contain).accessibilityLabel("View")
    }
}

/// Beside the name of a month without pages; while they are being made it shows how far they are, and cancels.
struct MakePages: View {
    let model: BookModel, month: Int, isSmall: Bool
    /// One word instead of two, where all of them have little room.
    var isShort = false
    /// Where no name stands next to it.
    var saysMonth = false
    @State private var isPointed = false

    var body: some View {
        let fill = model.fills[month]
        Button { if fill == nil { model.fill(month) } else { model.cancelFill(month) } } label: {
            HStack(spacing: 5) {
                if let fill {
                    Ring(part: fill.progress).frame(width: 12, height: 12)
                    if !isSmall, !isShort { Text(fill.text).monospacedDigit() }
                    if !isSmall { Image(systemName: "xmark").font(.ui(size: 9, weight: .bold)).foregroundStyle(.secondary) }
                } else {
                    Image(systemName: "sparkles")
                    if isShort { Text("Pages") } else if !isSmall { Text(saysMonth ? "Make Pages for \(model.year.name(month))" : "Make Pages") }
                }
            }
            .font(.ui(size: 12, weight: .semibold)).padding(.horizontal, isSmall ? 6 : 9).frame(height: ui(22))
            .background { Capsule().fill(.primary.opacity(isPointed ? 0.12 : 0)) }.contentShape(.capsule)
        }
        .buttonStyle(.plain).foregroundStyle(isPointed || fill != nil ? .primary : .secondary).fixedSize().onHover { isPointed = $0 }
        .accessibilityLabel(fill == nil ? "Make Pages for \(model.year.name(month))" : "Stop making pages for \(model.year.name(month))").accessibilityValue(fill?.text ?? "").help(fill == nil ? "Make Pages for \(model.year.name(month))" : "Stop")
    }
}

/// Beside the name of a month that has pages, when photos came after they were made.
struct NewPhotos: View {
    let model: BookModel, month: Int, isSmall: Bool
    var isShort = false
    @State private var isPointed = false

    var body: some View {
        let count = model.late[month]?.count ?? 0
        Menu {
            Button("Make Pages for Them") { model.fillLate(month) }.disabled(!model.canFill(month))
            Button("Leave Them in the Tray") { model.leaveLate(month) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "photo.badge.plus")
                if isShort { Text(verbatim: "\(count)") } else if !isSmall { Text("\(count) new photos") }
            }
            .monospacedDigit().font(.ui(size: 12, weight: .semibold)).padding(.horizontal, isSmall ? 6 : 9).frame(height: ui(22))
            .background { Capsule().fill(.primary.opacity(isPointed ? 0.12 : 0)) }.contentShape(.capsule)
        }
        .menuStyle(.button).menuIndicator(.hidden).buttonStyle(.plain).foregroundStyle(.tint).fixedSize().onHover { isPointed = $0 }
        .accessibilityLabel("\(count) new photos").accessibilityValue(model.year.name(month)).help("\(count) new photos")
    }
}

extension ViewKind {
    var icon: String { ["square.grid.3x3", "rectangle.grid.1x2", "rectangle.split.2x1", "book"][rawValue] }
}
