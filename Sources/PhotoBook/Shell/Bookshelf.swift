import BookCore
import SwiftUI

/// All books at the left of the window, as they stand on a shelf, and the form for a new one. It unfolds from the book's name at the top.
struct Bookshelf: View {
    static var width: Double { ui(452) }
    let model: BookModel, stage: Stage
    /// How high the window is.
    @State private var high = 900.0

    var body: some View {
        let shelf = stage.shelf, isCalm = stage.reduceMotion
        ZStack(alignment: .topLeading) {
            if shelf.door.shown != nil {
                // A click beside it folds it away.
                Color.black.opacity(0.08).contentShape(.rect).onTapGesture { shelf.close() }.through(shelf.door).id(shelf.door.openings).transition(.opacity).accessibilityHidden(true)
                Group {
                    if shelf.isNew, shelf.isChoosingSize { NewBookSize(stage: stage).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                    else if shelf.isNew { NewBook(model: model, stage: stage, isLow: high < ui(760), isTight: high < ui(660)).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                    else if shelf.showsVersions { Versions(model: model, stage: stage).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                    else if shelf.showsChapters { Chapters(model: model, stage: stage).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                    else if let use = shelf.use { ChapterPhotos(model: model, stage: stage, use: use).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                    else { AllBooks(model: model, stage: stage).transition(isCalm ? .opacity : .move(edge: .leading).combined(with: .opacity)) }
                }
                .frame(width: Self.width).frame(maxHeight: .infinity, alignment: .top).clipShape(.rect(cornerRadius: 26))
                // The covers need a calm ground, whatever lies under the glass. They stand before it, as the guide's card does.
                .background { RoundedRectangle(cornerRadius: 26).fill(.background.opacity(0.6)) }
                .background { Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 26)) }
                .onExitCommand { shelf.close() }
                // It lies on top: VoiceOver does not wander into the bars behind it.
                .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal)
                .padding(.leading, 12).padding(.top, max(58, ui(TopBar.height) + 18)).padding(.bottom, 20)
                .through(shelf.door).id(shelf.door.openings).transition(isCalm ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: Double.self) { Double($0.size.height) } action: { high = $0 }
        // While it leaves it still lies over the whole window, and would take the next click for itself.
        .allowsHitTesting(shelf.isOpen)
    }
}

/// VoiceOver begins here when a panel opens, or nobody would hear that it is there.
private struct HeardFirst: ViewModifier {
    @AccessibilityFocusState private var isFocused: Bool
    func body(content: Content) -> some View {
        content.accessibilityFocused($isFocused).task { try? await Task.sleep(for: .milliseconds(400)); isFocused = true }  // once it stands there
    }
}

/// The name of a panel, with the way back and out.
private struct PanelHead: View {
    let title: LocalizedStringKey, book: String?, before: LocalizedStringKey, shelf: BookShelf, back: () -> Void
    init(_ title: LocalizedStringKey, of book: String? = nil, backTo before: LocalizedStringKey, shelf: BookShelf, back: @escaping () -> Void) {
        self.title = title; self.book = book; self.before = before; self.shelf = shelf; self.back = back
    }
    var body: some View {
        HStack(spacing: 6) {
            Button(action: back) { Image(systemName: "chevron.left").font(.ui(size: 14, weight: .semibold)).frame(width: ui(28), height: ui(28)).contentShape(.rect) }
                .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 8)).accessibilityLabel(Text(before)).help(Text(before))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                if let book { Text(book).font(.ui(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
            }
            Spacer()
            CloseButton { shelf.close() }
        }
        .padding(.leading, -6)
    }
}

private struct AllBooks: View {
    static var side: Double { ui(126) }
    let model: BookModel, stage: Stage

    var body: some View {
        let shelf = stage.shelf, years = model.years ?? []
        VStack(spacing: 0) {
            HStack {
                Text("Your Books").font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader).modifier(HeardFirst())
                Spacer()
                CloseButton { shelf.close() }
            }
            .padding(.leading, 20).padding(.trailing, 14).padding(.top, 14).padding(.bottom, 4)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    grid {
                        NewCard(side: Self.side, isLocked: shelf.isNewLocked) { shelf.open() }.disabled(!model.canChange)
                        ForEach(model.books) { card($0.number, $0) }
                        ForEach(years.filter(shelf.started.contains), id: \.self) { card($0, nil) }
                    }
                    let waiting = years.filter { !shelf.started.contains($0) }
                    if !waiting.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.photoFolder == nil ? "Years in Apple Photos" : "Years in your folder").font(.ui(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader)
                            Text("Click a year to make its book.").font(.ui(size: 12)).foregroundStyle(.secondary)
                        }
                        .padding(.top, 8)
                        grid { ForEach(waiting, id: \.self) { card($0, nil) } }
                    }
                }
                // Not centred: a scroll bar that always shows takes its room at the right, and everything stays under the heading.
                .padding(.leading, 20).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8).padding(.bottom, 16)
            }
            .scrollEdgeEffectStyle(.soft, for: .all).frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                Button("Bring In Books…") { shelf.bringIn() }.disabled(!model.canChange).help("Books that another copy of this app has saved")
                if let gone = model.canBringBack { Button("Bring Back “\(gone.name)”") { shelf.bringBack() }.lineLimit(1).disabled(!model.canChange) }
                Spacer(minLength: 0)
            }
            .buttonStyle(PanelButton(isProminent: false, height: 30)).padding(.horizontal, 20).padding(.top, 12)
            Text("Your books are saved automatically on this Mac.").font(.ui(size: 11)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 12)
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Your Books")
    }
    private func grid(@ViewBuilder _ content: () -> some View) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(Self.side), spacing: (Bookshelf.width - 40 - 3 * Self.side) / 2, alignment: .bottom), count: 3), alignment: .leading, spacing: 20, content: content)
    }
    private func card(_ number: Int, _ own: OwnBook?) -> some View { BookCard(model: model, stage: stage, number: number, own: own, side: Self.side).id(number) }
}

