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
        let isCalm = stage.reduceMotion
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            switch tools.subject {
            case .photo(let photo):
                let thing = tools.onScreen(photo.place.rect)
                PlacedBeside(thing: thing, sides: [.below, .above, .trailing, .leading], window: stage.size) { PhotoControl(tools: tools, photo: photo) }
                    .id(photo.id).transition(grown(from: CGPoint(x: thing.midX, y: thing.maxY), isCalm))
            case .note(let field, _):
                let thing = noteRect(field)
                PlacedBeside(thing: thing, sides: [.below, .above, .trailing, .leading], window: stage.size, gap: 14) { NoteControl(tools: tools, field: field) }
                    .id(field).transition(grown(from: thing.middle, isCalm))
            case .text(let field, let page):
                // In the margin beside the line, so that it covers neither the words nor the photos.
                let whole = tools.onScreen(page.place.rect), line = tools.line(field).map { tools.onScreen($0.line.slot, on: $0.page) } ?? whole
                PlacedBeside(thing: field.part == .captions ? line : CGRect(x: whole.minX, y: line.minY, width: whole.width, height: line.height), sides: field.isShort && field.part != .captions ? [.above, .below] : [.below, .above], window: stage.size, gap: 14) { TextControl(tools: tools, field: field) }
                    .id(field).transition(grown(from: CGPoint(x: line.midX, y: line.midY), isCalm))
            case .page, nil: EmptyView()
            }
            if stage.kind.hasTray { LooseTray(tools: tools).padding(.trailing, stage.inset).opacity(stage.isQuiet ? 0 : 1) }
            if tools.hasRail { Rail(tools: tools).opacity(stage.isQuiet ? 0 : 1).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
        }
        .coordinateSpace(.named("stage"))
        .ignoresSafeArea()
        .animation(Rail.spring, value: tools.open)
        .animation(Rail.spring, value: tools.hasRail)
        .animation(Rail.spring, value: stage.inset)
        .animation(.easeInOut(duration: stage.isQuiet ? 0.6 : 0.18), value: stage.isQuiet)
        .animation(.snappy(duration: 0.26), value: stage.isMoving)
        .animation(.snappy(duration: 0.26), value: stage.focused)
        .animation(.snappy(duration: 0.26), value: tools.typing)
        .onAppear { tools.start() }
        .onChange(of: stage.sceneNumber) { tools.follow() }
        .onChange(of: stage.focused) { tools.follow() }
        .onChange(of: stage.isMoving) { tools.follow() }
        .onChange(of: model.year) { tools.follow() }
    }

    /// With its handles and its tip, so that nothing lies over them.
    private func noteRect(_ field: Field) -> CGRect {
        guard let (note, page) = tools.drawn(field) else { return .zero }
        let box = tools.onScreen(note.around, on: page), top = Tools.handles(of: note, mm: page.width / tools.onScreen(page.place.rect).width)[1], turn = note.onPage(x: top.x, y: top.y)
        return box.union(tools.onScreen(Slot(x: turn.x, y: turn.y, width: 0, height: 0), on: page).insetBy(dx: -8, dy: -8)).union(note.tip.map { tools.onScreen(Slot(x: $0.x, y: $0.y, width: 0, height: 0), on: page).insetBy(dx: -8, dy: -8) } ?? box)
    }

    /// Controls grow out of what they belong to, and go back into it.
    private func grown(from point: CGPoint, _ isCalm: Bool) -> AnyTransition {
        isCalm ? .opacity : .scale(scale: 0.2, anchor: UnitPoint(x: point.x / max(stage.window.width, 1), y: point.y / max(stage.window.height, 1))).combined(with: .opacity)
    }
}

// MARK: Pieces

