import AppKit
import BookCore
import SwiftUI

/// One text of the book that can be typed where it is printed.
enum Field: Hashable {
    case title(UUID), text(UUID), caption(UUID, String), note(UUID, UUID), coverTitle, subtitle, spine, back

    /// What the side bar calls it. All captions of a page are set alike, each note by itself.
    enum Part: Hashable { case title, text, captions, notes, subtitle, spine, back }
    var part: Part { switch self { case .title, .coverTitle: .title; case .text: .text; case .caption: .captions; case .note: .notes; case .subtitle: .subtitle; case .spine: .spine; case .back: .back } }

    /// Return ends the typing; in the others it starts a new line.
    var isShort: Bool { switch self { case .text, .note, .back: false; default: true } }
    var name: String { switch self { case .title, .coverTitle: String(localized: "Title"); case .text: String(localized: "Text"); case .caption: String(localized: "Caption"); case .note: String(localized: "Note"); case .subtitle: String(localized: "Subtitle"); case .spine: String(localized: "Text on the Spine"); case .back: String(localized: "Text on the Back") } }
    // Whole sentences: other languages change the word in them.
    var add: String { switch self { case .title, .coverTitle: String(localized: "Add Title"); case .text: String(localized: "Add Text"); case .caption: String(localized: "Add Caption"); case .note: String(localized: "Add Note"); case .subtitle: String(localized: "Add Subtitle"); case .spine: String(localized: "Add Text on the Spine"); case .back: String(localized: "Add Text on the Back") } }
    var edit: String { switch self { case .title, .coverTitle: String(localized: "Edit Title"); case .text: String(localized: "Edit Text"); case .caption: String(localized: "Edit Caption"); case .note: String(localized: "Edit Note"); case .subtitle: String(localized: "Edit Subtitle"); case .spine: String(localized: "Edit Text on the Spine"); case .back: String(localized: "Edit Text on the Back") } }
    /// Its page, where it is on one.
    var page: UUID? { switch self { case .title(let id), .text(let id), .caption(let id, _), .note(let id, _): id; default: nil } }

    fileprivate var onPage: WritableKeyPath<Page, TextStyle?>? { switch self { case .title: \.titleStyle; case .text: \.textStyle; case .caption: \.captionStyle; case .note(_, let id): \.[styleOfNote: id]; default: nil } }
    fileprivate var onCover: WritableKeyPath<Cover, TextStyle?>? { switch self { case .coverTitle: \.titleStyle; case .subtitle: \.subtitleStyle; case .spine: \.spineStyle; case .back: \.textStyle; default: nil } }
    fileprivate var ofCover: Cover.Words? { switch self { case .coverTitle: .title; case .subtitle: .subtitle; case .spine: .spine; case .back: .back; default: nil } }
    /// Large and few words, or small ones.
    var isTitle: Bool { part == .title || part == .spine }
    /// In points as the app counts. The least is what printers can still print; on the cover the room decides, see `Tools.sizes`.
    var sizes: ClosedRange<Double> {
        switch self { case .title: 10...120; case .text: 8...30; case .caption: 7...18; case .note: 8...72; case .coverTitle: 16...120; case .subtitle: 10...36; case .spine: 8...28; case .back: 8...24 }
    }
}

/// One thing about how a text is set; nil is the look's own.
enum TextChange: Hashable { case face(TextStyle.Face?), size(Double?), align(TextStyle.Align), colour(TextStyle.Colour?) }

private extension TextChange {
    func made(to style: TextStyle?) -> TextStyle? {
        var new = style ?? TextStyle()
        switch self {
        case .face(let face): new.face = face
        case .size(let size): new.size = size
        case .align(let align): new.align = align == .left ? nil : align
        case .colour(let colour): new.colour = colour
        }
        return new == TextStyle() ? nil : new
    }
}

extension Page {
    mutating func set(_ field: Field, _ change: TextChange) {
        if let at = field.onPage { self[keyPath: at] = change.made(to: self[keyPath: at]) }
        // On paper the middle is what a note does by itself, so the left side has to be said.
        if case .note(_, let id) = field, case .align(.left) = change, note(id)?.align != .left { var new = self[styleOfNote: id] ?? TextStyle(); new.align = .left; self[styleOfNote: id] = new }
    }
}
extension Cover {
    mutating func set(_ field: Field, _ change: TextChange) {
        guard let at = field.onCover, let words = field.ofCover else { return }
        var new = change.made(to: self[keyPath: at])
        // Some designs have their words in the middle or on the right by themselves: there the left side has to be said.
        if case .align(let align) = change { var style = new ?? TextStyle(); style.align = align == plainAlign(of: words) ? nil : align; new = style == TextStyle() ? nil : style }
        self[keyPath: at] = new
    }
}