/// The first place on the shelf is free.
private struct NewCard: View {
    let side: Double, isLocked: Bool, action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(isHovered ? 0.2 : 0.11))
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(.tint.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
                    .overlay { Image(systemName: "plus").font(.ui(size: 34, weight: .light)).foregroundStyle(.tint) }
                    .overlay(alignment: .bottomTrailing) { if isLocked { SmallLock(size: 11).padding(ui(9)) } }
                    .frame(width: side, height: side)
                BookWords(title: Text("New Book"), detail: Text("A trip, albums, any days"))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.animation(.easeOut(duration: 0.15), value: isHovered)
        .accessibilityElement(children: .ignore).accessibilityLabel(asExtra(String(localized: "New Book"), isLocked)).accessibilityAddTraits(.isButton).accessibilityAction { action() }
    }
}

private struct BookWords: View {
    let title: Text, detail: Text
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            title.font(.ui(size: 13, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            detail.font(.ui(size: 11)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
        }
    }
}

private struct BookCard: View {
    let model: BookModel, stage: Stage, number: Int, own: OwnBook?, side: Double
    @State private var isHovered = false

    var body: some View {
        let shelf = stage.shelf, isOpen = model.year.year == number, glance = shelf.glances[number], name = own?.name ?? String(number)
        VStack(alignment: .leading, spacing: 8) {
            Button { shelf.choose(number) } label: {
                Group {
                    if let glance { StandingBook(book: glance.book, photos: glance.photos, side: side, isLifted: isHovered && !stage.reduceMotion) { shelf.picture($0) } }
                    else { RoundedRectangle(cornerRadius: 3).fill(.primary.opacity(0.06)).frame(width: side, height: side) }
                }
                .frame(width: side, height: side, alignment: .bottom).contentShape(.rect)
            }
            .buttonStyle(.plain).disabled(!canOpen).accessibilityLabel(name).accessibilityValue(detail(glance, isOpen)).accessibilityAddTraits(isOpen ? .isSelected : [])
            HStack(spacing: 2) {
                BookWords(title: Text(name), detail: detail(glance, isOpen)).accessibilityHidden(true)
                Spacer(minLength: 0)
                if hasMore {
                    Menu { actions } label: { Image(systemName: "ellipsis").font(.ui(size: 13, weight: .bold)).foregroundStyle(.secondary).frame(width: ui(24), height: ui(28)).contentShape(.rect) }
                        .menuStyle(.button).buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 6)).menuIndicator(.hidden).fixedSize().accessibilityLabel("More about “\(name)”")
                }
            }
        }
        .onHover { isHovered = $0 }.animation(.smooth(duration: 0.3), value: isHovered)
        .contextMenu { if hasMore { actions } }
        .task { await shelf.look(at: number) }
        .onChange(of: own?.name) { Task { await shelf.look(at: number) } }
    }
    /// A year that only waits in Apple Photos has nothing to say yet.
    private var hasMore: Bool { own != nil || stage.shelf.started.contains(number) || stage.shelf.kept.contains(number) }
    /// While pages are made or files are written the open book stays open.
    private var canOpen: Bool { model.canChange || model.year.year == number }
    @ViewBuilder private var actions: some View {
        Button("Versions…") { stage.shelf.showVersions(of: number) }.disabled(!canOpen)
        if own == nil, stage.shelf.started.contains(number) { Button("Start Over…") { stage.shelf.ask(toStartOver: number) }.disabled(!model.canChange) }
        if let own {
            Button("Chapters…") { stage.shelf.showChapters(of: number) }.disabled(!model.canChange)
            Button("Rename…") { stage.shelf.ask(toRename: own) }.disabled(!canOpen)
            Button("Delete…") { stage.shelf.ask(toDelete: own) }.disabled(!model.canChange || (model.years ?? []).count + model.books.count < 2)
        }
    }
    private func detail(_ glance: BookModel.Glance?, _ isOpen: Bool) -> Text {
        guard let glance else { return Text(verbatim: " ") }
        let count = glance.book.pages.isEmpty ? Text("\(glance.count) photos") : Text("\(glance.book.pages.count) pages")
        return isOpen ? Text("Open now").foregroundStyle(.tint) : count
    }
}

