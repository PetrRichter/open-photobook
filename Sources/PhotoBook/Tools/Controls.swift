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
        let isCalm = stage.reduceMotion, isPrinting = stage.desk.panel != nil
        ZStack(alignment: .topLeading) {
            Color.clear.allowsHitTesting(false)
            switch tools.subject {
            case .photo(let photo):
                let thing = tools.withItsWords(photo), isTrying = tools.tried != nil
                let fade: Animation = isTrying ? .easeOut(duration: 0.12) : .easeOut(duration: 0.18).delay(0.3)
                let loose = tools.looseUnder(photo), beside = Beside.photo(over: photo.home.page.map(model.year.isAcross) == true ? loose : [])
                PlacedBeside(thing: thing, sides: beside.sides, window: stage.size, avoiding: loose, weight: beside.weight) {
                    // Out of the way of what is tried on. It comes back a moment later, or it would blink between two thumbnails.
                    PhotoControl(tools: tools, photo: photo).allowsHitTesting(!isTrying)
                        .animation(fade) { $0.opacity(isTrying ? 0 : 1) }
                }
                    .id(photo.id).transition(grown(from: CGPoint(x: thing.midX, y: thing.maxY), isCalm))
            case .note(let field, _):
                let thing = noteRect(field)
                PlacedBeside(thing: thing, sides: [.below, .above, .trailing, .leading], window: stage.size, gap: 14) { NoteControl(tools: tools, field: field) }
                    .id(field).transition(grown(from: thing.middle, isCalm))
            case .text(let field, let page):
                let place = tools.besideWords(field, on: page)
                PlacedBeside(thing: place.thing, sides: place.sides, window: stage.size, gap: 14, avoiding: place.avoiding) { TextControl(tools: tools, field: field) }
                    .id(field).transition(grown(from: place.line.middle, isCalm))
            case .page, nil: EmptyView()
            }
            if stage.kind.hasTray { LooseTray(tools: tools).padding(.trailing, stage.inset).opacity(stage.isQuiet ? 0 : 1) }
            // The print panel hangs down over the folded side bar, which waits meanwhile.
            if tools.hasRail { Rail(tools: tools).opacity(stage.isQuiet || isPrinting ? 0 : 1).allowsHitTesting(!isPrinting).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
            CarriedPhoto(tools: tools)
        }
        .coordinateSpace(.named("stage"))
        .ignoresSafeArea()
        .animation(stage.barSpring, value: tools.open)
        .animation(stage.barSpring, value: tools.hasRail)
        .animation(stage.barSpring, value: stage.inset)
        .animation(.easeInOut(duration: stage.isQuiet ? 0.6 : 0.18), value: stage.isQuiet)
        .animation(.easeInOut(duration: 0.18), value: isPrinting)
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

extension Tools {
    /// A photo with the words above or under it: its bar stands beside both. Words that lie on the photo change nothing.
    func withItsWords(_ photo: PhotoSpot) -> CGRect {
        let rect = onScreen(photo.place.rect), words: [Field]
        switch photo.home {
        case .page(let page): words = [.caption(page, photo.photo.id)]
        case .cover(let side): words = fields(of: id(of: side))
        case .loose: words = []
        }
        var top = rect.minY, bottom = rect.maxY
        for field in words {
            guard let (line, page) = line(field) else { continue }
            let box = onScreen(line.slot, on: page)
            top = min(top, box.minY); bottom = max(bottom, box.maxY)
        }
        return CGRect(x: rect.minX, y: top, width: rect.width, height: bottom - top)
    }

    /// The row of loose photos begins right under the pages, in a small window nearer than the bar of a photo is high. Their edges may be touched: they lie a little turned.
    /// Under a photo across both pages is nothing else, so its bar goes above (`Beside.photo`).
    func looseUnder(_ photo: PhotoSpot) -> [CGRect] {
        guard photo.home.page != nil else { return [] }
        let window = CGRect(origin: .zero, size: stage.size)
        return stage.scene.photos.filter { $0.home.isLoose && $0.place.opacity > 0.1 }.map { onScreen($0.place.rect).insetBy(dx: 4, dy: 6) }.filter(window.intersects)
    }

    /// What the way to a text's font stands beside: in the margin beside the line, so that it covers neither the words nor the photos.
    func besideWords(_ field: Field, on page: PageSpot) -> (line: CGRect, thing: CGRect, sides: [Beside], avoiding: [CGRect]) {
        let whole = onScreen(page.place.rect), line = self.line(field).map { onScreen($0.line.slot, on: $0.page) } ?? whole
        if field.part == .captions { return (line, line, [.below, .above], []) }
        let row = CGRect(x: whole.minX, y: line.minY, width: whole.width, height: line.height)
        // The subtitle has the title above it.
        if !field.isShort || field == .subtitle { return (line, row, [.below, .above], []) }
        guard case .title = field, stage.kind == .flow else { return (line, row, [.above, .below], []) }
        // Flow has the names of the month and its trips above the pages, from the left: it goes to the right end, and clear of a long name.
        let width = min(ui(110), row.width), end = CGRect(x: row.maxX - width, y: row.minY, width: width, height: row.height)
        return (line, end, [.above, .below], stage.scene.labels.compactMap { stage.rect(of: .label($0.id)) })
    }
}

// MARK: Pieces

/// The photo that is dragged out of the side bar, as long as it is over it; beside the bar the one on the stage takes over, just as large.
private struct CarriedPhoto: View {
    let tools: Tools
    var body: some View {
        if let carried = tools.stage.carried {
            SmallPhoto(tools: tools, photo: carried.photo, width: carried.size.width, height: carried.size.height)
                .clipShape(.rect(cornerRadius: 5)).shadow(color: .black.opacity(0.3), radius: 10, y: 5).position(carried.point)
                .transition(.identity).transaction { $0.animation = nil }.allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// A symbol on glass, large enough to hit.
struct ToolButton: View {
    let name: LocalizedStringResource, icon: String, word: LocalizedStringResource?, isOn: Bool, isLocked: Bool, hint: Text?, action: () -> Void
    /// `word` stands under the symbol. `isLocked`: it belongs to the extras and leads to their offer. `hint` says more than the name.
    init(_ name: LocalizedStringResource, _ icon: String, word: LocalizedStringResource? = nil, isOn: Bool = false, isLocked: Bool = false, hint: Text? = nil, action: @escaping () -> Void) {
        self.name = name; self.icon = icon; self.word = word; self.isOn = isOn; self.isLocked = isLocked; self.hint = hint; self.action = action
    }
    @State private var isHovered = false
    var body: some View {
        Button(action: action) {
            let ground = Color.primary.opacity(isOn ? 0.1 : isHovered ? 0.07 : 0)
            Group {
                if let word { NamedIcon(word, icon, isOn: isOn).frame(height: ui(40)).background { RoundedRectangle(cornerRadius: ui(12)).fill(ground) }.contentShape(.rect) }
                else { Image(systemName: icon).font(.ui(size: 14, weight: .medium)).frame(width: ui(32), height: ui(32)).background { Circle().fill(ground) }.contentShape(.circle) }
            }
            .foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .overlay { if isLocked { SmallLock(size: 7).offset(x: ui(13), y: ui(-13)) } }  // at the upper right of the symbol
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.help(hint ?? Text(name)).accessibilityLabel(asExtra(String(localized: name), isLocked)).accessibilityHint(hint ?? Text(verbatim: "")).accessibilityAddTraits(isOn ? .isSelected : [])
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
        .buttonStyle(.plain).onHover { tools.hover(choice, $0) }.animation(tools.stage.reduceMotion ? nil : .snappy(duration: 0.18), value: isTried)
        .help(help ?? name).accessibilityLabel(asExtra(name, tools.isLocked(choice))).accessibilityAddTraits(isChosen ? .isSelected : [])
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
    /// A small sheet of paper on what the app left in the tray as a receipt or a document, where a favourite has its heart.
    func paper(_ isPaper: Bool) -> some View {
        overlay(alignment: .bottomLeading) {
            if isPaper { Image(systemName: "doc.text.fill").font(.ui(size: 9, weight: .bold)).foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 2).padding(4).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }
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
extension Cover.Design { var name: String { switch self { case .full: String(localized: "Full Photo"); case .over: String(localized: "Title on Photo"); case .band: String(localized: "Photo and Strip"); case .above: String(localized: "Title Above"); case .framed: String(localized: "Framed"); case .photo: String(localized: "Only the Photo") } } }

// MARK: The controls

/// Under the selected photo: take another one, move and zoom it in its frame, take it off the page. While it is cropped only what belongs to that.
struct PhotoControl: View {
    let tools: Tools, photo: PhotoSpot

    var body: some View {
        if photo.home.isLoose {
            if tools.canPutOnPage(photo.photo) {
                button("Put on Page", "plus") { tools.putOnPage(photo.photo) }
            } else if let month = tools.chapterToMake(for: photo.photo) {
                button("Make Pages for \(tools.model.year.name(month))", "sparkles") { tools.makePages(of: month) }
            }
        } else {
            let isCropping = tools.cropping != nil
            HStack(spacing: 2) { if isCropping { crop } else { deeds } }
                .padding(.horizontal, ui(8)).frame(height: ui(48)).glassEffect(.regular.interactive(), in: .capsule)
                .animation(tools.stage.barSpring, value: isCropping)
                .accessibilityElement(children: .contain).accessibilityLabel("Photo").guideMark(.photo, tools.stage)
        }
    }

    private func button(_ name: LocalizedStringKey, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Label(name, systemImage: icon).font(.ui(size: 13, weight: .semibold)).padding(.horizontal, ui(14)).frame(height: ui(40)).contentShape(.capsule) }
            .buttonStyle(.plain).pointed(Capsule()).glassEffect(.regular.interactive(), in: .capsule)
    }

    /// In the smallest window beside the open side bar.
    private var isTight: Bool { tools.stage.roomWidth < ui(560) }
    /// As in `PrintCheck`: a smaller book needs fewer pixels.
    private var isSoft: Bool { tools.seat(of: photo).map { $0.dpi < PrintProduct.softDpi * tools.model.year.cover.format.sharpness } ?? false }
    private var softness: some View { Softness(hasWord: !isTight) }

    @ViewBuilder private var deeds: some View {
        Button { if tools.open != .photos { tools.show(.photos) } } label: {
            NamedIcon("Replace", "arrow.triangle.2.circlepath").frame(height: ui(40)).contentShape(.rect)
        }
        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: ui(12))).accessibilityLabel("Replace").help(tools.model.photoFolder == nil ? "Choose another photo from Apple Photos" : "Choose another photo from your folder")
        ToolButton("Choose Visible Part", "crop", word: "Crop") { tools.startCrop() }
        if isSoft { softness }
        if let field = tools.caption { ToolButton(tools.string(field).isEmpty ? "Add Caption" : "Edit Caption", "text.below.photo", word: "Caption", isLocked: tools.isLocked(field)) { tools.type(field) } }
        if tools.side == nil { ToolButton("Add Note on Photo", "character.textbox", word: "Note", isLocked: tools.hasLockedWords) { tools.addWordsOnPhoto() } }
        ToolButton(tools.side == nil ? "Take off the Page" : "Take off the Cover", "minus.circle", word: "Take Off", hint: tools.side == nil ? Text("Take off the page. The photo goes to the tray.") : nil) { tools.removePhoto() }
    }

    /// Nothing in it changes its width while the slider is held, or the slider would move away under the pointer.
    @ViewBuilder private var crop: some View {
        let focus = tools.seat(of: photo)?.focus, isSoft = self.isSoft, track: Double = isTight ? ui(84) : 120
        HStack(spacing: 6) {
            if !isTight { Image(systemName: "photo").font(.ui(size: 9)).foregroundStyle(.secondary).accessibilityHidden(true) }
            Slider(value: Binding(get: { focus?.zoom ?? 1 }, set: { tools.zoomCrop(to: $0) }), in: Placed.zooms)
                .labelsHidden().controlSize(.small).frame(width: track).accessibilityLabel("Zoom")
            // Zoomed in too far, the end of the slider says so, without the word: room kept free for that would be a hole in the bar.
            ZStack {
                Image(systemName: "photo").font(.ui(size: 14)).foregroundStyle(.secondary).opacity(isSoft ? 0 : 1).accessibilityHidden(true)
                Softness(hasWord: false).opacity(isSoft ? 1 : 0).accessibilityHidden(!isSoft)
            }
            .frame(width: ui(20))
        }
        .padding(.leading, ui(6)).padding(.trailing, ui(4))
        .transition(tools.stage.reduceMotion ? .opacity : .scale(scale: 0.1, anchor: .leading).combined(with: .opacity))
        ToolButton("Back to the automatic part", "arrow.counterclockwise", word: "Reset") { tools.resetCrop() }.disabled(focus == nil).opacity(focus == nil ? 0.4 : 1)
        ToolButton("Cancel", "xmark", word: "Cancel") { tools.endCrop(keep: false) }
        ToolButton("Done", "checkmark", word: "Done") { tools.endCrop(keep: true) }
    }
}

/// Says that a photo will not be sharp in print. Nothing to click, so it has the colour of a warning.
private struct Softness: View {
    let hasWord: Bool
    var body: some View {
        Group {
            if hasWord { NamedIcon("Not Sharp", "exclamationmark.triangle", isOn: true).frame(height: ui(40)) }
            else { Image(systemName: "exclamationmark.triangle").font(.ui(size: 13, weight: .medium)).frame(width: ui(28), height: ui(40)) }
        }
        .foregroundStyle(.orange).contentShape(.rect)
        .accessibilityElement(children: .ignore).accessibilityLabel("Not sharp in print").help("This photo has too few pixels to be sharp at this size")
    }
}
