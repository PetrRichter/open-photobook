import BookCore
import SwiftUI

/// Every photo in Apple Photos, for the side bar: by chapter of the book, by date, or by album, as it is sorted there.
@MainActor @Observable final class Browser {
    enum Place: Hashable { case book, chapter(Int), year(Int), month(Int, Int), album(Album) }
    struct Row: Identifiable { let id: String, name: String, icon: String, place: Place?, children: [Row] }

    @ObservationIgnored private unowned let tools: Tools
    /// What was chosen; nil follows the chapter that is open.
    private(set) var chosen: Place?
    private(set) var photos: [Photo] = []
    /// The list of places is open.
    var isChoosing = false { didSet { if !isChoosing { words = "" } } }
    /// What is searched for among the albums.
    var words = ""
    /// The search field has the keys.
    var isTyped = false
    var hasSearch: Bool { model.folders.flatMap(\.albums).count >= AlbumSearch.least }
    var unfolded: Set<String> = []
    var onlyNew = false
    private(set) var isLoading = false
    /// Where the photos in the list come from.
    private var listed: Place?
    /// The list still shows another album. A chapter follows the open page and would blink with every turn.
    var isOld: Bool { if case .book = place { false } else if case .chapter = place { false } else { isLoading && listed != place } }
    /// The photo under the pointer.
    var pointed: String?

    init(_ tools: Tools) { self.tools = tools }
    private var model: BookModel { tools.model }

    /// The open chapter, or for the cover the whole book.
    var place: Place { chosen ?? open }
    /// A photo that is dragged takes the selection off its page, and the double page stays open.
    private var open: Place {
        let stage = tools.stage
        return (tools.month ?? stage.scene.pages.first { $0.spread == stage.focused.spread }?.month).map { .chapter($0) } ?? .book
    }
    func choose(_ place: Place) {
        chosen = place == open ? nil : place
        withAnimation(tools.stage.barSpring) { isChoosing = false }
    }
    /// Another book has other chapters.
    func bookChanged() { switch chosen { case .chapter, .book: chosen = nil; default: break } }

    func name(_ place: Place) -> String {
        switch place {
        case .book: String(localized: "This Book")
        case .chapter(let number): model.year.name(number)
        case .year(let year): String(year)
        case .month(let year, let month): monthTitle(year: year, month: month)
        case .album(let album): album.name.trimmingCharacters(in: .whitespaces)
        }
    }

    /// Everything that can be chosen.
    var rows: [Row] {
        let year = model.year, chapters = year.numbers.filter { !(model.offered[$0]?.isEmpty ?? true) || year.month($0) != nil }
        let dates = (model.years ?? []).map { year in
            Row(id: "year \(year)", name: String(year), icon: "calendar", place: .year(year), children: (1...12).map { Row(id: "month \(year) \($0)", name: monthNames[$0 - 1], icon: "calendar", place: .month(year, $0), children: []) })
        }
        return [Row(id: "book", name: String(localized: "This Book"), icon: "book", place: .book, children: chapters.map { Row(id: "chapter \($0)", name: year.name($0), icon: "book", place: .chapter($0), children: []) }),
                Row(id: "dates", name: String(localized: "By Date"), icon: "calendar", place: nil, children: dates)] + albums
    }
    private var albums: [Row] {
        func row(_ album: Album) -> Row { Row(id: album.id, name: name(.album(album)), icon: album.isFolder ? "folder" : "rectangle.stack", place: .album(album), children: (album.children ?? []).map(row)) }
        return model.folders.map(row)
    }
    /// The rows in sight, what is in something after it; while something is searched for only albums.
    var shown: [(item: Row, depth: Int)] { rowsInSight(isSearching ? albums : rows, sought, name: \.name, inside: \.children, isUnfolded: { self.unfolded.contains($0.id) }) }
    private var sought: String { hasSearch ? words.trimmingCharacters(in: .whitespaces) : "" }
    var isSearching: Bool { !sought.isEmpty }

    func load() async {
        let place = place, year = model.year, offered = model.offered, gone = model.gone
        func inBook(_ number: Int) -> [Photo] { (offered[number] ?? []) + (year.month(number).map { $0.pages.flatMap(\.placed).map(\.photo) + $0.aside.filter { !gone.contains($0.id) } } ?? []) }
        isLoading = true
        await model.readFavourites()
        var found: [Photo] = []
        switch place {
        case .book: found = year.numbers.flatMap(inBook)
        case .chapter(let number): found = inBook(number)
        case .year(let number): if let time = yearSpan(number) { found = await model.library.photos(from: time.start, to: time.end) }
        case .month(let number, let month): if let time = yearSpan(number, month: month) { found = await model.library.photos(from: time.start, to: time.end) }
        case .album(let album): for album in album.albums { found += await model.library.photos(in: album.id); if Task.isCancelled { return } }
        }
        if Task.isCancelled { return }
        // An album can hold many thousands, too many for the main thread.
        let all = found, sorted = await Task.detached(priority: .userInitiated) {
            var seen: Set<String> = []
            return all.filter { seen.insert($0.id).inserted }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }
        }.value
        if Task.isCancelled { return }
        await model.learnClocks(of: sorted)
        if Task.isCancelled { return }
        photos = sorted; listed = place
        isLoading = false
    }
}