/// A closed book, a little open under the pointer. Without pages it is its photos.
private struct StandingBook: View {
    let book: YearBook, photos: [Photo], side: Double, isLifted: Bool, picture: (Photo) -> CGImage?

    var body: some View {
        let width = side / max(1, book.tall), height = width * book.tall
        ZStack {
            if photos.isEmpty {
                // The pages, seen when the cover lifts.
                RoundedRectangle(cornerRadius: 2).fill(.white).overlay(alignment: .leading) { LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .leading, endPoint: .trailing).frame(width: width * 0.3) }
                    .padding(.vertical, 1.5).padding(.trailing, 1.5)
                SmallPage(coverOf: book, width, picture)
                    .overlay(alignment: .leading) { LinearGradient(colors: [.black.opacity(0.16), .white.opacity(0.14), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 7) }
                    .clipShape(.rect(cornerRadius: 2))
                    .rotation3DEffect(.degrees(isLifted ? -24 : 0), axis: (0, 1, 0), anchor: .leading, perspective: 0.5)
            } else { Mosaic(photos: photos, side: width, picture: picture).frame(width: width, height: height).scaleEffect(isLifted ? 1.03 : 1) }
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(isLifted ? 0.3 : 0.2), radius: isLifted ? 10 : 5, x: 1, y: isLifted ? 7 : 3)
    }
}

/// Some photos of a year that has no book yet.
private struct Mosaic: View {
    let photos: [Photo], side: Double, picture: (Photo) -> CGImage?
    var body: some View {
        let n = photos.count >= 9 ? 3 : photos.count >= 4 ? 2 : 1, cell = (side - 2 * Double(n - 1)) / Double(n)
        VStack(spacing: 2) {
            ForEach(0..<n, id: \.self) { row in HStack(spacing: 2) { ForEach(0..<n, id: \.self) { Square(image: picture(photos[row * n + $0]), side: cell) } } }
        }
        .clipShape(.rect(cornerRadius: 6)).accessibilityHidden(true)
    }
}
private struct Square: View {
    let image: CGImage?, side: Double
    var body: some View {
        Group { if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill() } else { Color.gray.opacity(0.18) } }.frame(width: side, height: side).clipped()
    }
}

// MARK: Versions

