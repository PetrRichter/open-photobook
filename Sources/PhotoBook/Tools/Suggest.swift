import BookCore
import SwiftUI

extension Page {
    mutating func write(_ words: String, in field: Field) {
        switch field {
        case .title: title = words
        case .text: text = words
        case .caption(_, let photo): if let at = placed.firstIndex(where: { $0.id == photo }) { placed[at].caption = words }
        case .note(_, let id): if var note = note(id) { note.text = words; lay(note) }
        default: break
        }
    }
}
extension Cover {
    mutating func write(_ words: String, in field: Field) {
        switch field { case .subtitle: subtitle = words; case .spine: spine = words; case .back: text = words; default: break }
    }
}

/// Proposes words when asked, from what is known about the photos: where, when, what is on them. Nothing is written without a click, and
/// nothing leaves this Mac: the towns are in the app, and what looks at the photos and finds the words is part of macOS.
@MainActor @Observable final class Suggester {
    @ObservationIgnored private unowned let tools: Tools
    /// What the offers are for; nil while none are asked for.
    private(set) var field: Field?
    private(set) var offers: [String] = []
    private(set) var isThinking = false
    /// There is nothing else to say about these photos.
    private(set) var isAtEnd = false
    /// Where the photos of this text were taken.
    private(set) var place: (field: Field, name: String?)?

    /// From the first and the second source, still to be offered.
    @ObservationIgnored private var plain: [String] = []
    @ObservationIgnored private var written: [String] = []
    @ObservationIgnored private var facts: PageFacts?
    @ObservationIgnored private var offered: Set<String> = []
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var seen: [String: [String]] = [:]

    init(_ tools: Tools) { self.tools = tools }

    /// All towns, in the app; tests bring the file.
    @ObservationIgnored var towns = Bundle.main.url(forResource: "places", withExtension: "bin").flatMap { Places($0) }
    /// Asks Apple's model; tests answer themselves.
    @ObservationIgnored var write: (PageFacts) async -> [String] = { facts in
        guard PageFacts.hasModel(for: appLanguage) else { return [] }
        return (try? await facts.written(in: appLanguage)) ?? []  // one that does not answer is like one that is not there
    }

    // MARK: What is known

    /// The photos a text is about. For the cover some from all over the book.
    func photos(of field: Field) -> [Photo] {
        let year = tools.model.year
        let all = switch field {
        case .caption(let page, let photo): year.page(page)?.placed.filter { $0.id == photo } ?? []
        case .note(let id, _): notePhotos(field, year.shownPage(id))
        default: field.page.map { year.page($0)?.placed ?? [] } ?? year.pages.flatMap(\.placed)
        }
        let most = 16
        return all.count <= most ? all.map(\.photo) : (0..<most).map { all[$0 * all.count / most].photo }
    }
    /// The photo a note lies on most, or else all of its page.
    private func notePhotos(_ field: Field, _ page: Page?) -> [Placed] {
        guard let page, let middle = tools.note(field).map({ page.drawn($0).middle }) else { return [] }
        return page.placed.last { $0.slot.x <= middle.x && middle.x <= $0.slot.x + $0.slot.width && $0.slot.y <= middle.y && middle.y <= $0.slot.y + $0.slot.height }.map { [$0] } ?? page.placed
    }
    /// The chapter of a book of one's own, and the album: the app has written "Album · 3–9 July" over its first page.
    func names(_ field: Field) -> [String] {
        let year = tools.model.year
        guard let id = field.page, let month = year.months.first(where: { $0.pages.contains { $0.id == id } }), let at = month.pages.firstIndex(where: { $0.id == id }) else { return year.own.map { [$0.name] } ?? [] }
        let album = month.pages[...at].last { $0.title.contains(" · ") }?.title.components(separatedBy: " · ").first
        return [album, year.own == nil ? nil : year.name(month.month)].compactMap { $0 }
    }
    private func known(_ field: Field, looking: Bool) async -> PageFacts {
        let library = tools.model.library, towns = towns, known = seen
        // Photos from a folder have the time of the camera's clock, which says by itself whether it was morning.
        let hasMoments = tools.model.photoFolder == nil
        let photos = photos(of: field)
        let all = await withTaskGroup(of: (Int, PhotoFacts, [String]).self) { group in
            for (i, photo) in photos.enumerated() {
                group.addTask {
                    let spot = await library.coordinates(photo.id), town = spot.flatMap { towns?.nearest(latitude: $0.latitude, longitude: $0.longitude) }
                    var things = known[photo.id] ?? []
                    if looking, known[photo.id] == nil, !Task.isCancelled, let image = await library.quick(photo.id, pixels: 600) { things = (try? await thingsSeen(in: image)) ?? [] }
                    return (i, PhotoFacts(date: photo.date, place: town, latitude: spot?.latitude, longitude: hasMoments ? spot?.longitude : nil, seen: things), things)
                }
            }
            var all: [(Int, PhotoFacts, [String])] = []
            for await one in group { all.append(one) }
            return all.sorted { $0.0 < $1.0 }
        }
        if looking, !Task.isCancelled { for (i, _, things) in all { seen[photos[i].id] = things } }
        return PageFacts(field.part == .captions || field.part == .notes && photos.count == 1 ? .caption : field.isTitle || field.part == .notes || field == .subtitle ? .title : .text, all.map(\.1), names: names(field))
    }