extension Tools {
    /// The parts the side bar offers, and the text it sets: the one that is typed, or else the first of the chosen part.
    var parts: [Field.Part] { side != nil ? (model.year.cover.design.hasWords ? [.title, .subtitle] : []) + [.spine, .back] : page != nil ? [.title, .text, .captions, .notes] : [] }
    var field: Field? {
        if let typing { return typing }
        let part = parts.contains(part) ? part : .title
        if part == .notes { return note ?? notes(of: page?.id).last }
        if side != nil { return switch part { case .subtitle: .subtitle; case .spine: .spine; case .back: .back; default: model.year.cover.design.hasWords ? .coverTitle : nil } }
        if part == .captions, let caption { return caption }
        let all = fields(of: page?.id)
        if part == .captions, let lastCaption, all.contains(lastCaption) { return lastCaption }
        return all.first { $0.part == part }
    }
    func choose(_ new: Field.Part) {
        guard new != field?.part || new != part else { return }
        endTyping()
        if note != nil { select(note: nil) }
        part = new
        if side != nil {  // the text comes into sight
            if new == .spine || new == .back, !isCoverOpen { openCover(true) }
            select(new == .back ? .back : new == .spine ? .spine : .front)
        }
    }

    func style(of field: Field) -> TextStyle {
        if let note = note(field) { var style = note.style ?? TextStyle(); style.align = note.align; return style }
        return (field.onPage.flatMap { at in field.page.flatMap { model.year.page($0) }?[keyPath: at] } ?? field.onCover.flatMap { model.year.cover[keyPath: $0] }) ?? TextStyle()
    }
    /// The font of a text on the cover until another one is chosen.
    func plainFont(of field: Field) -> String { model.year.cover.plainFont(of: field.ofCover ?? .title) }
    func points(of field: Field) -> Double {
        if let note = note(field) { return note.points }
        if let page = field.page.flatMap({ model.year.shownPage($0) }) { return field.part == .title ? page.titlePoints : field.part == .text ? page.textPoints : page.captionPoints }
        if let size = style(of: field).size { return size }
        return model.year.cover.plainSize(of: field.ofCover ?? .title)
    }
    /// As large as it is drawn: on the cover `points` is only the wish, and a long text or a thin spine makes it smaller.
    func drawnPoints(of field: Field) -> Double { field.ofCover.map { model.year.cover.size(of: $0, on: sheet) } ?? points(of: field) }
    /// What the slider offers: nothing that would change nothing.
    func sizes(of field: Field) -> ClosedRange<Double> { field.ofCover.map { model.year.cover.sizes(of: $0, on: sheet, upTo: field.sizes.upperBound) } ?? field.sizes }
    /// As it is printed, and as the print check counts: in a small book everything is smaller than on the app's page.
    func printedPoints(of field: Field) -> String { (drawnPoints(of: field) * model.year.cover.format.scale).formatted(.number.precision(.fractionLength(0...1))) }
    func isChosen(_ change: TextChange, for field: Field) -> Bool {
        let style = style(of: field)
        return switch change {
        case .face(let face): style.face == face
        case .size(let size): style.size == size
        case .align(let align): (style.align ?? field.ofCover.map { model.year.cover.plainAlign(of: $0) } ?? .left) == align
        case .colour(let colour): style.colour == colour
        }
    }
}