/// The open book as it was at other moments, newest first.
private struct Versions: View {
    let model: BookModel, stage: Stage
    @State private var picked: BookVersion.ID?

    var body: some View {
        let shelf = stage.shelf
        VStack(alignment: .leading, spacing: 14) {
            PanelHead("Versions", of: model.year.title, backTo: "Your Books", shelf: shelf) { shelf.showAll() }
            Text("A version is your whole book as it was at one moment. When you go back to one, today’s book is kept too. The app also keeps one by itself before large changes.")
                .font(.ui(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if shelf.versions.isEmpty {
                Text(model.year.pages.isEmpty ? "Make pages first, then you can keep a version." : "No versions yet").multilineTextAlignment(.center).font(.ui(size: 14, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(shelf.versions) { version in
                            VersionRow(version: version, isPicked: picked == version.id, canGoBack: model.canChange, shelf: shelf) {
                                withAnimation(stage.reduceMotion ? nil : .snappy(duration: 0.2)) { picked = picked == version.id ? nil : version.id }
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all).frame(maxHeight: .infinity)
            }
            Button { shelf.keepVersion() } label: { Text("Keep a Version").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: true, height: 40)).disabled(!model.canKeepVersion)
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 18)
        // The newest one shows at once what can be done with it.
        .onAppear { picked = shelf.versions.first?.id }
        .onChange(of: shelf.versions.first?.id) { picked = shelf.versions.first?.id }
        .accessibilityElement(children: .contain).accessibilityLabel("Versions")
    }
}

/// A click shows the way back.
private struct VersionRow: View {
    let version: BookVersion, isPicked: Bool, canGoBack: Bool, shelf: BookShelf, pick: () -> Void
    @State private var isHovered = false

    var body: some View {
        let date = version.date.formatted(date: .long, time: .shortened)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button(action: pick) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(version.name ?? date).font(.ui(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        HStack(spacing: 10) {
                            if version.name != nil { Text(date) } else if version.isAutomatic { Text("Kept automatically") }
                            Text("\(version.pages) pages")
                        }
                        .font(.ui(size: 12)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(isPicked ? .isSelected : [])
                Menu { actions } label: { Image(systemName: "ellipsis").font(.ui(size: 13, weight: .bold)).foregroundStyle(.secondary).frame(width: ui(24), height: ui(28)).contentShape(.rect) }
                    .menuStyle(.button).buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 6)).menuIndicator(.hidden).fixedSize().accessibilityLabel("More about this version")
            }
            if isPicked { back.buttonStyle(PanelButton(isProminent: false, height: 30)) }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .background { RoundedRectangle(cornerRadius: 14).fill(.primary.opacity(isPicked ? 0.07 : isHovered ? 0.04 : 0)) }
        .onHover { isHovered = $0 }.contextMenu { actions }
    }
    private var back: some View { Button("Go Back to This Version") { shelf.goBack(to: version) }.disabled(!canGoBack) }
    @ViewBuilder private var actions: some View {
        back
        Button("Rename…") { shelf.ask(toRename: version) }
        Button("Delete…") { shelf.ask(toDelete: version) }
    }
}

// MARK: Chapters

/// The chapters of the open book: their names, where their photos come from, and more of them at the end.
private struct Chapters: View {
    let model: BookModel, stage: Stage

    var body: some View {
        let shelf = stage.shelf, year = model.year
        VStack(alignment: .leading, spacing: 14) {
            PanelHead("Chapters", of: year.title, backTo: "Your Books", shelf: shelf) { shelf.showAll() }
            ScrollView {
                LazyVStack(spacing: 2) { ForEach(Array(year.numbers), id: \.self) { ChapterRow(model: model, shelf: shelf, number: $0) } }
            }
            .scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all).frame(maxHeight: .infinity)
            Text("New chapters come at the end of the book.").font(.ui(size: 13)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            Button { shelf.addChapters() } label: { Text("Add Chapters…").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: true, height: 40)).disabled(!model.canChange)
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 18)
        .accessibilityElement(children: .contain).accessibilityLabel("Chapters")
    }
}

private struct ChapterRow: View {
    let model: BookModel, shelf: BookShelf, number: Int
    @State private var isHovered = false

    var body: some View {
        let name = model.year.name(number), pages = model.year.month(number).map { yearPages([$0]).count } ?? 0, album = model.album(of: number)?.name.trimmingCharacters(in: .whitespaces)
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.ui(size: 14, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                HStack(spacing: 10) {
                    if model.lacksAlbum(number) { Label("Its album is gone", systemImage: "exclamationmark.triangle") } else if let album, album != name { Text(album).truncationMode(.middle) }
                    if pages > 0 { Text("\(pages) pages").layoutPriority(1) } else { Text("\(model.loose[number]?.count ?? 0) photos").layoutPriority(1) }
                }
                .font(.ui(size: 12)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            Menu { actions } label: { Image(systemName: "ellipsis").font(.ui(size: 13, weight: .bold)).foregroundStyle(.secondary).frame(width: ui(24), height: ui(28)).contentShape(.rect) }
                .menuStyle(.button).buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 6)).menuIndicator(.hidden).fixedSize().accessibilityLabel("More about “\(name)”")
        }
        .padding(.horizontal, 12).padding(.vertical, 9).contentShape(.rect)
        .background { RoundedRectangle(cornerRadius: 14).fill(.primary.opacity(isHovered ? 0.04 : 0)) }
        .onHover { isHovered = $0 }.contextMenu { actions }
    }
    @ViewBuilder private var actions: some View {
        Button("Rename…") { shelf.ask(toRenameChapter: number) }.disabled(!model.canChange)
        Button("Choose Other Photos…") { shelf.choosePhotos(for: number) }.disabled(!model.canChange)
    }
}

/// Albums or days for the open book.
private struct ChapterPhotos: View {
    let model: BookModel, stage: Stage, use: BookShelf.Use

    var body: some View {
        let shelf = stage.shelf
        VStack(alignment: .leading, spacing: 14) {
            head(shelf)
            PhotoChoice(model: model, shelf: shelf)
            PlanWords(model: model, shelf: shelf)
            Button { shelf.usePhotos() } label: { Text(use == .newChapters ? "Add Chapters" : "Use These Photos").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: true, height: 40)).disabled(!shelf.canMake)
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 18)
        .task(id: shelf.toCount) { await shelf.count() }
        .onDisappear { stage.takeKeysBack() }
        .accessibilityElement(children: .contain)
    }
    @ViewBuilder private func head(_ shelf: BookShelf) -> some View {
        switch use {
        case .newChapters: PanelHead("New Chapters", of: model.year.title, backTo: "Chapters", shelf: shelf) { shelf.showChapters() }
        case .chapter(let number): PanelHead("Which photos?", of: model.year.name(number), backTo: "Chapters", shelf: shelf) { shelf.showChapters() }
        }
    }
}

// MARK: Choosing photos

/// Albums, or a first and a last day.
private struct PhotoChoice: View {
    let model: BookModel, shelf: BookShelf
    /// The list of albums does not scroll by itself: everything around it does.
    var isWhole = false
    /// No line for the question where there is no room: the switch says it to VoiceOver.
    var hasQuestion = true