    /// Finds the town for "Add Place".
    func findPlace(for field: Field) async {
        let facts = await known(field, looking: false)
        if !Task.isCancelled { place = (field, facts.places.first?.name(in: appLanguage)) }
    }
    /// The text with the town at its end; nil when there is no town or it is there already.
    func withPlace(_ field: Field) -> String? {
        guard let place, place.field == field, let name = place.name else { return nil }
        let now = tools.string(field).trimmingCharacters(in: .whitespaces)
        return now.isEmpty ? name : now.localizedCaseInsensitiveContains(name) ? nil : "\(now), \(name)"
    }

    // MARK: Asking

    /// Other offers for the same text, or the first ones for another.
    func suggest(_ field: Field) {
        if field != self.field { stop(); self.field = field }
        guard !isThinking, !isAtEnd else { return }
        isThinking = true; offers = []
        work = Task { [weak self] in await self?.find(field) }
    }
    func stop() {
        work?.cancel(); work = nil
        field = nil; facts = nil; offers = []; plain = []; written = []; offered = []; isThinking = false; isAtEnd = false
    }

    private func find(_ field: Field) async {
        let facts: PageFacts
        if let known = self.facts { facts = known } else {
            facts = await known(field, looking: true)
            if Task.isCancelled { return }
            self.facts = facts; plain = facts.plain(in: appLanguage)
            offered = [tools.string(field).lowercased()]
        }
        // One of the plain ones at once, and room for what the model finds.
        offer(from: \.plain, upTo: 1)
        var tries = 0
        while written.count < 2, tries < 2 {
            tries += 1
            let new = await write(facts)
            if Task.isCancelled { return }
            for words in new where !offered.contains(words.lowercased()) && !written.contains(words) && !plain.contains(words) { written.append(words) }
            if new.isEmpty { break }
        }
        offer(from: \.written, upTo: 3)
        offer(from: \.plain, upTo: 3)
        isThinking = false
        isAtEnd = offers.isEmpty
    }
    private func offer(from source: ReferenceWritableKeyPath<Suggester, [String]>, upTo count: Int) {
        while offers.count < count, !self[keyPath: source].isEmpty {
            let words = self[keyPath: source].removeFirst()
            if offered.insert(words.lowercased()).inserted { offers.append(words) }
        }
    }
}

// MARK: In the side bar

/// Under a text in the side bar: "Suggest" with its offers, and the town the photos are from.
struct SuggestBar: View {
    let tools: Tools, field: Field

