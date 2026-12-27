import AppKit
import BookCore
import SwiftUI

/// The tools over the stage, in every view: small glass controls beside the selected photo, page, text or part of the cover, and the tray.
struct ToolsLayer: View {
    let model: BookModel, stage: Stage
    @State private var tools: Tools

    init(model: BookModel, stage: Stage) {
        self.model = model; self.stage = stage
        _tools = State(initialValue: Tools(model: model, stage: stage))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            switch tools.subject {
            case .photo(let photo):
                PlacedBeside(thing: tools.onScreen(photo.place.rect), sides: [.below, .above, .trailing, .leading], window: stage.size) { PhotoControl(tools: tools, photo: photo) }
                    .id(photo.id).transition(.opacity)
            case .page(let page): beside(page).id(page.id).transition(.opacity)
            case .text(let field, let page):
                // In the margin beside the line, so that it covers neither the words nor the photos.
                let whole = tools.onScreen(page.place.rect), line = tools.line(field).map { tools.onScreen($0.line.slot, on: $0.page) } ?? whole
                PlacedBeside(thing: CGRect(x: whole.minX, y: line.minY, width: whole.width, height: line.height), sides: [page.side == .left ? .leading : .trailing] + (field.isShort ? [.above, .below] : [.below, .above]), window: stage.size, gap: 14) { TextControl(tools: tools, field: field) }
                    .id(field).transition(.opacity)
            case nil: EmptyView()
            }
            if stage.kind.hasTray { LooseTray(tools: tools) }
        }
        .coordinateSpace(.named("stage"))
        .ignoresSafeArea()
        .animation(.smooth(duration: 0.18), value: stage.isMoving)
        .animation(.smooth(duration: 0.18), value: stage.focused)
        .animation(.smooth(duration: 0.18), value: tools.typing)
        .onAppear { tools.start() }
        .onChange(of: stage.sceneNumber) { tools.follow() }
        .onChange(of: stage.focused) { tools.follow() }
        .onChange(of: stage.isMoving) { tools.follow() }
        .onChange(of: model.year) { tools.follow() }
    }

    /// In the margin beside the page, slim if the margin is; without a margin on the line of the view switch, beside it, or above that
    /// line in Live and Flow, whose own controls stand there.
    private func beside(_ page: PageSpot) -> some View {
        let rect = tools.onScreen(page.place.rect), size = stage.size, inside = PlacedBeside.inside(size), isLeft = page.side == .left
        let margin = isLeft ? rect.minX : size.width - rect.maxX, isUpright = margin >= 60, side = margin >= 82 ? 46.0 : 36.0
        let bar = CGRect(x: size.width / 2 - 195, y: size.height - (stage.kind == .live || stage.kind == .flow ? 120 : 66), width: 390, height: 46)
        let along = isUpright ? inside.height : bar.minX - 20 - (stage.kind.hasTray && !isLeft ? 95 : 0)
        return PlacedBeside(thing: isUpright ? rect : bar, sides: [isLeft ? .leading : .trailing], window: size, gap: margin >= 82 ? 14 : 4) {
            PageControl(tools: tools, page: page, isUpright: isUpright, side: side, length: min(along, 640))
        }
    }
}

// MARK: Pieces