extension YearBook {
    /// The number of the page each photo is on, as the app names pages everywhere.
    var pageNumbersOfPhotos: [String: Int] {
        let first = firstNumber
        return Dictionary(pages.enumerated().flatMap { i, page in page.placed.map { ($0.id, i + first) } }) { a, _ in a }
    }
}
/// The side bar's photos: where they come from on top, below it the photos, three in a row.
struct PhotosTab: View {
    let tools: Tools
    private var browser: Browser { tools.browser }

    var body: some View {
        let year = tools.model.year, pages = year.pageNumbersOfPhotos  // looked up once for all
        let photos = browser.onlyNew ? browser.photos.filter { pages[$0.id] == nil } : browser.photos
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Button { withAnimation(tools.stage.barSpring) { browser.isChoosing.toggle() } } label: {
                    HStack(spacing: 6) {
                        Text(browser.name(browser.place)).font(.ui(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.down").font(.ui(size: 9, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(browser.isChoosing ? 180 : 0))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).frame(height: ui(32)).background { Ground(Capsule(), 0.07) }.contentShape(.capsule)
                }
                .buttonStyle(.plain).pointed(Capsule()).accessibilityLabel("Photos from").accessibilityValue(browser.name(browser.place)).help("Choose an album, a month or a year")
                Toggle(isOn: Binding(get: { browser.onlyNew }, set: { browser.onlyNew = $0 })) { Text("Not in Book").font(.ui(size: 12, weight: .medium)).lineLimit(1).fixedSize().padding(.horizontal, ui(11)).frame(height: ui(32)).background { Ground(Capsule(), browser.onlyNew ? 0.14 : 0.07) }.contentShape(.capsule) }
                    .toggleStyle(.button).buttonStyle(.plain).pointed(Capsule()).foregroundStyle(browser.onlyNew ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).accessibilityLabel("Hide Photos in the Book").help("Hide photos that are in the book")
            }
            ZStack(alignment: .top) {
                if browser.isChoosing {
                    places.transition(tools.stage.reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                } else { grid(photos, pages).transition(.opacity) }
            }
            .frame(maxHeight: .infinity).clipped().besideItsBar()
            PhotosHint(tools: tools, pages: pages)
        }
        .task(id: Asked(place: browser.place, book: year.year, arrivals: tools.model.arrivals)) { await browser.load() }
        .onChange(of: year.year) { browser.bookChanged() }
    }
    private var places: some View {
        @Bindable var browser = self.browser
        let shown = browser.shown
        return VStack(spacing: 6) {
            if browser.hasSearch { AlbumSearch(words: $browser.words, isTyped: $browser.isTyped).onExitCommand { _ = tools.back() }.onDisappear { tools.stage.takeKeysBack() }.asWideAsTheRest() }
            if shown.isEmpty { Missing("No album has this name").asWideAsTheRest() } else {
                ScrollView { LazyVStack(spacing: 0) { ForEach(shown, id: \.item.id) { PlaceRow(row: $0.item, depth: $0.depth, browser: browser) } }.wideInItsList() }.scrollEdgeEffectStyle(.soft, for: .all)
            }
        }
    }
    private struct Asked: Equatable { let place: Browser.Place, book, arrivals: Int }

    @ViewBuilder private func grid(_ photos: [Photo], _ pages: [String: Int]) -> some View {
        if photos.isEmpty {
            Group { if browser.isLoading { ProgressView().controlSize(.small) } else { Text(browser.photos.isEmpty ? "No photos here" : "All of them are in the book").font(.ui(size: 13)).foregroundStyle(.secondary) } }
                .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.trailing, Rail.scroller)
        } else {
            let papers = Set(tools.model.year.months.flatMap { $0.leftOut?.useful ?? [] })
            let air = 4.0, side = (Rail.inner - 8 - 2 * air) / 3  // air: a photo grows under the pointer, and a list cuts off what reaches over its edge
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(side), spacing: 4), count: 3), spacing: 4) {
                        ForEach(photos) { BrowserPhoto(tools: tools, photo: $0, page: pages[$0.id], isPaper: papers.contains($0.id), side: side) }
                    }
                    .padding(air).wideInItsList()
                }
                .disabled(browser.isOld).opacity(browser.isOld ? 0.35 : 1).overlay { if browser.isOld { ProgressView().controlSize(.small) } }.animation(.easeInOut(duration: 0.2), value: browser.isOld)
                .scrollIndicators(.automatic).scrollEdgeEffectStyle(.soft, for: .all)
                .onChange(of: browser.photos.first?.id, initial: true) { if let id = tools.selectedPhoto?.photo.id { scroll.scrollTo(id, anchor: .center) } }
            }
        }
    }
}

