import AppKit
import BookCore
import SwiftUI

/// The side bar at the right edge: four symbols, out of which photos, layouts, texts and looks unfold. The symbols stay where they are.
struct Rail: View {
    static let edge = 12.0
    /// As wide as the longest word under a symbol with its ground, "Disposition" in French, and a little air at both sides.
    static var width: Double { ui(76) }
    static var content: Double { ui(264) }
    /// What a part of the side bar has between its edges.
    static var inner: Double { content - 24 }
    /// What a scroll bar takes that always shows, as with a mouse. The others float, and take nothing.
    static var scroller: Double { ScrollBars.shared.takeRoom ? Double(NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)) : 0 }
    /// What the folded bar needs beside the book.
    static var room: Double { width + edge }
    /// The spring of the stage while it makes room (`StageView.springs[4]`), so that bar and book move as one.
    static let spring = Animation.spring(response: 2 * .pi / 12, dampingFraction: 0.9)
    /// What the folded bar leaves of a window this wide, with some air.
    static func free(of width: Double, _ kind: ViewKind) -> Double { width - Self.width - trailing(kind) - 8 }
    /// Flow has its map of the year at the edge.
    static func trailing(_ kind: ViewKind) -> Double { kind == .flow ? edge + RailMapView.width + 8 : edge }
    static func openRoom(in stage: Stage) -> Double { width + content + trailing(stage.kind) + 6 }

    /// How much higher than the middle the folded bar stands, so that it does not lie on Canvas's small map: with larger text in a low window. Nothing where there is room.
    static func lift(in window: CGSize) -> Double {
        let top: Double = max(60, ui(TopBar.height) + 20), bottom: Double = window.height - 20, high: Double = min(ui(270), bottom - top)
        let map: Double = bottom - CanvasPlacement.mapSize(window).height - 18, end: Double = (top + bottom + high) / 2
        return clamp(end + 8 - map, 0, max((bottom - top - high) / 2, 0))
    }

    let tools: Tools

    var body: some View {
        let stage = tools.stage, open = tools.open, isTight = stage.roomWidth < 720
        // For the map's place, also where a longer bar at the bottom hides it just now: the bar would jump from page to page.
        let isOverMap = open == nil && stage.kind == .canvas && CanvasPlacement.showsMap(stage.windowSize, hasRest: false)
        let below: Double = open != nil && isTight ? 84 : isOverMap ? 20 + 2 * Self.lift(in: stage.windowSize) : 20
        HStack(spacing: 0) {
            if let open {
                // It is as wide as ever from the start, and comes into sight behind the symbols.
                content(open).padding(12).frame(width: Self.content).frame(maxHeight: .infinity).frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
                    .clipShape(Rectangle().inset(by: -max(Self.scroller - 12, 0)))  // a scroll bar reaches over the free strip, see `besideItsBar`
                    .transition(.opacity)
            }
            // As one: else the symbol that was clicked is drawn anew where it will be in the end, while the bar still grows.
            symbols(open).frame(width: Self.width).geometryGroup()
        }
        .frame(width: open == nil ? Self.width : Self.width + Self.content, alignment: .trailing)
        .frame(maxHeight: open == nil ? ui(270) : .infinity).clipShape(.rect(cornerRadius: 26))
        .glassEffect(.regular, in: .rect(cornerRadius: 26))
        .accessibilityElement(children: .contain).accessibilityLabel("Side Bar").guideMark(.sideBar, stage)
        .padding(.top, max(60, ui(TopBar.height) + 20)).padding(.bottom, below).padding(.trailing, Self.trailing(stage.kind))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    }

    @ViewBuilder private func content(_ tab: Tools.Tab) -> some View {
        VStack(spacing: 12) {
            HStack {
                Text(tools.name(of: tab)).font(.ui(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                if tab == .colours || tab == .text && tools.part != .notes && tools.side == nil { ScopeMenu(tools: tools) }
            }
            .padding(.leading, 4).frame(height: ui(24))
            switch tab {
            case .photos: PhotosTab(tools: tools)
            case .layouts: LayoutsTab(tools: tools)
            case .text: TextTab(tools: tools)
            case .colours: ColoursTab(tools: tools)
            }
        }
        .id(tab).transition(.opacity)
    }

    private func symbols(_ open: Tools.Tab?) -> some View {
        VStack(spacing: ui(6)) {
            ForEach(Tools.Tab.allCases, id: \.self) { tab in ToolButton(tools.name(of: tab), tab.icon, word: tools.name(of: tab), isOn: tab == open) { tools.show(tab) }.guideMark(.tab(tab), tools.stage) }
            Divider().frame(width: 28).padding(.vertical, 2)
            PageMenu(tools: tools)
        }
    }
}

/// Whether scroll bars always show and take room. macOS says so by itself only at the start, a moment late, and when a mouse is plugged in or the setting changes.
@MainActor @Observable final class ScrollBars {
    static let shared = ScrollBars()
    private(set) var takeRoom = NSScroller.preferredScrollerStyle == .legacy
    private init() {
        NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { ScrollBars.shared.look() }
        }
    }
    func look() {
        let now = NSScroller.preferredScrollerStyle == .legacy
        if now != takeRoom { takeRoom = now }
    }
}