extension Field.Part {
    var name: String { switch self { case .title: String(localized: "Title"); case .text: String(localized: "Text"); case .captions: String(localized: "Captions"); case .notes: String(localized: "Notes"); case .subtitle: String(localized: "Subtitle"); case .spine: String(localized: "Spine"); case .back: String(localized: "Back of the Book", defaultValue: "Back") } }
}
extension TextStyle.Face {
    /// The names of fonts are the same everywhere.
    var name: String { switch self { case .condensed: String(localized: "Condensed"); case .typewriter: String(localized: "Typewriter"); case .handwriting: String(localized: "Handwriting"); case .script: String(localized: "Script"); case .brush: String(localized: "Brush"); default: rawValue.capitalized } }
}
extension Cover.Place {
    var name: LocalizedStringResource { switch self { case .top: "Title at the Top"; case .middle: "Title in the Middle"; case .bottom: "Title at the Bottom" } }
    var word: LocalizedStringResource { switch self { case .top: "Top"; case .middle: "Middle"; case .bottom: "Bottom" } }
    var icon: String { switch self { case .top: "inset.filled.topthird.rectangle"; case .middle: "inset.filled.center.rectangle"; case .bottom: "inset.filled.bottomthird.rectangle" } }
}
extension TextStyle.Colour {
    var name: String { switch self { case .white: String(localized: "White"); case .black: String(localized: "Black"); case .grey: String(localized: "Grey"); case .gold: String(localized: "Gold"); case .red: String(localized: "Red"); case .green: String(localized: "Green"); case .navy: String(localized: "Navy") } }
}
extension TextStyle.Align {
    var name: LocalizedStringResource { switch self { case .left: "Left"; case .center: "Centred"; case .right: "Right" } }
    var icon: String { switch self { case .left: "text.alignleft"; case .center: "text.aligncenter"; case .right: "text.alignright" } }
}
extension Page.TitlePlace {
    var name: LocalizedStringResource { switch self { case .above: "Above the Photos"; case .below: "Under the Photos"; case .over: "On the Photos" } }
    /// Under its symbol.
    var word: LocalizedStringResource { switch self { case .above: "Above"; case .below: "Below"; case .over: "On Photos" } }
    var icon: String { switch self { case .above: "inset.filled.topthird.rectangle"; case .below: "inset.filled.bottomthird.rectangle"; case .over: "character.textbox" } }
}

// MARK: In the side bar

/// The texts of the page or of the cover, and how they are set. Everything shows itself on the page while the pointer is on it.
struct TextTab: View {
    let tools: Tools

    var body: some View {
        if tools.parts.isEmpty { Missing("Click a page.") } else {
            if tools.scope == .book, tools.side == nil { numbers }
            // The words for the cover are long in Spanish and Czech: they have less air there, and none is wider than the side bar.
            ViewThatFits(in: .horizontal) { segments(air: 6); segments(air: 3) }.padding(3).background { Capsule().fill(.primary.opacity(0.05)) }
            if let field = tools.field {
                // All of it scrolls: in the smallest window with larger text the fonts would have no room of their own.
                ScrollView {
                    VStack(spacing: isDense ? 8 : 12) {
                        notes
                        if field.part == .notes { kinds(field) } else if field.part == .captions, let page = tools.page { captions(page) } else { words(field) }
                        if field != .spine { SuggestBar(tools: tools, field: field) }
                        if tools.suggester.field != field {  // one thing at a time, also in a small window
                            setting(field)
                            fonts(field)
                        }
                    }
                    .padding(.vertical, 2).wideInItsList()
                }
                .scrollEdgeEffectStyle(.soft, for: .all).frame(maxHeight: .infinity).besideItsBar().id(field.part)
            } else { notes.padding(.top, 2); nothing }
        }
    }

    /// For the whole book there is a row more, and in a low window the list would end right before the fonts, as if there were none.
    private var isDense: Bool { tools.scope == .book && tools.side == nil && tools.stage.windowSize.height < ui(660) }

    @ViewBuilder private var notes: some View { if tools.part == .notes, tools.side == nil, let page = tools.page { NoteList(tools: tools, page: page) } }
    /// Why there is no text to set here.
    @ViewBuilder private var nothing: some View {
        if tools.side != nil { Missing("The front is only its photo. For a title choose another design.")
        } else if tools.part != .notes, tools.isAcross { Missing("A photo lies across both pages. The title and the text wait until it is on one page again.")
        } else if tools.part == .notes { Missing("Words anywhere on the page, also on its photos.") } else { Missing("Put photos on this page, and words can stand under them.") }
    }

