import BookCore
import SwiftUI

/// All books at the left of the window, as they stand on a shelf, and the form for a new one. It unfolds from the book's name at the top.
struct Bookshelf: View {
    static var width: Double { ui(452) }
    let model: BookModel, stage: Stage

    var body: some View {
        let shelf = stage.shelf, isCalm = stage.reduceMotion
        ZStack(alignment: .topLeading) {
            if shelf.isOpen {
                // A click beside it folds it away.
                Color.black.opacity(0.08).contentShape(.rect).onTapGesture { shelf.close() }.id(shelf.openings).transition(.opacity).accessibilityHidden(true)
                Group {
                    if shelf.isNew, shelf.isChoosingSize { NewBookSize(stage: stage).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                    else if shelf.isNew { NewBook(model: model, stage: stage).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                    else if shelf.showsVersions { Versions(model: model, stage: stage).transition(isCalm ? .opacity : .move(edge: .trailing).combined(with: .opacity)) }
                    else { AllBooks(model: model, stage: stage).transition(isCalm ? .opacity : .move(edge: .leading).combined(with: .opacity)) }
                }
                .frame(width: Self.width).frame(maxHeight: .infinity, alignment: .top).clipShape(.rect(cornerRadius: 26))
                // The covers need a calm ground, whatever lies under the glass. They stand before it, as the guide's card does.
                .background { RoundedRectangle(cornerRadius: 26).fill(.background.opacity(0.6)) }
                .background { Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 26)) }
                .onExitCommand { shelf.close() }
                .padding(.leading, 12).padding(.top, max(58, ui(TopBar.height) + 18)).padding(.bottom, 20)
                .id(shelf.openings).transition(isCalm ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct AllBooks: View {
    static var side: Double { ui(126) }
    let model: BookModel, stage: Stage

    var body: some View {
        let shelf = stage.shelf, years = model.years ?? []
        VStack(spacing: 0) {
            HStack {
                Text("Your Books").font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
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
                            Text("Open one, and its book can be made.").font(.ui(size: 12)).foregroundStyle(.secondary)
                        }
                        .padding(.top, 8)
                        grid { ForEach(waiting, id: \.self) { card($0, nil) } }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16)
            }
            .scrollEdgeEffectStyle(.soft, for: .all).frame(maxHeight: .infinity)
            HStack(spacing: 8) {
                Button("Bring In Books…") { shelf.bringIn() }.disabled(!model.canChange).help("Books that another copy of this app has saved")
                if let gone = model.canBringBack { Button("Bring Back “\(gone.name)”") { shelf.bringBack() }.lineLimit(1).disabled(!model.canChange) }
                Spacer(minLength: 0)
            }
            .buttonStyle(PanelButton(isProminent: false, height: 30)).padding(.horizontal, 16).padding(.vertical, 12)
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
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More about “\(name)”")
                }
            }
        }
        .onHover { isHovered = $0 }.animation(.smooth(duration: 0.3), value: isHovered)
        .contextMenu { if hasMore { actions } }
        .task { await shelf.look(at: number) }
        .onChange(of: own?.name) { Task { await shelf.look(at: number) } }
    }
    /// A year that only waits in Apple Photos has nothing to say yet.
    private var hasMore: Bool { own != nil || stage.shelf.started.contains(number) }
    /// While pages are made or files are written the open book stays open.
    private var canOpen: Bool { model.canChange || model.year.year == number }
    @ViewBuilder private var actions: some View {
        Button("Versions…") { stage.shelf.showVersions(of: number) }.disabled(!canOpen)
        if let own {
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
            HStack(spacing: 6) {
                Button { shelf.showAll() } label: { Image(systemName: "chevron.left").font(.ui(size: 14, weight: .semibold)).frame(width: ui(28), height: ui(28)).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("Your Books").help("Your Books")
                VStack(alignment: .leading, spacing: 1) {
                    Text("Versions").font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                    Text(model.year.title).font(.ui(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                CloseButton { shelf.close() }
            }
            .padding(.leading, -6)
            Text("A version is your whole book as it is now. The app also keeps one by itself before large changes.")
                .font(.ui(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if shelf.versions.isEmpty {
                Text("No versions yet").font(.ui(size: 14, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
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
            Button { shelf.keepVersion() } label: { Text("Keep This Version").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: true, height: 40)).disabled(!model.canKeepVersion)
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 18)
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
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel("More about this version")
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

// MARK: A new book

/// Its cover grows while the photos, the name and the shape are chosen.
private struct NewBook: View {
    let model: BookModel, stage: Stage
    @FocusState private var hasKeys: Bool

    private struct Asked: Equatable { let choice: BookShelf.Choice, looks: Int }

    var body: some View {
        @Bindable var shelf = stage.shelf
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Button { shelf.showAll() } label: { Image(systemName: "chevron.left").font(.ui(size: 14, weight: .semibold)).frame(width: ui(28), height: ui(28)).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("Your Books").help("Your Books")
                Text("New Book").font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                CloseButton { shelf.close() }
            }
            .padding(.leading, -6)
            HStack(alignment: .center, spacing: 18) {
                StandingBook(book: shelf.draft, photos: [], side: ui(156), isLifted: false) { shelf.picture($0) }.frame(width: ui(156), height: ui(156)).accessibilityHidden(true)
                    .animation(stage.reduceMotion ? nil : .smooth(duration: 0.25), value: shelf.product)
                VStack(alignment: .leading, spacing: 12) {
                    TextField("Name", text: $shelf.name, prompt: (shelf.canMake ? shelf.plan?.name : nil).map { Text($0) } ?? Text("Name"))
                        .textFieldStyle(.plain).font(.ui(size: 15, weight: .semibold)).padding(.horizontal, ui(14)).frame(height: ui(40))
                        .background { Ground(Capsule(), 0.06) }.focused($hasKeys).onSubmit { shelf.make() }
                    ShapePicker(chosen: shelf.shape) { shelf.choose($0) }
                    PrintWith(product: shelf.size) { shelf.chooseSize() }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Which photos?").font(.ui(size: 15, weight: .bold)).accessibilityAddTraits(.isHeader)
                HStack(spacing: 2) { ForEach(BookShelf.Kind.allCases, id: \.self) { kind($0, shelf) } }
                    .padding(3).background { Capsule().fill(.primary.opacity(0.05)) }.accessibilityElement(children: .contain).accessibilityLabel("Which photos?")
            }
            if shelf.kind == .albums { albums(shelf).frame(maxHeight: .infinity) } else {
                VStack(spacing: 10) {
                    day("From", $shelf.from)
                    day("To", $shelf.to)
                }
                .font(.ui(size: 14, weight: .medium)).padding(.horizontal, 4)
                Spacer(minLength: 0)
            }
            Text(summary(shelf)).font(.ui(size: 13)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).frame(maxWidth: .infinity)
            Button { shelf.make() } label: { Text("Make Book").frame(maxWidth: .infinity) }
                .buttonStyle(PanelButton(isProminent: true, height: 40)).disabled(!shelf.canMake)
        }
        .padding(.leading, 20).padding(.trailing, 16).padding(.top, 14).padding(.bottom, 18)
        .task(id: Asked(choice: shelf.choice, looks: shelf.looks)) { await shelf.count() }
        .onAppear { hasKeys = true }
        .onDisappear { stage.takeKeysBack() }
        .onChange(of: stage.shop.isOpen) { if !stage.shop.isOpen { hasKeys = true } }
        .accessibilityElement(children: .contain).accessibilityLabel("New Book")
    }

    private func day(_ name: LocalizedStringKey, _ date: Binding<Date>) -> some View {
        HStack { Text(name).accessibilityHidden(true); Spacer(); DatePicker(name, selection: date, displayedComponents: .date).labelsHidden() }
    }

    private func summary(_ shelf: BookShelf) -> LocalizedStringKey {
        guard let plan = shelf.plan else { return "Looking at photos…" }
        if plan.chapters.isEmpty { return shelf.kind == .albums && shelf.picked.isEmpty ? "Choose one album or more" : "No photos there" }
        return "\(plan.chapters.count) chapters, \(plan.photos) photos"
    }

    private func kind(_ kind: BookShelf.Kind, _ shelf: BookShelf) -> some View {
        let isOn = shelf.kind == kind
        return Button { shelf.kind = kind } label: {
            Text(kind == .albums ? "Albums" : "Dates").font(.ui(size: 13, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary)
                .frame(maxWidth: .infinity).frame(height: ui(28)).contentShape(.capsule)
                .background { if isOn { Ground(Capsule(), 0.09) } }
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private func albums(_ shelf: BookShelf) -> some View {
        if model.folders.isEmpty { Text(model.photoFolder == nil ? "There are no albums in Apple Photos." : "There are no photos in your folder.").font(.ui(size: 13)).foregroundStyle(.secondary).padding(4) } else {
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(shelf.rows, id: \.album.id) { AlbumRow(album: $0.album, depth: $0.depth, shelf: shelf) } }
            }
            .scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all)
        }
    }
}

/// Where it will be printed, and how large.
private struct NewBookSize: View {
    let stage: Stage

    var body: some View {
        let shelf = stage.shelf
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Button { shelf.showForm() } label: { Image(systemName: "chevron.left").font(.ui(size: 14, weight: .semibold)).frame(width: ui(28), height: ui(28)).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel("New Book").help("New Book")
                Text("Size and Printer").font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                CloseButton { shelf.close() }
            }
            .padding(.leading, -6)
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
        let isOpen = shelf.unfolded.contains(album.id), hasAll = shelf.hasAll(album), has = shelf.has(album), face = shelf.faces[album.id]
        HStack(spacing: 6) {
            Button { withAnimation(isCalm ? nil : .snappy(duration: 0.2)) { if isOpen { shelf.unfolded.remove(album.id) } else { shelf.unfolded.insert(album.id) } } } label: {
                Image(systemName: "chevron.right").font(.ui(size: 11, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 20, height: Self.height).contentShape(.rect)
            }
            .opacity(album.isFolder ? 1 : 0).disabled(!album.isFolder).accessibilityHidden(!album.isFolder).accessibilityLabel(isOpen ? "Close \(album.name)" : "Open \(album.name)")
            Button { shelf.pick(album) } label: {
                HStack(spacing: 10) {
                    Square(image: face?.first.flatMap { shelf.picture($0) }, side: ui(36)).clipShape(.rect(cornerRadius: 6))
                    Text(album.name.trimmingCharacters(in: .whitespaces)).font(.ui(size: 14, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                    if !album.isFolder, let face { Text(verbatim: "\(face.count)").font(.ui(size: 12)).foregroundStyle(.secondary).monospacedDigit() }
                    Image(systemName: hasAll ? "checkmark.circle.fill" : has ? "minus.circle.fill" : "circle").font(.ui(size: 18)).foregroundStyle(has ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                }
                .padding(.trailing, 6).frame(height: Self.height).contentShape(.rect)
            }
            .accessibilityLabel(album.name).accessibilityValue(face.map { Text("\($0.count) photos") } ?? Text(verbatim: "")).accessibilityAddTraits(hasAll ? .isSelected : [])
        }
        .buttonStyle(.plain).padding(.leading, Double(depth) * 16)
        .task(id: shelf.looks) { await shelf.look(into: album) }
    }
}