extension Stage {
    /// `Rail.spring`, or none for whoever asked for less motion: the book is at its place at once then, and so is the bar.
    var barSpring: Animation? { reduceMotion ? nil : Rail.spring }
}

extension Tools.Tab {
    var icon: String { switch self { case .photos: "photo.on.rectangle.angled"; case .layouts: "rectangle.3.group"; case .text: "textformat"; case .colours: "paintpalette" } }
}
extension Tools {
    func name(of tab: Tab) -> LocalizedStringResource { switch tab { case .photos: "Photos"; case .layouts: isAtCover ? "Design" : "Layouts"; case .text: "Text"; case .colours: "Looks" } }
}

/// What can be done with the page itself, or the cover.
private struct PageMenu: View {
    let tools: Tools
    var body: some View {
        if tools.isAtCover {
            ToolButton("Spine and Back", "rectangle.split.3x1", word: "Spine", isOn: tools.isCoverOpen) { tools.openCover(!tools.isCoverOpen) }
        } else {
            Menu {
                Button("Add Note", systemImage: tools.hasLockedWords ? "lock.fill" : "note.text") { tools.atHand { tools.addNote() } }
                Button("Add Empty Page", systemImage: "plus") { tools.atHand { tools.addPage() } }.disabled(tools.isBeingMade(tools.pageAtHand))
                Button("Move Back", systemImage: "arrow.left") { tools.atHand { tools.movePage(-1) } }.disabled(!tools.canMovePage(-1))
                Button("Move Forward", systemImage: "arrow.right") { tools.atHand { tools.movePage(1) } }.disabled(!tools.canMovePage(1))
                Button("Remove Page", systemImage: "trash") { tools.atHand { tools.removePage() } }.disabled(!tools.canRemove(tools.pageAtHand))
                DoublePageMenu(tools: tools)
                if let month = tools.stage.page(tools.pageAtHand)?.month {
                    Divider()
                    Button("Make Pages for \(tools.model.year.name(month)) Again", systemImage: "sparkles") { tools.makePages(of: month) }.disabled(!tools.model.canFill(month))
                    Button("Bring Back the Pages from Before", systemImage: "clock.arrow.circlepath") { tools.model.bringBackPrevious(month) }.disabled(tools.model.isFilling(month) || !tools.model.hasPrevious(month))
                }
                Divider()
                Toggle("Page Numbers in the Whole Book", isOn: Bindable(tools).hasPageNumbers).disabled(!tools.canHavePageNumbers)
            } label: { NamedIcon("Page", "ellipsis").frame(height: ui(40)).contentShape(.rect) }
                .menuStyle(.button).buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: ui(12))).menuIndicator(.hidden).disabled(tools.pageAtHand == nil).help("Page").accessibilityLabel("Page")
        }
    }
}