/// A symbol on glass, large enough to hit.
private struct ToolButton: View {
    let name: String, icon: String, isOn: Bool, action: () -> Void
    init(_ name: String, _ icon: String, isOn: Bool = false, action: @escaping () -> Void) { self.name = name; self.icon = icon; self.isOn = isOn; self.action = action }
    @State private var isHovered = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium)).foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(width: 32, height: 32).background { Circle().fill(.primary.opacity(isOn ? 0.1 : isHovered ? 0.07 : 0)) }.contentShape(.circle)
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.help(name).accessibilityLabel(name).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One thing to choose: shows itself on the real page while the pointer is on it, stays with a click.
private struct ChoiceButton<Content: View>: View {
    let tools: Tools, choice: Choice, name: String, corner: Double
    @ViewBuilder let content: Content
    var body: some View {
        let isChosen = tools.isChosen(choice), isTried = tools.tried == choice
        Button { tools.keep(choice) } label: {
            content.clipShape(.rect(cornerRadius: corner))
                .shadow(color: .black.opacity(0.22), radius: isTried ? 4 : 1.5, y: isTried ? 2 : 0.5)
                .padding(4)
                .overlay { if isChosen { RoundedRectangle(cornerRadius: corner + 3).strokeBorder(.tint, lineWidth: 2) } }
                .scaleEffect(isTried ? 1.07 : 1).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { tools.hover(choice, $0) }.animation(.snappy(duration: 0.18), value: isTried)
        .help(name).accessibilityLabel(name).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A page or the cover, small, with its own photos and words.
struct SmallPage: View {
    let tools: Tools, page: PageSpot, photos: [PhotoSpot]

    init(_ tools: Tools, _ page: Page, _ side: Double) {
        self.tools = tools
        var names = PhotoNames()
        (self.page, photos) = page.spots(at: CGRect(x: 0, y: 0, width: side, height: side), side: .left, month: 1, spread: page.id, names: &names)
    }
    init(_ tools: Tools, _ cover: Cover, _ side: Double) {
        self.tools = tools
        var year = tools.model.year
        year.cover = cover
        (page, photos) = year.coverSpots(at: CGRect(x: 0, y: 0, width: side, height: side))
    }

    var body: some View {
        let size = page.place.rect.size, pictures = photos.map { tools.thumb($0.photo) }
        Canvas { context, _ in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(cgColor: .ink(page.paper))))
            for (photo, picture) in zip(photos, pictures) {
                var clipped = context
                clipped.clip(to: Path(photo.place.rect))
                if let picture { clipped.draw(Image(decorative: picture, scale: 1), in: photo.whole.place.rect) } else { clipped.fill(Path(photo.place.rect), with: .color(.gray.opacity(0.3))) }
            }
            context.withCGContext { context in
                let k = size.width / page.width
                context.translateBy(x: 0, y: size.height); context.scaleBy(x: k * PageText.mmPerPoint, y: -k * PageText.mmPerPoint)
                PagePainter.draw(page.words, paper: page.paper, ink: page.ink, origin: Slot(x: 0, y: 0, width: page.width, height: size.height / k), height: size.height / k, context)
            }
        }
        .frame(width: size.width, height: size.height)
    }
}

/// Paper, ink and font of a look.
private struct Swatch: View {
    let look: Look, side: Double
    var body: some View {
        Text("Aa").font(.custom(look.titleFont, fixedSize: side * 0.4)).foregroundStyle(Color(cgColor: .ink(look.ink)))
            .frame(width: side, height: side).background(Color(cgColor: .ink(look.paper)))
    }
}

/// A photo as a small square or in its own shape.
struct SmallPhoto: View {
    let tools: Tools, photo: Photo, width: Double, height: Double
    var body: some View {
        Group { if let picture = tools.thumb(photo) { Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFill() } else { Color.gray.opacity(0.2) } }
            .frame(width: width, height: height).clipped()
    }
}

extension Look { var name: String { rawValue.capitalized } }
extension Page.Border { var name: String { switch self { case .none: "No Border"; case .thin: "Thin Border"; case .wide: "Wide Border" } } }
extension Cover.Design { var name: String { switch self { case .full: "Full Photo"; case .framed: "Framed" } } }

// MARK: The controls

/// Under the selected photo: move and zoom it in its frame, the page's layouts, take it off the page.
struct PhotoControl: View {
    let tools: Tools, photo: PhotoSpot

    var body: some View {
        if photo.home.isLoose {
            Button { tools.putOnPage(photo.photo) } label: {
                Label("Put on Page", systemImage: "plus").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).frame(height: 40).contentShape(.capsule)
            }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
        } else {
            let seat = tools.seat(of: photo), isCropping = tools.cropping != nil
            HStack(spacing: 4) {
                ToolButton("Choose Visible Part", "crop", isOn: isCropping) { isCropping ? tools.endCrop(keep: true) : tools.startCrop() }
                Slider(value: Binding(get: { seat?.focus?.zoom ?? 1 }, set: { tools.zoomCrop(to: $0) }), in: Placed.zooms) { Text("Zoom") } minimumValueLabel: {
                    Image(systemName: "photo").font(.system(size: 9)).foregroundStyle(.secondary)
                } maximumValueLabel: { Image(systemName: "photo").font(.system(size: 14)).foregroundStyle(.secondary) }
                    .labelsHidden().controlSize(.small).frame(width: 150).accessibilityLabel("Zoom")
                if let seat, seat.dpi < 150 * tools.model.year.cover.format.scale {  // as in `PrintCheck`: a smaller book needs fewer
                    HStack(spacing: 4) { Circle().fill(.orange).frame(width: 6, height: 6); Text("Soft") }.font(.system(size: 11, weight: .medium)).padding(.leading, 4)
                        .accessibilityElement(children: .combine).accessibilityLabel("Soft in print").help("This photo has too few pixels to be sharp at this size")
                }
                Divider().frame(height: 20).padding(.horizontal, 2)
                ToolButton(tools.side == nil ? "Layouts of This Page" : "Cover", "rectangle.3.group") { tools.showLayouts() }
                ToolButton(tools.side == nil ? "Take off the Page" : "Take off the Cover", "minus.circle") { tools.removePhoto() }
            }
            .padding(.horizontal, 6).frame(height: 42).glassEffect(.regular.interactive(), in: .capsule)
            .accessibilityElement(children: .contain).accessibilityLabel("Photo")
        }
    }
}