    private func segments(air: Double) -> some View {
        HStack(spacing: 2) { ForEach(tools.parts, id: \.self) { part in segment(part, air: air) } }
    }
    private func segment(_ part: Field.Part, air: Double) -> some View {
        let isOn = part == (tools.field?.part ?? tools.part)
        return Button { tools.choose(part) } label: {
            Text(part.name).font(.ui(size: 12, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary).lineLimit(1).fixedSize()
                .padding(.horizontal, ui(air)).frame(maxWidth: .infinity).frame(height: ui(26)).background { if isOn { Ground(Capsule(), 0.1) } }.contentShape(.capsule)
        }
        .buttonStyle(.plain).pointed(Capsule(), unless: isOn).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// For the whole book, so it is here when that is what the texts are set for, above the tabs: it belongs to none of them. The Page menus always have it.
    private var numbers: some View {
        VStack(alignment: .leading, spacing: 5) {
            numberSwitch
            if tools.isPageNumberCovered { Text("A photo or text covers the place of the number on this page.").font(.ui(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 11) }
        }
    }
    private var numberSwitch: some View {
        let isOn = tools.hasPageNumbers
        return Toggle(isOn: Bindable(tools).hasPageNumbers) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Page Numbers").font(.ui(size: 13)).lineLimit(1)
                    Text("Whole Book").font(.ui(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.ui(size: 15)).foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .padding(.horizontal, 11).padding(.vertical, 7).background { Ground(RoundedRectangle(cornerRadius: 11), 0.06) }.contentShape(.rect)
        }
        .toggleStyle(.button).buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 11)).disabled(!tools.canHavePageNumbers)
        .help("At the foot of the page, on the outer side, where no photo or text covers it").accessibilityLabel("Page Numbers in the Whole Book")
    }

    private func words(_ field: Field) -> some View {
        let string = tools.string(field), isTyped = tools.typing == field
        return Button { tools.type(field) } label: {
            Text(string.isEmpty ? field.add : string.replacing("\n", with: " ")).font(.ui(size: 13)).foregroundStyle(string.isEmpty ? .secondary : .primary).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.vertical, 9)
                .background { Ground(RoundedRectangle(cornerRadius: 11), 0.06) }
                .overlay { if isTyped { RoundedRectangle(cornerRadius: 11).strokeBorder(.tint, lineWidth: 1.5) } }.contentShape(.rect)
        }
        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 11)).help("Type it on the page").accessibilityLabel(string.isEmpty ? field.add : field.name)
    }

    private func kinds(_ field: Field) -> some View {
        HStack(spacing: 0) { ForEach(Note.Kind.allCases, id: \.self) { kind in NoteKindButton(tools: tools, field: field, kind: kind); Spacer(minLength: 0) } }.padding(.horizontal, 4)
    }
    /// Every photo of the page with its words.
    private func captions(_ page: Page) -> some View {
        ScrollViewReader { list in ScrollView {
            VStack(spacing: 4) {
                ForEach(page.placed) { placed in
                    let field = Field.caption(page.id, placed.id), caption = placed.caption ?? "", isTyped = tools.typing == field
                    Button { tools.type(field) } label: {
                        HStack(spacing: 9) {
                            SmallPhoto(tools: tools, photo: placed.photo, width: 34, height: 34).clipShape(.rect(cornerRadius: 6))
                            Text(caption.isEmpty ? field.add : caption).font(.ui(size: 13)).foregroundStyle(caption.isEmpty ? .secondary : .primary).lineLimit(2)
                            Spacer(minLength: 0)
                            if tools.isLocked(field) { SmallLock().padding(.trailing, 4) }
                        }
                        .padding(4).background { Ground(RoundedRectangle(cornerRadius: 10), field == tools.field ? 0.12 : 0.05) }  // the one "Suggest" is for
                        .overlay { if isTyped { RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 1.5) } }.contentShape(.rect)
                    }
                    .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 10)).accessibilityLabel(asExtra(caption.isEmpty ? field.add : field.name, tools.isLocked(field))).accessibilityValue(caption.isEmpty ? tools.model.day(of: placed.photo) ?? "" : caption)
                }
            }
        }
        // The half of a row at the end says that there are more. A bar of its own would take room beside that of the whole list.
        .scrollIndicators(.never).scrollEdgeEffectStyle(.soft, for: .all).frame(height: min(Double(page.placed.count) * 46 - 4, 157))
        .onAppear { if case .caption(_, let photo) = tools.field { list.scrollTo(photo) } }
        .onChange(of: tools.field) { if case .caption(_, let photo) = tools.field { withAnimation(tools.stage.reduceMotion ? nil : .snappy(duration: 0.22)) { list.scrollTo(photo) } } } }
    }

    private func setting(_ field: Field) -> some View {
        let sizes = tools.sizes(of: field), printed = tools.printedPoints(of: field)
        return VStack(spacing: isDense ? 8 : 10) {
            if tools.side == nil, field.part != .notes, tools.scope != .page { reach.font(.ui(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) }
            HStack(spacing: 8) {
                Text("A").font(.ui(size: 10, weight: .semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                Slider(value: Binding(get: { clamp(tools.drawnPoints(of: field), sizes.lowerBound, sizes.upperBound) }, set: { tools.resize(field, to: clamp($0.rounded(), sizes.lowerBound, sizes.upperBound)) }), in: sizes) { Text("Size") } onEditingChanged: { if !$0 { tools.endResizing() } }
                    .labelsHidden().controlSize(.small).accessibilityLabel("Size").accessibilityValue("\(printed) pt")
                Text("A").font(.ui(size: 16, weight: .semibold)).foregroundStyle(.secondary).accessibilityHidden(true)
                Button { tools.keep(.text(field, .size(nil))) } label: { Text("\(printed) pt").font(.ui(size: 11, weight: .medium)).monospacedDigit().lineLimit(1).foregroundStyle(tools.style(of: field).size == nil ? .secondary : .primary).frame(width: ui(48), alignment: .trailing).contentShape(.rect) }
                    .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 6)).help("Back to the automatic size").accessibilityLabel("Automatic size")
            }
            // While it is typed, and beside a note, the page says so itself.
            if tools.typing != field, field.part != .notes, tools.isCut(field) { CutWords(field: field).frame(maxWidth: .infinity, alignment: .leading) }
            HStack(spacing: 0) {
                ForEach(TextStyle.Align.allCases, id: \.self) { align in symbol(.text(field, .align(align)), align.name, align.icon) }
                Spacer(minLength: 0)
            }
            if case .title = field {
                HStack(spacing: 0) { ForEach(Page.TitlePlace.allCases, id: \.self) { place in symbol(.titlePlace(place), place.name, place.icon, word: place.word).frame(maxWidth: .infinity) } }
            }
            if case .coverTitle = field { CoverPlaces(tools: tools) }
            HStack(spacing: 0) {
                dot(field, nil)
                ForEach(TextStyle.Colour.allCases, id: \.self) { colour in Spacer(minLength: 0); dot(field, colour) }
            }
        }
        .padding(.horizontal, 4)
    }
    /// Where size, colour and font go, as the menu at the top says; the words themselves are only for the selected page.
    private var reach: Text {
        if tools.scope == .book { return Text("Size, colour and font are for the whole book.") }
        return tools.model.year.own == nil ? Text("Size, colour and font are for the whole month.") : Text("Size, colour and font are for the whole chapter.")
    }
    private func symbol(_ choice: Choice, _ name: LocalizedStringResource, _ icon: String, word: LocalizedStringResource? = nil) -> some View { ChoiceSymbol(tools: tools, choice: choice, name: name, icon: icon, word: word) }
    private func dot(_ field: Field, _ colour: TextStyle.Colour?) -> some View {
        let choice = Choice.text(field, .colour(colour)), isOn = tools.isChosen(choice), name = colour?.name ?? String(localized: "Automatic Colour")
        return Button { tools.keep(choice) } label: {
            ZStack {
                if let colour { Circle().fill(Color(cgColor: .ink(colour.ink))).overlay { Circle().strokeBorder(.primary.opacity(0.18), lineWidth: 1) } }
                else { Circle().strokeBorder(.secondary, lineWidth: 1.2).overlay { Text("A").font(.ui(size: 10, weight: .bold)).foregroundStyle(.secondary) } }
            }
            .frame(width: ui(20), height: ui(20)).padding(3).overlay { if isOn { Circle().strokeBorder(.tint, lineWidth: 2) } }.contentShape(.circle)
        }
        .buttonStyle(.plain).onHover { tools.hover(choice, $0) }.help(name).accessibilityLabel(name).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The words themselves in every font.
    private func fonts(_ field: Field) -> some View {
        let sample = tools.string(field).sample ?? field.part.name
        let look = tools.side != nil ? tools.model.year.cover.look : tools.page?.appearance ?? .white, plain = tools.note(field)?.plainFont(look) ?? (field.ofCover != nil ? tools.plainFont(of: field) : field.isTitle ? look.titleFont : look.textFont)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 2), spacing: 6) {
            font(field, nil, plain, sample)
            ForEach(TextStyle.Face.allCases, id: \.self) { face in font(field, face, field.isTitle ? face.title : face.text, sample) }
        }
        .padding(.horizontal, 2)
    }
    private func font(_ field: Field, _ face: TextStyle.Face?, _ font: String, _ sample: String) -> some View {
        let choice = Choice.text(field, .face(face)), isOn = tools.isChosen(choice), isTried = tools.tried == choice, name = face?.name ?? String(localized: "Automatic"), label = face?.name ?? String(localized: "Automatic Font")
        return Button { tools.keep(choice) } label: {
            VStack(spacing: 2) {
                Text(sample).font(.custom(font, fixedSize: 18)).lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: .infinity).frame(height: ui(28))
                Text(name).font(.ui(size: 10, weight: .medium)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .background { RoundedRectangle(cornerRadius: 11).fill(.primary.opacity(isTried ? 0.12 : 0.05)) }
            .overlay { if isOn { RoundedRectangle(cornerRadius: 11).strokeBorder(.tint, lineWidth: 2) } }.contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { tools.hover(choice, $0) }.animation(.snappy(duration: 0.18), value: isTried)
        .help(label).accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton).accessibilityAction { tools.keep(choice) }
    }
}