/// The same for both pages that lie open together.
private struct DoublePageMenu: View {
    let tools: Tools
    var body: some View {
        let spread = tools.openSpread, isFree = tools.canChangeSpread(spread)
        Menu("Double Page", systemImage: "rectangle.split.2x1") {
            Button("Add Empty Double Page", systemImage: "plus") { tools.addSpread(after: spread) }.disabled(!isFree)
            Button("Move Back", systemImage: "arrow.left") { tools.moveSpread(spread, -1) }.disabled(!tools.canMoveSpread(spread, -1))
            Button("Move Forward", systemImage: "arrow.right") { tools.moveSpread(spread, 1) }.disabled(!tools.canMoveSpread(spread, 1))
            Button("Remove Double Page", systemImage: "trash") { tools.removeSpread(spread) }.disabled(!isFree)
        }
    }
}

/// What a look, a border or a font is chosen for.
private struct ScopeMenu: View {
    let tools: Tools
    var body: some View {
        let isCover = tools.side != nil, name: LocalizedStringKey = switch tools.scope { case .book: "Book"; case .page: isCover ? "Cover" : "Page"; case .month: isCover ? "Cover" : tools.model.year.own != nil ? "Chapter" : "Month" }
        Menu {
            if isCover { Button("The Cover") { tools.scope = .page } } else {
                Button("This Page") { tools.scope = .page }
                if let month = tools.month { Button("All of \(tools.model.year.name(month))") { tools.scope = .month } }
            }
            Button("Whole Book") { tools.scope = .book }
        } label: {
            HStack(spacing: 4) { Text(name); Image(systemName: "chevron.down").font(.ui(size: 8, weight: .bold)) }.font(.ui(size: 12, weight: .semibold))
                .padding(.horizontal, ui(10)).frame(height: ui(24)).background { Capsule().fill(.primary.opacity(0.07)) }.contentShape(.capsule)
        }
        .menuStyle(.button).buttonStyle(.plain).pointed(Capsule()).menuIndicator(.hidden).fixedSize().accessibilityLabel("Applies to").accessibilityValue(Text(name))
    }
}

struct Missing: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.ui(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: .infinity) }
}

extension View {
    /// What a list in the side bar holds: as wide as the controls above it, also when a scroll bar takes room. It goes with `besideItsBar`.
    func asWideAsTheRest() -> some View { frame(width: Rail.inner).frame(maxWidth: .infinity, alignment: .leading) }
    /// The same inside a scroll view. That lays its content out before it knows of its bar, then centres what has become too wide, 8 points
    /// too far left, until something changes: so the content is put back to the edge, wherever it was laid.
    func wideInItsList() -> some View { asWideAsTheRest().visualEffect { content, place in content.offset(x: -place.frame(in: .scrollView).minX) } }
    /// A list in the side bar, whose scroll bar stands in the free strip at its right.
    func besideItsBar() -> some View { padding(.trailing, -Rail.scroller) }
}

@MainActor private var usualSide: Double { ui(104) }

/// Small pages in two columns, each with the real photos and words of the page it is for.
private struct PageGrid<Content: View>: View {
    static var side: Double { usualSide }
    /// For what grows under the pointer: a list cuts off what reaches over its edge.
    static var air: Double { 5 }
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView { LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.side + 10), spacing: 4, alignment: .top), count: 2), spacing: 6) { content }.padding(Self.air).wideInItsList() }
            .scrollEdgeEffectStyle(.soft, for: .all).frame(maxHeight: .infinity).besideItsBar()
    }
}