/// Beside the selected page or part of the cover: what to choose from on top, below it what the choice is about, then texts and pages.
struct PageControl: View {
    let tools: Tools, page: PageSpot, isUpright: Bool, side: Double, length: Double
    private var across: Double { side < 40 ? side + 14 : side + 18 }

    var body: some View {
        let stack = isUpright ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3)), tab = tools.tab, isCover = page.month == nil
        stack {
            if tab == .border || tab == .look, page.month != nil || tools.side != nil { scope }
            ViewThatFits(in: isUpright ? .vertical : .horizontal) {
                list(tab)
                ScrollView(isUpright ? .vertical : .horizontal) { list(tab) }.scrollIndicators(.never).scrollEdgeEffectStyle(.soft, for: .all)
            }
            .frame(maxWidth: isUpright ? nil : room, maxHeight: isUpright ? room : nil).fixedSize(horizontal: isUpright, vertical: !isUpright)
            line
            if tools.tabs.count > 1 { ForEach(tools.tabs, id: \.self) { tab in ToolButton(tab.name, tab.icon, isOn: tools.tab == tab) { tools.tab = tab } }; line }
            ForEach(tools.fields(of: page.id), id: \.self) { field in ToolButton(tools.string(field).isEmpty ? "Add \(field.name)" : field.name, field.icon) { tools.type(field) } }
            if isCover {
                ToolButton(tools.isCoverOpen ? "Close the Cover" : "Spine and Back", "rectangle.split.3x1", isOn: tools.isCoverOpen) { tools.openCover(!tools.isCoverOpen) }
            } else {
                Menu {
                    Button("Add Empty Page", systemImage: "plus") { tools.addPage() }
                    Button("Move Back", systemImage: "arrow.left") { tools.movePage(-1) }.disabled(!tools.canMovePage(-1))
                    Button("Move Forward", systemImage: "arrow.right") { tools.movePage(1) }.disabled(!tools.canMovePage(1))
                    Button("Remove Page", systemImage: "trash") { tools.removePage() }.disabled(!tools.canRemovePage)
                } label: { Image(systemName: "ellipsis").font(.system(size: 14, weight: .medium)).frame(width: 32, height: 32).contentShape(.circle) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).help("Page").accessibilityLabel("Page")
            }
        }
        .padding(isUpright ? .vertical : .horizontal, 8).frame(width: isUpright ? across : nil, height: isUpright ? nil : across)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .overlay(alignment: isUpright ? .bottom : .trailing) { if let field = tools.fields(of: page.id).first(where: tools.isCut) { CutNote(field: field).fixedSize().offset(x: isUpright ? 0 : 150, y: isUpright ? 40 : 0) } }
        .accessibilityElement(children: .contain).accessibilityLabel(isCover ? "Cover" : "Page")
    }

    private var line: some View { Divider().frame(width: isUpright ? 34 : nil, height: isUpright ? nil : 34).padding(isUpright ? .vertical : .horizontal, 4) }
    /// What the buttons leave for the choices.
    private var room: Double { max(length - Double(tools.tabs.count > 1 ? tools.tabs.count : 0) * 35 - Double(tools.fields(of: page.id).count + 1) * 35 - 50 - (tools.tab == .border || tools.tab == .look ? 30 : 0), 60) }

    @ViewBuilder private func list(_ tab: Tools.Tab) -> some View {
        let stack = isUpright ? AnyLayout(VStackLayout(spacing: 1)) : AnyLayout(HStackLayout(spacing: 1)), year = tools.model.year
        switch tab {
        case .layout:
            if let page = tools.page {
                stack {
                    choice(.layout(nil), "Automatic", page).overlay(alignment: .bottomTrailing) { Image(systemName: "sparkles").font(.system(size: 9, weight: .bold)).foregroundStyle(.white).padding(3).background(.tint, in: .circle).offset(x: 1, y: 1).allowsHitTesting(false) }
                    ForEach(Array(LayoutTemplate.all(for: page.placed.count).enumerated()), id: \.element.id) { i, template in choice(.layout(template), "Layout \(i + 1)", page) }
                }
            }
        case .border: if let page = tools.page { stack { ForEach(Page.Border.allCases, id: \.self) { choice(.border($0), $0.name, page) } } }
        case .look: stack { ForEach(Look.allCases, id: \.self) { look in ChoiceButton(tools: tools, choice: .look(look), name: look.name, corner: 7) { Swatch(look: look, side: side) } } }
        case .design: stack { ForEach(Cover.Design.allCases, id: \.self) { design in ChoiceButton(tools: tools, choice: .design(design), name: design.name, corner: 3) { if let cover = tools.outcome(.design(design)).cover { SmallPage(tools, cover, side) } } } }
        case .photo:
            // Every photo that is on a page.
            let lazy = isUpright ? AnyView(LazyVStack(spacing: 1) { covers(year) }) : AnyView(LazyHStack(spacing: 1) { covers(year) })
            lazy.frame(width: isUpright ? side + 8 : nil, height: isUpright ? nil : side + 8)
        }
    }
    private func choice(_ choice: Choice, _ name: String, _ page: Page) -> some View {
        ChoiceButton(tools: tools, choice: choice, name: name, corner: 3) { SmallPage(tools, tools.outcome(choice).pages.first { $0.id == page.id } ?? page, side) }
    }
    private func covers(_ year: YearBook) -> some View {
        let photos = year.months.flatMap(\.pages).flatMap(\.placed).map(\.photo)
        return ForEach(Array(photos.enumerated()), id: \.offset) { i, photo in
            ChoiceButton(tools: tools, choice: .photo(photo), name: "Photo \(i + 1)", corner: 4) { SmallPhoto(tools: tools, photo: photo, width: side, height: side) }
        }
    }

    /// What a look or a border is chosen for.
    private var scope: some View {
        let isCover = tools.side != nil, name = isCover ? (tools.scope == .book ? "Book" : "Cover") : tools.scope == .month && tools.model.year.own != nil ? "Chapter" : tools.scope.rawValue.capitalized
        return Menu {
            if isCover { Button("The Cover") { tools.scope = .page } } else {
                Button("This Page") { tools.scope = .page }
                if let month = page.month { Button("All of \(tools.model.year.name(month))") { tools.scope = .month } }
            }
            Button("Whole Book") { tools.scope = .book }
        } label: {
            HStack(spacing: 2) { Text(name); Image(systemName: "chevron.down").font(.system(size: 7, weight: .bold)) }.font(.system(size: 11, weight: .semibold)).frame(width: tools.model.year.own == nil ? 52 : 62, height: 24).contentShape(.capsule)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).accessibilityLabel("Applies to").accessibilityValue(name)
    }
}