private struct ChoiceSymbol: View {
    let tools: Tools, choice: Choice, name: LocalizedStringResource, icon: String, word: LocalizedStringResource?
    var body: some View { ToolButton(name, icon, word: word, isOn: tools.isChosen(choice)) { tools.keep(choice) }.onHover { tools.hover(choice, $0) } }
}
/// Where the title of the cover stands, on the designs that leave it open.
struct CoverPlaces: View {
    let tools: Tools
    var body: some View {
        let places = tools.model.year.cover.design.places
        if !places.isEmpty {
            HStack(spacing: 0) { ForEach(Cover.Place.allCases.filter(places.contains), id: \.self) { place in ChoiceSymbol(tools: tools, choice: .coverPlace(place), name: place.name, icon: place.icon, word: place.word).frame(maxWidth: .infinity) } }
        }
    }
}

extension String {
    /// The first few words, for a tile with a font: whole ones, and of "Lake · 3–9 July" only the lake. nil when there are none.
    var sample: String? {
        let line = split(separator: "\n").first.map(String.init) ?? "", start = line.components(separatedBy: " · ")[0]
        var words = ""
        for word in start.split(separator: " ") {
            if !words.isEmpty, words.count + 1 + word.count > 12 { break }
            if !words.isEmpty { words += " " }
            words += String(word)
        }
        while let last = words.last, ",;:–-".contains(last) { words.removeLast() }
        words = words.trimmingCharacters(in: .whitespaces)
        return words.isEmpty ? nil : words
    }
}