/// How the photos lie on the page, and the white around them; for the cover its design.
struct LayoutsTab: View {
    let tools: Tools
    var body: some View {
        switch tools.side {
        case .front?:
            CoverPlaces(tools: tools)
            PageGrid { ForEach(Cover.Design.allCases, id: \.self) { design in
                ChoiceButton(tools: tools, choice: .design(design), name: design.name, corner: 4) { if let cover = tools.outcome(.design(design)).cover { SmallPage(tools, cover, usualSide) } }
            } }
        case .back? where tools.model.year.cover.back == nil: Missing("Click a photo under Photos to put it on the back.")
        case .some: Missing("The design is chosen on the front.")
        case nil:
            if let page = tools.page {
                // The right page of a photo across both is empty, and a border has nothing to go around.
                if !tools.isAcross || !page.placed.isEmpty { HowMany(tools: tools, now: page.placed.count) }
                if !tools.isAcross { borders(page) }
                if tools.isAcross || !page.placed.isEmpty { AcrossSwitch(tools: tools) }
                if tools.isAcross, page.placed.isEmpty { Missing("A photo lies across both pages.") } else if page.placed.isEmpty { Missing("Put photos on this page, and their layouts are here.") } else {
                    let templates = LayoutTemplate.all(for: page.placed.count)
                    GeometryReader { room in
                        // "Automatic" and one layout are a single row: nothing follows that has to be seen.
                        let side = templates.count < 2 ? usualSide : Self.side(in: room.size.height, tall: tools.model.year.tall, usual: usualSide, line: ui(14))
                        layouts(templates, page, side)
                    }
                }
            } else { Missing("Click a page.") }
        }
    }
    /// How wide the small pages are. In a low window a little smaller, so that the second row shows its upper edge: else nobody would know that more layouts follow.
    static func side(in height: Double, tall: Double, usual: Double, line: Double) -> Double {
        // Over the second row: the air of the grid, the first page with its ring and its name, the space between the rows and the ring again.
        let rest: Double = height - (5 + 8 + 2 + line + 6 + 4), fitting: Double = (rest - 14) / tall
        return rest - usual * tall >= 12 || fitting < 88 ? usual : min(fitting.rounded(.down), usual)
    }
    private func layouts(_ templates: [LayoutTemplate], _ page: Page, _ side: Double) -> some View {
        PageGrid {
            VStack(spacing: 2) {
                choice(.layout(nil), String(localized: "Automatic"), page, side, help: String(localized: "The app arranges the photos, in the order they were taken."))
                // Not on the page, where its title stands.
                HStack(spacing: 4) {
                    Image(systemName: "sparkles").font(.ui(size: 10, weight: .bold)).foregroundStyle(.tint)
                    Text("Automatic").font(.ui(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)
            }
            ForEach(Array(templates.enumerated()), id: \.element.id) { i, template in choice(.layout(template), String(localized: "Layout \(i + 1)"), page, side).accessibilityValue(template.words) }
        }
    }
    private func choice(_ choice: Choice, _ name: String, _ page: Page, _ side: Double, help: String? = nil) -> some View {
        ChoiceButton(tools: tools, choice: choice, name: name, corner: 4, help: help) { SmallPage(tools, tools.outcome(choice).pages.first { $0.id == page.id } ?? page, side) }
    }
    /// The border, and what it is chosen for: that is asked for nothing else here.
    private func borders(_ page: Page) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Border").font(.ui(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 4)
                Spacer(minLength: 0)
                ScopeMenu(tools: tools)
            }
            HStack(spacing: 4) { ForEach(Page.Border.allCases, id: \.self) { border($0) } }.padding(3).background { Capsule().fill(.primary.opacity(0.05)) }
            if page.leavesPaperFree { Text("Automatic keeps the photos whole. A layout below fills the page to its edges.").font(.ui(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func border(_ border: Page.Border) -> some View {
        let choice = Choice.border(border), isOn = tools.isChosen(choice)
        return Button { tools.keep(choice) } label: {
            Text(border.word).font(.ui(size: 12, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary)
                .frame(maxWidth: .infinity).frame(height: ui(26)).background { if isOn { Ground(Capsule(), 0.1) } }.contentShape(.capsule)
        }
        .buttonStyle(.plain).onHover { tools.hover(choice, $0) }.help(border.name).accessibilityLabel(border.name).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

extension Page {
    /// Without a border, an automatic page still shows more than a hair of paper beside its photos, because it crops none of them.
    var leavesPaperFree: Bool {
        guard border == .none, template == nil, !placed.isEmpty, !needsLayout else { return false }
        let area = photoArea, slots = placed.map(\.slot), hair = 1.0
        let left = slots.map(\.x).min()! - max(area.x, 0), right = min(area.x + area.width, PageSize.trim) - slots.map { $0.x + $0.width }.max()!
        let top = slots.map(\.y).min()! - max(area.y, 0), bottom = min(area.y + area.height, tall) - slots.map { $0.y + $0.height }.max()!
        let hasCaptions = placed.contains { $0.caption != nil }  // they need paper under the photos
        return left > hair || right > hair || top > hair || bottom > hair && !hasCaptions
    }
}

/// One photo over the left and the right page. It shows itself while the pointer is on the switch.
private struct AcrossSwitch: View {
    let tools: Tools
    var body: some View {
        let isOn = tools.isAcross, isPossible = tools.canLayAcross
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(get: { isOn }, set: { tools.keep(.across($0)) })) {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.split.2x1").font(.ui(size: 13)).foregroundStyle(.secondary)
                    Text("Across Both Pages").font(.ui(size: 13)).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.ui(size: 15)).foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                }
                .padding(.horizontal, 11).padding(.vertical, 8).background { RoundedRectangle(cornerRadius: 11).fill(.primary.opacity(0.06)) }.contentShape(.rect)
            }
            .toggleStyle(.button).buttonStyle(.plain).disabled(!isPossible).opacity(isPossible ? 1 : 0.5).onHover { if isPossible || !$0 { tools.hover(.across(!isOn), $0) } }
            .help("The photo fills the left and the right page. The others go to the tray. Title and text wait until it is on one page again.").accessibilityLabel("Across Both Pages")
            if !isPossible { Text("Select the photo for it first.").font(.ui(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// How many photos the page has: every number shows itself on the page while the pointer is on it.
private struct HowMany: View {
    let tools: Tools, now: Int

    var body: some View {
        let most = now + tools.free.count, last = max(9, now)
        VStack(alignment: .leading, spacing: 6) {
            Text("Photos on This Page").font(.ui(size: 12, weight: .semibold)).foregroundStyle(.secondary).padding(.leading, 4)
            HStack(spacing: 0) { ForEach(1...last, id: \.self) { number($0, isThere: $0 <= most) } }
                .padding(3).background { Capsule().fill(.primary.opacity(0.05)) }
            if most < last { Text(most == now ? "No other photos are left here. Add some from Photos." : "Photos still left here: \(most - now). Add others from Photos.").font(.ui(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityLabel("Photos on This Page")
    }
    private func number(_ count: Int, isThere: Bool) -> some View {
        let choice = Choice.count(count), isOn = count == now, isTried = tools.tried == choice
        return Button { tools.keep(choice) } label: {
            Text("\(count)").font(.ui(size: 13, weight: isOn ? .bold : .medium)).monospacedDigit().foregroundStyle(isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                .frame(maxWidth: .infinity).frame(height: ui(26))
                .background { if isOn { Capsule().fill(.tint) } else if isTried { Capsule().fill(.primary.opacity(0.1)) } }.contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { if isThere, !isOn || !$0 { tools.hover(choice, $0) } }.disabled(!isThere).opacity(isThere ? 1 : 0.3)
        .help("Photos on this page: \(count)").accessibilityLabel("Photos on this page: \(count)").accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Paper, ink and fonts, shown on the page itself.
struct ColoursTab: View {
    let tools: Tools
    var body: some View { GeometryReader { list(side: side(in: $0.size.height)) } }

    /// In the smallest window a little smaller, if all looks fit with their names then: the last name would lie just under the edge.
    private func side(in height: Double) -> Double {
        let isPage = tools.side != nil || tools.stage.focused.page != nil, rows = Double((Look.allCases.count + 1) / 2)
        // Under each its name; around it the ring of the chosen one, and the air of the grid.
        // The 88 is how small a picture of a page may be, which larger text does not change.
        let fitting: Double = (height - 22 - rows * (10 + ui(14))) / rows / (isPage ? tools.model.year.tall : 1)
        return fitting < 88 ? usualSide : min(fitting.rounded(.down), usualSide)
    }
    private func list(side: Double) -> some View {
        PageGrid { ForEach(Look.allCases, id: \.self) { look in
            let tried = tools.outcome(.look(look), quickly: true)
            VStack(spacing: 2) {
                ChoiceButton(tools: tools, choice: .look(look), name: look.name, corner: 4) {
                    if tools.side == nil, let page = tried.pages.first(where: { $0.id == tools.stage.focused.page }).flatMap({ tools.model.year.shown(with: [$0.id: $0])[$0.id] }) { SmallPage(tools, page, side) }
                    else if tools.side != nil, let cover = tried.cover { SmallPage(tools, cover, side) }
                    else { Swatch(look: look, side: side) }
                }
                Text(look.name).font(.ui(size: 11, weight: .medium)).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        } }
    }
}