    var body: some View {
        @Bindable var shelf = self.shelf
        VStack(alignment: .leading, spacing: 8) {
            if shelf.use == nil, hasQuestion { Text("Which photos?").font(.ui(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader) }
            HStack(spacing: 2) { ForEach(BookShelf.Kind.allCases, id: \.self) { kind($0) } }
                .padding(3).background { Capsule().fill(.primary.opacity(0.05)) }.accessibilityElement(children: .contain).accessibilityLabel("Which photos?")
        }
        if shelf.kind == .albums { albums($shelf.words).frame(maxHeight: isWhole ? nil : .infinity) } else {
            VStack(alignment: .leading, spacing: 10) {
                Text("For a trip, choose its first and last day.").font(.ui(size: 13)).foregroundStyle(.secondary)
                day("From", $shelf.from)
                day("To", $shelf.to)
            }
            .font(.ui(size: 14, weight: .medium)).padding(.horizontal, 4)
            if !isWhole { Spacer(minLength: 0) }
        }
    }

    private func day(_ name: LocalizedStringKey, _ date: Binding<Date>) -> some View {
        HStack { Text(name).accessibilityHidden(true); Spacer(); DatePicker(name, selection: date, displayedComponents: .date).labelsHidden() }
    }

    private func kind(_ kind: BookShelf.Kind) -> some View {
        let isOn = shelf.kind == kind
        return Button { shelf.kind = kind } label: {
            Text(kind == .albums ? "Albums" : "Dates").font(.ui(size: 13, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary)
                .frame(maxWidth: .infinity).frame(height: ui(28)).contentShape(.capsule)
                .background { if isOn { Ground(Capsule(), 0.09) } }
        }
        .buttonStyle(.plain).pointed(Capsule(), unless: isOn).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private func albums(_ words: Binding<String>) -> some View {
        let rows = shelf.rows
        if model.folders.isEmpty {
            VStack(spacing: 12) {
                if model.photoFolder == nil {
                    Text("There are no albums in Apple Photos. Choose days instead.").foregroundStyle(.secondary)
                    Button("Dates") { shelf.kind = .dates }.buttonStyle(PanelButton(isProminent: false, height: 30))
                } else { Text("There are no photos in your folder.").foregroundStyle(.secondary) }
            }
            .font(.ui(size: 13)).multilineTextAlignment(.center).frame(maxWidth: .infinity, maxHeight: isWhole ? nil : .infinity).padding(.vertical, isWhole ? 20 : 0)
        } else {
            VStack(spacing: 6) {
                if shelf.hasSearch { AlbumSearch(words: words) }
                if rows.isEmpty { Text("No album has this name").font(.ui(size: 13)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: isWhole ? nil : .infinity).padding(.vertical, isWhole ? 20 : 0) }
                else if isWhole { list(rows) }
                else { ScrollView { list(rows) }.scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all) }
            }
        }
    }
    private func list(_ rows: [(item: Album, depth: Int)]) -> some View {
        LazyVStack(spacing: 0) { ForEach(rows, id: \.item.id) { AlbumRow(album: $0.item, depth: $0.depth, shelf: shelf) } }
    }
}

/// What the choice comes to: chapters by name, photos, about how many pages, and what is not in it.
private struct PlanWords: View {
    /// In a tight window the counts stay in sight, and the details scroll.
    enum Part { case all, counts, details }
    let model: BookModel, shelf: BookShelf
    var part = Part.all

    var body: some View {
        VStack(spacing: 2) {
            if part != .details { counts }
            if part != .counts { details }
        }
        // A text that may get smaller also does so when a list beside it wants its height.
        .foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var counts: some View {
        Text(summary).font(.ui(size: 13)).monospacedDigit().minimumScaleFactor(0.85)
        if let gap { Text(gap).font(.ui(size: 12)).monospacedDigit().minimumScaleFactor(0.85) }
        if let limit { Text(limit).font(.ui(size: 12, weight: .semibold)).foregroundStyle(Color.primary).monospacedDigit().minimumScaleFactor(0.85) }
    }
    @ViewBuilder private var details: some View {
        let names = shelf.plan?.chapters.map(\.name).joined(separator: ", ") ?? ""
        Text(shelf.kind == .dates ? "Videos and screenshots are left out." : "Videos are left out.").font(.ui(size: 11)).minimumScaleFactor(0.85)
        // Its line is always there, so that nothing jumps while photos are counted; last, where an empty one is only more air. Many names are cut, not small.
        Text(verbatim: names.isEmpty ? " " : names).font(.ui(size: 11)).truncationMode(.tail).help(Text(verbatim: names)).accessibilityHidden(names.isEmpty)
    }

    /// Why the book will not have the number of pages that was wished for, or not all photos: too many photos for it, or too few.
    private var gap: LocalizedStringKey? {
        guard shelf.use == nil, let length = shelf.length, let likely = shelf.likely else { return nil }
        if likely.left > 0 { return "About \(likely.left) photos will wait in the tray" }
        return likely.pages < length ? "There are only photos for about \(likely.pages) pages" : nil
    }
    private var summary: LocalizedStringKey {
        guard let plan = shelf.plan else { return "Looking at photos…" }
        if shelf.isAllTaken { return "All these photos are in the book already." }
        if plan.chapters.isEmpty {
            if shelf.kind == .albums, model.folders.isEmpty { return " " }
            return shelf.kind == .albums && shelf.picked.isEmpty ? shelf.takesOne ? "Choose one album" : "Choose one album or more" : "No photos there"
        }
        // It is only an estimate, and should not look like a count.
        // A wish is no estimate, unless the photos do not come to it.
        let isWished = shelf.use == nil && shelf.length != nil, count = isWished ? shelf.likely?.pages ?? shelf.length ?? plan.pages : plan.pages
        let pages = count < 40 || isWished ? count : Int((Double(count) / 10).rounded()) * 10
        return "\(plan.chapters.count) chapters, \(plan.photos) photos, about \(pages) pages"
    }
    /// What the chosen printer prints, when the book will hardly fit.
    private var limit: LocalizedStringKey? {
        guard shelf.use == nil, let size = shelf.size, let plan = shelf.plan, !plan.chapters.isEmpty, shelf.length != nil || !size.ownPages.contains(plan.pages) else { return nil }
        return "For \(size.printer): \(size.ownPages.lowerBound) to \(size.ownPages.upperBound) pages"
    }
}

// MARK: A new book

/// Its cover grows while the photos, the name and the shape are chosen.
private struct NewBook: View {
    let model: BookModel, stage: Stage
    /// In a low window the list of albums would be a slot of two rows: there everything over the button scrolls.
    let isLow: Bool
    /// In the lowest ones that is not enough: everything stands closer, or no album and no day would be in sight.
    let isTight: Bool
    @FocusState private var hasKeys: Bool

    var body: some View {
        let shelf = stage.shelf, gap = isTight ? 8.0 : 14.0
        // With larger text both days are in sight only without the number of pages under them, which then follows them. Under the albums it would be far away.
        let lengthScrolls = isTight && Reading.shared.isLarge && shelf.kind == .dates
        VStack(alignment: .leading, spacing: gap) {
            PanelHead("New Book", backTo: "Your Books", shelf: shelf) { shelf.showAll() }
            if isLow {
                ScrollView {
                    VStack(alignment: .leading, spacing: gap) {
                        cover(shelf)
                        PhotoChoice(model: model, shelf: shelf, isWhole: true, hasQuestion: !isTight)
                        if lengthScrolls { length(shelf) }
                        if isTight { PlanWords(model: model, shelf: shelf, part: .details) }
                    }
                    .padding(.horizontal, 8).padding(.bottom, 8)
                }
                // Room for the shadow of the cover, which a list cuts off.
                .scrollEdgeEffectStyle(.soft, for: .all).padding(.horizontal, -8).frame(maxHeight: .infinity)
            } else {
                cover(shelf)
                PhotoChoice(model: model, shelf: shelf)
            }
            if !lengthScrolls { length(shelf) }
            PlanWords(model: model, shelf: shelf, part: isTight ? .counts : .all)
            Button { shelf.make() } label: { Text("Make Book").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: true, height: 40)).disabled(!shelf.canMake)
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 18)
        .task(id: shelf.toCount) { await shelf.count() }
        .task(id: shelf.wished) { await shelf.countWish() }
        .onAppear { hasKeys = true }
        .onDisappear { stage.takeKeysBack() }
        .onChange(of: stage.shop.isOpen) { if !stage.shop.isOpen { hasKeys = true } }
        .accessibilityElement(children: .contain).accessibilityLabel("New Book")
    }

    private func length(_ shelf: BookShelf) -> some View {
        LengthPicker(length: Bindable(shelf).length, usual: shelf.plan.flatMap { $0.chapters.isEmpty ? nil : $0.pages }) { shelf.make() }.padding(.horizontal, 4)
    }
    private func cover(_ shelf: BookShelf) -> some View {
        @Bindable var shelf = shelf
        // As high as the three fields beside it.
        let side = ui(isTight ? 138 : 156)
        return HStack(alignment: .center, spacing: 18) {
            StandingBook(book: shelf.draft, photos: [], side: side, isLifted: false) { shelf.picture($0) }.frame(width: side, height: side).accessibilityHidden(true)
                .animation(stage.reduceMotion ? nil : .smooth(duration: 0.25), value: shelf.product)
            VStack(alignment: .leading, spacing: isTight ? 6 : 12) {
                TextField("Name", text: $shelf.name, prompt: (shelf.canMake ? shelf.plan?.name : nil).map { Text($0) } ?? Text("Name"))
                    .textFieldStyle(.plain).font(.ui(size: 15, weight: .semibold)).padding(.horizontal, ui(14)).frame(height: ui(isTight ? 34 : 40))
                    .background { Ground(Capsule(), 0.06) }.focused($hasKeys).onSubmit { shelf.make() }
                ShapePicker(chosen: shelf.shape) { shelf.choose($0) }
                PrintWith(product: shelf.size) { shelf.chooseSize() }
            }
        }
    }
}

/// Where it will be printed, and how large.
private struct NewBookSize: View {
    let stage: Stage

    var body: some View {
        let shelf = stage.shelf
        VStack(alignment: .leading, spacing: 14) {
            PanelHead("Size and Printer", backTo: "New Book", shelf: shelf) { shelf.showForm() }
            SizeChooser(chosen: shelf.size, later: shelf.size == nil ? shelf.shape : nil, isCalm: stage.reduceMotion, choose: { shelf.choose($0) }, wait: { shelf.decideLater($0) })
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 18)
    }
}

private struct AlbumRow: View {
    static var height: Double { ui(46) }
    let album: Album, depth: Int, shelf: BookShelf
    @Environment(\.accessibilityReduceMotion) private var isCalm

    var body: some View {
        let isOpen = shelf.unfolded.contains(album.id), canUnfold = album.isFolder && shelf.sought.isEmpty, hasAll = shelf.hasAll(album), has = shelf.has(album), face = shelf.faces[album.id], isChapter = shelf.isChapter(album)
        HStack(spacing: 6) {
            Button { withAnimation(isCalm ? nil : .snappy(duration: 0.2)) { if isOpen { shelf.unfolded.remove(album.id) } else { shelf.unfolded.insert(album.id) } } } label: {
                Image(systemName: "chevron.right").font(.ui(size: 11, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 20, height: Self.height).contentShape(.rect)
            }
            .opacity(canUnfold ? 1 : 0).disabled(!canUnfold).accessibilityHidden(!canUnfold).accessibilityLabel(isOpen ? "Close \(album.name)" : "Open \(album.name)")
            Button { shelf.pick(album) } label: {
                HStack(spacing: 10) {
                    Square(image: face?.first.flatMap { shelf.picture($0) }, side: ui(36)).clipShape(.rect(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(album.name.trimmingCharacters(in: .whitespaces)).font(.ui(size: 14, weight: .medium)).truncationMode(.middle)
                        if isChapter { Text("In This Book").font(.ui(size: 11)).foregroundStyle(.secondary) }
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    if !album.isFolder, let face { Text(verbatim: "\(face.count)").font(.ui(size: 12)).foregroundStyle(.secondary).monospacedDigit() }
                    if !shelf.takesOne || !album.isFolder { Image(systemName: hasAll ? "checkmark.circle.fill" : has ? "minus.circle.fill" : "circle").font(.ui(size: 18)).foregroundStyle(has ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary)) }
                }
                .padding(.trailing, 6).frame(height: Self.height).contentShape(.rect)
            }
            .accessibilityLabel(album.name).accessibilityValue(value(face?.count, isPart: has && !hasAll)).accessibilityHint(isChapter ? Text("In This Book") : Text(verbatim: "")).accessibilityAddTraits(hasAll ? .isSelected : [])
        }
        .buttonStyle(.plain).pointed(RoundedRectangle(cornerRadius: 8)).padding(.leading, Double(depth) * 16)
        .task(id: shelf.looks) { await shelf.look(into: album) }
    }
    /// The number is that of an album; of a folder only the first album was looked at.
    private func value(_ count: Int?, isPart: Bool) -> Text {
        if album.isFolder { return isPart ? Text("Some albums chosen") : Text(verbatim: "") }
        return count.map { Text("\($0) photos") } ?? Text(verbatim: "")
    }
}