// MARK: On the page

/// While a text is typed: the way to its fonts, and whether the end still fits.
struct TextControl: View {
    let tools: Tools, field: Field
    var body: some View {
        HStack(spacing: 8) {
            if tools.open != .text {
                Button { tools.show(.text) } label: { Label("Style", systemImage: "textformat").font(.ui(size: 13, weight: .semibold)).padding(.horizontal, ui(14)).frame(height: ui(36)).contentShape(.capsule) }
                    .buttonStyle(.plain).pointed(Capsule()).glassEffect(.regular.interactive(), in: .capsule).help("Font, size, colour and place")
            }
            if tools.isCut(field) { CutNote(field: field) }
        }
    }
}

struct CutNote: View {
    let field: Field
    var body: some View {
        CutWords(field: field).padding(.horizontal, ui(12)).frame(height: ui(30)).glassEffect(.regular, in: .capsule)
    }
}
/// The same in the side bar, without the glass.
private struct CutWords: View {
    let field: Field
    var body: some View {
        HStack(spacing: 6) { Circle().fill(.orange).frame(width: 7, height: 7); Text("The end is not printed") }
            .font(.ui(size: 12, weight: .medium)).help("Shorten the text or make it smaller")
            .accessibilityElement(children: .combine).accessibilityLabel("Too long: \(field.name). The end is not printed.")
    }
}