/// What a click does. By itself, so that the pointer over the photos does not have the whole list worked out anew.
private struct PhotosHint: View {
    let tools: Tools, pages: [String: Int]
    var body: some View { Text(words).font(.ui(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(2).frame(maxWidth: .infinity) }

    private var words: LocalizedStringKey {
        if tools.browser.isChoosing { return tools.model.photoFolder == nil ? "Everything in Apple Photos" : "Everything in your folder" }
        if tools.side == .spine { return "The spine has no photo" }
        if tools.side != nil { return "Click a photo for the cover" }
        // One that is on another page leaves it.
        let isOnPage = tools.selectedPhoto?.home.page != nil
        if let photo = tools.browser.pointed, let number = pages[photo], tools.page?.placed.contains(where: { $0.id == photo }) != true {
            return isOnPage ? "On page \(number): a click swaps the two" : "On page \(number): a click moves it here"
        }
        return isOnPage ? "Click a photo to replace the selected one" : "Click or drag a photo onto the page"
    }
}

private struct BrowserPhoto: View {
    let tools: Tools, photo: Photo, page: Int?, isPaper: Bool, side: Double
    @State private var isHovered = false
    @State private var isHeld = false

    var body: some View {
        let isSelected = tools.stage.focused.photo?.photo == photo.id, isFavourite = tools.model.favourites.contains(photo.id)
        let mark: Text = isFavourite ? Text("Favourite") : isPaper ? Text("Receipt or document") : Text(verbatim: "")
        SmallPhoto(tools: tools, photo: photo, width: side, height: side).heart(isFavourite).paper(isPaper && !isFavourite).clipShape(.rect(cornerRadius: 6))
            .overlay(alignment: .bottomTrailing) {
                if let page { Text("\(page)").font(.ui(size: 10, weight: .bold)).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 5).frame(height: 16).background(.black.opacity(0.55), in: .capsule).padding(4) }
            }
            .overlay { if isSelected { RoundedRectangle(cornerRadius: 6).strokeBorder(.tint, lineWidth: 3) } }
            .opacity(isHeld ? 0.3 : 1).scaleEffect(isHovered && !isHeld ? 1.05 : 1).zIndex(isHovered ? 1 : 0).animation(tools.stage.reduceMotion ? nil : .snappy(duration: 0.18), value: isHovered)
            .contentShape(.rect).onHover { isOver in
                isHovered = isOver
                if isOver { tools.browser.pointed = photo.id } else if tools.browser.pointed == photo.id { tools.browser.pointed = nil }
            }
            .onDisappear { if tools.browser.pointed == photo.id { tools.browser.pointed = nil } }  // no pointer leaves what is gone
            .gesture(DragGesture(minimumDistance: 5, coordinateSpace: .named("stage")).onChanged { drag in
                if !isHeld { isHeld = true; tools.pickUp(photo, at: drag.location) }
                tools.stage.moveDrag(to: drag.location)
            }.onEnded { _ in isHeld = false; tools.stage.drop() })
            .onTapGesture { tools.use(photo) }
            .contextMenu { toItsPage }
            .focusable(interactions: .activate).onKeyPress(keys: [.return, .space], phases: .down) { _ in tools.use(photo); return .handled }
            .accessibilityElement().accessibilityLabel(name).accessibilityValue(mark).accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton).accessibilityAction { tools.use(photo) }
            .accessibilityActions { toItsPage }
            .help(name)
    }
    /// A click changes the book; this only goes there.
    @ViewBuilder private var toItsPage: some View { if page != nil { Button("Show on Its Page", systemImage: "book.pages") { tools.showOnItsPage(photo) } } }
    private var name: String {
        let day = tools.model.day(of: photo)
        if let page { return day.map { String(localized: "Photo, \($0), page \(page)") } ?? String(localized: "Photo, on page \(page)") }
        return day.map { String(localized: "Photo, \($0), not in the book") } ?? String(localized: "Photo, not in the book")
    }
}

private struct PlaceRow: View {
    let row: Browser.Row, depth: Int, browser: Browser
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        let isOpen = browser.unfolded.contains(row.id), canUnfold = !row.children.isEmpty && !browser.isSearching, isChosen = row.place == browser.place
        HStack(spacing: 2) {
            Button { fold(isOpen) } label: {
                Image(systemName: "chevron.right").font(.ui(size: 10, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 18, height: ui(32)).contentShape(.rect)
            }
            .opacity(canUnfold ? 1 : 0).disabled(!canUnfold).accessibilityHidden(!canUnfold).accessibilityLabel(isOpen ? "Close \(row.name)" : "Open \(row.name)")
            Button { if let place = row.place { browser.choose(place) } else { fold(isOpen) } } label: {
                HStack(spacing: 7) {
                    Image(systemName: row.icon).font(.ui(size: 12)).foregroundStyle(isChosen ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary)).frame(width: 18)
                    Text(row.name).font(.ui(size: 13, weight: isChosen ? .semibold : .medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .frame(height: ui(32)).contentShape(.rect)
            }
            .accessibilityLabel(row.name).accessibilityAddTraits(isChosen ? .isSelected : [])
        }
        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 8)).padding(.leading, Double(depth) * 14)
    }
    private func fold(_ isOpen: Bool) { withAnimation(isCalm ? nil : Rail.spring) { if isOpen { browser.unfolded.remove(row.id) } else { browser.unfolded.insert(row.id) } } }
}