    var body: some View {
        let suggester = tools.suggester, isOpen = suggester.field == field
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                pill(isOpen ? suggester.isThinking ? Text("Thinking…") : Text("More") : Text("Suggest"), isOpen && !suggester.isThinking ? "arrow.clockwise" : "sparkles") { suggester.suggest(field) }
                    .disabled(isOpen && (suggester.isThinking || suggester.isAtEnd))
                    .help(isOpen ? Text("Other suggestions") : Text("Ideas from the place, the date and what is in the photos. Nothing leaves this Mac."))
                if [.title, .captions, .notes].contains(field.part) { addPlace(suggester) }
                Spacer(minLength: 0)
                if isOpen { ToolButton("Close Suggestions", "xmark") { suggester.stop() } }
            }
            .frame(height: ui(32))
            if isOpen { offers(suggester).padding(1).transition(.opacity) }  // the side bar scrolls all of it
        }
        .animation(.snappy(duration: 0.22), value: isOpen).animation(.snappy(duration: 0.22), value: suggester.offers)
        .task(id: [field: suggester.photos(of: field).map(\.id)]) { await suggester.findPlace(for: field) }
        // What was offered for another text or other photos is out of date.
        .onChange(of: [field: suggester.photos(of: field).map(\.id)]) { suggester.stop() }
        .onDisappear { suggester.stop() }
    }

    private func pill(_ name: Text, _ icon: String, isLocked: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) { Image(systemName: icon).font(.ui(size: 11, weight: .semibold)); name.lineLimit(1).minimumScaleFactor(0.7); if isLocked { SmallLock() } }.font(.ui(size: 12, weight: .medium))
                .padding(.horizontal, ui(11)).frame(height: ui(28)).background { Capsule().fill(.primary.opacity(0.07)) }.contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private func addPlace(_ suggester: Suggester) -> some View {
        let words = suggester.withPlace(field), choice = Choice.words(field, words ?? ""), isLocked = tools.isLocked(field)
        return pill(Text("Add Place"), "mappin", isLocked: isLocked) { tools.keep(choice) }
            .onHover { tools.hover(choice, $0 && words != nil) }.disabled(words == nil).accessibilityLabel(asExtra(String(localized: "Add Place"), isLocked))
            .help(words == nil ? Text("There is no place to add") : Text("Add “\(suggester.place?.name ?? "")”, the town nearest to where the photo was taken"))
    }

    /// As the page would set them.
    private var font: Font {
        let look = tools.side != nil ? tools.model.year.cover.look : tools.page?.appearance ?? .white, face = tools.style(of: field).face, size = field.isShort && field.part != .captions ? 17.0 : 14
        if let note = tools.note(field) { return .custom(face?.text ?? note.plainFont(look), fixedSize: 15 * Reading.shared.scale) }
        return .custom(field.isTitle ? face?.title ?? look.titleFont : face?.text ?? look.textFont, fixedSize: size * Reading.shared.scale)
    }

    private func offers(_ suggester: Suggester) -> some View {
        VStack(spacing: 6) {
            if suggester.isAtEnd { Text("These were all for now.").font(.ui(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: ui(32)) }
            ForEach(suggester.offers, id: \.self) { words in
                let choice = Choice.words(field, words), isOn = tools.isChosen(choice), isTried = tools.tried == choice, isLocked = tools.isLocked(choice)
                Button { tools.keep(choice) } label: {
                    HStack(spacing: 6) {  // anyone may look at them, keeping one is an extra
                        Text(words).font(font).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: ui(24), alignment: .leading)
                        if isLocked { SmallLock() }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background { RoundedRectangle(cornerRadius: 11).fill(.primary.opacity(isTried ? 0.12 : 0.05)) }
                    .overlay { if isOn { RoundedRectangle(cornerRadius: 11).strokeBorder(.tint, lineWidth: 2) } }.contentShape(.rect)
                }
                .buttonStyle(.plain).onHover { tools.hover(choice, $0) }.transition(.opacity).accessibilityLabel(asExtra(words, isLocked))
                .accessibilityAddTraits(isOn ? .isSelected : []).help("Click to put it on the page")
            }
            if suggester.isThinking { ForEach(suggester.offers.count..<3, id: \.self) { Waiting(part: $0) } }
        }
    }
}

/// Where an offer is about to be.
private struct Waiting: View {
    let part: Int
    @Environment(\.accessibilityReduceMotion) private var isCalm
    @State private var isBright = false
    var body: some View {
        RoundedRectangle(cornerRadius: 11).fill(.primary.opacity(0.05)).frame(height: ui(40))
            .overlay(alignment: .leading) { Capsule().fill(.primary.opacity(isBright ? 0.16 : 0.07)).frame(width: part == 1 ? 150 : 110, height: 8).padding(.leading, 12) }
            .onAppear { if !isCalm { withAnimation(.easeInOut(duration: 0.7).repeatForever().delay(Double(part) * 0.15)) { isBright = true } } }
            .accessibilityHidden(true)
    }
}