/// A symbol on glass, large enough to hit.
struct ToolButton: View {
    let name: LocalizedStringResource, icon: String, word: LocalizedStringResource?, isOn: Bool, action: () -> Void
    /// `word` stands under the symbol.
    init(_ name: LocalizedStringResource, _ icon: String, word: LocalizedStringResource? = nil, isOn: Bool = false, action: @escaping () -> Void) { self.name = name; self.icon = icon; self.word = word; self.isOn = isOn; self.action = action }
    @State private var isHovered = false
    var body: some View {
        Button(action: action) {
            let ground = Color.primary.opacity(isOn ? 0.1 : isHovered ? 0.07 : 0)
            Group {
                if let word { NamedIcon(word, icon).frame(height: ui(40)).background { RoundedRectangle(cornerRadius: ui(12)).fill(ground) }.contentShape(.rect) }
                else { Image(systemName: icon).font(.ui(size: 14, weight: .medium)).frame(width: ui(32), height: ui(32)).background { Circle().fill(ground) }.contentShape(.circle) }
            }
            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.help(Text(name)).accessibilityLabel(Text(name)).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// One thing to choose: shows itself on the real page while the pointer is on it, stays with a click.
struct ChoiceButton<Content: View>: View {
    let tools: Tools, choice: Choice, name: String, corner: Double
    /// Where the name does not say enough.
    var help: String?
    @ViewBuilder let content: Content
    var body: some View {
        let isChosen = tools.isChosen(choice), isTried = tools.tried == choice
        Button { tools.keep(choice) } label: {
            content.clipShape(.rect(cornerRadius: corner))
                .shadow(color: .black.opacity(0.22), radius: isTried ? 4 : 1.5, y: isTried ? 2 : 0.5)
                .padding(4)
                .overlay { if isChosen { RoundedRectangle(cornerRadius: corner + 3).strokeBorder(.tint, lineWidth: 2) } }
                .overlay(alignment: .bottomTrailing) { if tools.isLocked(choice) { Image(systemName: "lock.fill").font(.ui(size: 8, weight: .bold)).foregroundStyle(.white).padding(3).background(.black.opacity(0.55), in: .circle).padding(2) } }
                .scaleEffect(isTried ? 1.07 : 1).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { tools.hover(choice, $0) }.animation(.snappy(duration: 0.18), value: isTried)
        .help(help ?? name).accessibilityLabel(tools.isLocked(choice) ? String(localized: "\(name), an extra") : name).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// A page or the cover, small, with its own photos and words.
struct SmallPage: View {
    let picture: (Photo) -> CGImage?, page: PageSpot, photos: [PhotoSpot]

    /// Of a photo that lies across both pages it shows this page's half.
    init(_ tools: Tools, _ page: Page, _ side: Double) {
        picture = { tools.thumb($0) }
        var names = PhotoNames()
        (self.page, photos) = page.spots(at: CGRect(x: 0, y: 0, width: side, height: side * page.tall / PageSize.trim), side: .left, month: 1, spread: page.id, number: nil, isHalf: true, names: &names)
    }
    init(_ tools: Tools, _ cover: Cover, _ side: Double) {
        var year = tools.model.year
        year.cover = cover
        self.init(coverOf: year, side) { tools.thumb($0) }
    }
    init(coverOf year: YearBook, _ side: Double, _ picture: @escaping (Photo) -> CGImage?) {
        self.picture = picture
        (page, photos) = year.coverSpots(at: CGRect(x: 0, y: 0, width: side, height: side * year.tall))
    }

    var body: some View {
        let size = page.place.rect.size, pictures = photos.map { picture($0.photo) }
        Canvas { context, _ in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(cgColor: .ink(page.paper))))
            for (photo, picture) in zip(photos, pictures) {
                if let edge = photo.edge { context.fill(Path(photo.place.rect.insetBy(dx: -edge.width, dy: -edge.width)), with: .color(Color(cgColor: .ink(page.paper)))) }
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
struct Swatch: View {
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

extension View {
    /// The small heart of a favourite, where Apple Photos has it too. It only shows what is marked there.
    func heart(_ isFavourite: Bool) -> some View {
        overlay(alignment: .bottomLeading) {
            if isFavourite { Image(systemName: "heart.fill").font(.ui(size: 9, weight: .bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 2).padding(4).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }
}

extension Look { var name: String { switch self { case .white: String(localized: "White"); case .warm: String(localized: "Warm"); case .sky: String(localized: "Sky"); case .forest: String(localized: "Forest"); case .night: String(localized: "Night") } } }
extension Page.Border {
    var name: String { switch self { case .none: String(localized: "No Border"); case .thin: String(localized: "Thin Border"); case .wide: String(localized: "Wide Border") } }
    /// Where three of them stand beside each other.
    var word: LocalizedStringKey { switch self { case .none: "None"; case .thin: "Thin"; case .wide: "Wide" } }
}
extension Cover.Design { var name: String { switch self { case .full: String(localized: "Full Photo"); case .framed: String(localized: "Framed") } } }

// MARK: The controls

/// Under the selected photo: take another one, move and zoom it in its frame, take it off the page.
struct PhotoControl: View {
    let tools: Tools, photo: PhotoSpot

    var body: some View {
        if photo.home.isLoose {
            Button { tools.putOnPage(photo.photo) } label: {
                Label("Put on Page", systemImage: "plus").font(.ui(size: 13, weight: .semibold)).padding(.horizontal, ui(14)).frame(height: ui(40)).contentShape(.capsule)
            }
            .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .capsule)
        } else {
            let seat = tools.seat(of: photo), isCropping = tools.cropping != nil
            HStack(spacing: 2) {
                Button { if tools.open != .photos { tools.show(.photos) } } label: {
                    NamedIcon("Replace", "arrow.triangle.2.circlepath").frame(height: ui(40)).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel("Replace").help(tools.model.photoFolder == nil ? "Choose another photo from Apple Photos" : "Choose another photo from your folder")
                ToolButton("Choose Visible Part", "crop", word: "Crop", isOn: isCropping) { isCropping ? tools.endCrop(keep: true) : tools.startCrop() }
                if isCropping {
                    Slider(value: Binding(get: { seat?.focus?.zoom ?? 1 }, set: { tools.zoomCrop(to: $0) }), in: Placed.zooms) { Text("Zoom") } minimumValueLabel: {
                        Image(systemName: "photo").font(.ui(size: 9)).foregroundStyle(.secondary)
                    } maximumValueLabel: { Image(systemName: "photo").font(.ui(size: 14)).foregroundStyle(.secondary) }
                        .labelsHidden().controlSize(.small).frame(width: 150).accessibilityLabel("Zoom")
                        .transition(.scale(scale: 0.1, anchor: .leading).combined(with: .opacity))
                }
                if let seat, seat.dpi < PrintProduct.softDpi * tools.model.year.cover.format.sharpness {  // as in `PrintCheck`: a smaller book needs fewer
                    HStack(spacing: 4) { Circle().fill(.orange).frame(width: 6, height: 6); Text("Soft") }.font(.ui(size: 11, weight: .medium)).padding(.horizontal, 4)
                        .accessibilityElement(children: .combine).accessibilityLabel("Soft in print").help("This photo has too few pixels to be sharp at this size")
                }
                if let field = tools.caption, !isCropping { ToolButton(tools.string(field).isEmpty ? "Add Caption" : "Edit Caption", "text.below.photo", word: "Caption") { tools.type(field) } }
                if tools.side == nil, !isCropping { ToolButton("Add Note on Photo", "character.textbox", word: "Note") { tools.addWordsOnPhoto() } }
                ToolButton(tools.side == nil ? "Take off the Page" : "Take off the Cover", "minus.circle", word: "Take Off") { tools.removePhoto() }
            }
            .padding(.horizontal, ui(8)).frame(height: ui(48)).glassEffect(.regular.interactive(), in: .capsule)
            .animation(Rail.spring, value: isCropping)
            .accessibilityElement(children: .contain).accessibilityLabel("Photo").guideMark(.photo, tools.stage)
        }
    }
}