extension Tools.Tab {
    var name: String { switch self { case .layout: "Layout"; case .border: "Border"; case .look: "Look"; case .design: "Design"; case .photo: "Photo" } }
    var icon: String { switch self { case .layout: "rectangle.3.group"; case .border: "square.inset.filled"; case .look: "paintpalette"; case .design: "rectangle.portrait.bottomhalf.inset.filled"; case .photo: "photo" } }
}
extension Field {
    var icon: String { switch self { case .title, .coverTitle: "textformat"; case .text, .back: "text.alignleft"; case .subtitle: "textformat.size.smaller"; case .spine: "character.cursor.ibeam" } }
}

/// While a text is typed: the size of a title, and whether the end still fits.
struct TextControl: View {
    let tools: Tools, field: Field
    var body: some View {
        HStack(spacing: 8) {
            if case .title = field {
                HStack(spacing: 2) { size(.normal, "Small Title", 12); size(.month, "Large Title", 19) }
                    .padding(4).glassEffect(.regular.interactive(), in: .capsule).accessibilityElement(children: .contain).accessibilityLabel("Title size")
            }
            if tools.isCut(field) { CutNote(field: field) }
        }
    }
    private func size(_ style: Page.Style, _ name: String, _ points: Double) -> some View {
        let choice = Choice.titleSize(style), isChosen = tools.isChosen(choice)
        return Button { tools.keep(choice) } label: {
            Text("A").font(.system(size: points, weight: .semibold)).frame(width: 34, height: 32).background { Capsule().fill(.primary.opacity(isChosen ? 0.1 : 0)) }.contentShape(.capsule)
        }
        .buttonStyle(.plain).onHover { tools.hover(choice, $0) }.help(name).accessibilityLabel(name).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

struct CutNote: View {
    let field: Field
    var body: some View {
        HStack(spacing: 6) { Circle().fill(.orange).frame(width: 7, height: 7); Text("The end does not fit") }
            .font(.system(size: 12, weight: .medium)).padding(.horizontal, 12).frame(height: 30).glassEffect(.regular, in: .capsule)
            .accessibilityElement(children: .combine).accessibilityLabel("\(field.name) is too long. The end is not printed.")
    }
}
