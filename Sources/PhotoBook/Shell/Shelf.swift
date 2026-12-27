import BookCore
import SwiftUI

/// What the new book's sheet holds, and the questions before a book is renamed, deleted or replaced.
@MainActor @Observable final class BookShelf {
    enum Kind: String, CaseIterable { case albums = "Albums", dates = "Dates" }
    private let model: BookModel
    private unowned let stage: Stage

    private(set) var isOpen = false
    var name = ""
    var kind = Kind.albums
    /// The chosen albums, and the folders that show what is in them.
    private(set) var picked: Set<String> = []
    var unfolded: Set<String> = []
    /// The first and the last day.
    var from = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
    var to = Date.now

    /// What the choice would make; nil while that is worked out.
    struct Plan { let choice: Choice, name: String, chapters: [OwnBook.Chapter], photos: Int }
    private(set) var plan: Plan?

    var isRenaming = false
    var isDeleting = false
    var newName = ""

    init(_ stage: Stage) { self.stage = stage; model = stage.model }

    func open() { if model.canChange { withAnimation(stage.reduceMotion ? nil : .smooth(duration: 0.22)) { isOpen = true } } }
    func close() { withAnimation(stage.reduceMotion ? nil : .smooth(duration: 0.18)) { isOpen = false } }

    func has(_ album: Album) -> Bool { album.albums.contains { picked.contains($0.id) } }
    func hasAll(_ album: Album) -> Bool { !album.albums.isEmpty && album.albums.allSatisfy { picked.contains($0.id) } }
    /// A folder stands for every album in it.
    func pick(_ album: Album) {
        let ids = album.albums.map(\.id)
        if hasAll(album) { picked.subtract(ids) } else { picked.formUnion(ids) }
    }
    /// The rows of the list, folders before what is in them.
    var rows: [(album: Album, depth: Int)] {
        func rows(_ albums: [Album], _ depth: Int) -> [(album: Album, depth: Int)] {
            albums.flatMap { [($0, depth)] + (unfolded.contains($0.id) ? rows($0.children ?? [], depth + 1) : []) }
        }
        return rows(model.folders, 0)
    }

    struct Choice: Equatable { let kind: Kind, picked: Set<String>, from, to: Date }
    var choice: Choice { Choice(kind: kind, picked: picked, from: from, to: to) }

    /// Looks up the photos of the choice. Cancelled when the choice changes meanwhile.
    func count() async {
        let asked = choice
        plan = nil
        let new: Plan
        switch asked.kind {
        case .albums:
            var albums: [(id: String, name: String, photos: [Photo])] = [], seen: Set<String> = []
            for album in model.folders.flatMap(\.albums) where asked.picked.contains(album.id) && seen.insert(album.id).inserted {
                albums.append((album.id, album.name, await model.library.photos(in: album.id)))
                if Task.isCancelled { return }
            }
            new = Plan(choice: asked, name: name(of: asked.picked), chapters: OwnBook.chapters(of: albums), photos: Set(albums.flatMap(\.photos).map(\.id)).count)
        case .dates:
            let calendar = Calendar.current, first = calendar.startOfDay(for: min(asked.from, asked.to)), last = calendar.startOfDay(for: max(asked.from, asked.to))
            let end = calendar.date(byAdding: .day, value: 1, to: last) ?? last
            let photos = await model.library.photos(from: first, to: end)
            new = Plan(choice: asked, name: OwnBook.name(from: first, to: last), chapters: OwnBook.chapters(byDate: photos, from: first, to: end), photos: photos.count)
        }
        if !Task.isCancelled, asked == choice { plan = new }
    }
    /// The folder or the albums that were chosen, for a book without a name.
    private func name(of picked: Set<String>) -> String {
        func all(_ albums: [Album]) -> [Album] { albums.flatMap { [$0] + all($0.children ?? []) } }
        let everything = all(model.folders)
        if let one = everything.first(where: { !$0.albums.isEmpty && Set($0.albums.map(\.id)) == picked }) { return one.name.trimmingCharacters(in: .whitespaces) }
        let names = everything.filter { !$0.isFolder && picked.contains($0.id) }.map { $0.name.trimmingCharacters(in: .whitespaces) }
        return names.count == 2 ? names.joined(separator: " & ") : "My Book"
    }

    var canMake: Bool { model.canChange && plan?.choice == choice && plan?.chapters.isEmpty == false }
    func make() {
        guard canMake, let plan else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let number = model.make(name.isEmpty ? plan.name : name, plan.chapters) else { return }
        close()
        self.name = ""
        picked = []
        stage.changeYear(number)
    }

    func rename() { model.edit { $0.rename(to: self.newName); return [] } }
    func delete() { stage.change { await self.model.delete() } }
    func bringBack() { if let number = model.bringBack() { stage.changeYear(number) } }

    // MARK: Books from another copy of the app

    /// Found in the chosen folder, while the app asks about those that are here too, but differ.
    private(set) var found: [OtherBook] = []
    var isReplacing = false
    var differing: String { found.filter { $0.state == .differs }.map { "“\($0.name)”" }.formatted() }

    func bringIn() {
        guard model.canChange, let folder = askForFolder() else { return }
        found = model.books(in: folder)
        if found.isEmpty { model.problem = "There are no books of Open Photobook in this folder. They lie in a folder called PhotoBook." }
        else if found.allSatisfy({ $0.state == .same }) { model.problem = "These books are all here already." }
        else if found.contains(where: { $0.state == .differs }) { isReplacing = true }
        else { bringIn(replacing: false) }
    }
    func bringIn(replacing: Bool) {
        let chosen = found.filter { $0.state == .new || replacing && $0.state == .differs }
        found = []
        if chosen.isEmpty { return }
        stage.change { if let number = self.model.bring(chosen) { await self.model.open(number) } }
    }

    #if CHECKS
    /// A check never opens a dialog: it says here which folder a person would choose.
    @ObservationIgnored var folder: URL?
    private func askForFolder() -> URL? { folder }
    #else
    private func askForFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false; panel.canChooseDirectories = true
        panel.message = "Choose the folder with your books. The books stay there; Open Photobook copies them."
        panel.prompt = "Bring In"
        // In the sandbox the usual folders are the app's own, and the books of a self-built app lie in the real ones.
        if let home = getpwuid(getuid())?.pointee.pw_dir { panel.directoryURL = URL(filePath: String(cString: home)).appending(path: "Library/Application Support/PhotoBook") }
        return panel.runModal() == .OK ? panel.url : nil
    }
    #endif
}

/// The years, the other books, and what can be done with them.
struct ShelfMenu: View {
    let model: BookModel, stage: Stage

    var body: some View {
        let shelf = stage.shelf
        ForEach(model.years ?? [], id: \.self) { choice(String($0), $0) }
        if !model.books.isEmpty { Divider() }
        ForEach(model.books) { choice($0.name, $0.number) }
        Divider()
        Button("New Book…") { shelf.open() }
        Button("Bring In Books…") { shelf.bringIn() }
        if let own = model.year.own {
            Button("Rename “\(own.name)”…") { shelf.newName = own.name; shelf.isRenaming = true }
            Button("Delete “\(own.name)”…") { shelf.isDeleting = true }.disabled(!model.canDelete)
        }
        if let gone = model.canBringBack { Button("Bring Back “\(gone.name)”") { shelf.bringBack() } }
    }
    private func choice(_ name: String, _ number: Int) -> some View {
        Toggle(name, isOn: Binding(get: { model.year.year == number }, set: { _ in stage.changeYear(number) }))
    }
}

extension View {
    func shelfQuestions(_ model: BookModel, _ shelf: BookShelf) -> some View {
        @Bindable var shelf = shelf
        return alert("Rename Book", isPresented: $shelf.isRenaming) {
            TextField("Name", text: $shelf.newName)
            Button("Rename") { shelf.rename() }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Delete “\(model.year.title)”?", isPresented: $shelf.isDeleting) {
            Button("Delete", role: .destructive) { shelf.delete() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("The book goes to the Trash. Until you quit the app you can bring it back from the book menu. Your photos stay where they are.") }
        .alert("Replace What You Have Here?", isPresented: $shelf.isReplacing) {
            Button("Replace", role: .destructive) { shelf.bringIn(replacing: true) }
            Button("Keep Mine") { shelf.bringIn(replacing: false) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("\(shelf.differing) here and in the folder are not the same. If you replace yours, it goes to the Trash. All other books are brought in either way.") }
    }
}

/// The sheet for a new book, under the book menu.
struct NewBookPanel: View {
    let model: BookModel, stage: Stage
    @FocusState private var hasKeys: Bool

    var body: some View {
        @Bindable var shelf = stage.shelf
        ZStack(alignment: .topLeading) {
            if shelf.isOpen {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("New Book").font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
                        Spacer()
                        CloseButton { shelf.close() }
                    }
                    TextField("Name", text: $shelf.name, prompt: Text(shelf.canMake ? shelf.plan?.name ?? "Name" : "Name"))
                        .textFieldStyle(.plain).font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(height: 34)
                        .background { Capsule().fill(.primary.opacity(0.06)) }.focused($hasKeys).onSubmit { shelf.make() }
                    HStack(spacing: 2) { ForEach(BookShelf.Kind.allCases, id: \.self) { kind($0, shelf) } }
                        .padding(3).background { Capsule().fill(.primary.opacity(0.05)) }
                    if shelf.kind == .albums { albums(shelf) } else {
                        VStack(spacing: 8) {
                            day("From", $shelf.from)
                            day("To", $shelf.to)
                        }
                        .font(.system(size: 13, weight: .medium)).padding(.horizontal, 4)
                    }
                    Text(summary(shelf)).font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).frame(maxWidth: .infinity)
                    Button { shelf.make() } label: { Text("Make Book").frame(maxWidth: .infinity) }
                        .buttonStyle(PanelButton(isProminent: true)).disabled(!shelf.canMake)
                }
                .padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 14).frame(width: 320)
                .glassEffect(.regular, in: .rect(cornerRadius: 24))
                .task(id: shelf.choice) { await shelf.count() }
                .onExitCommand { shelf.close() }
                .onAppear { hasKeys = true }
                // Not at once, as in `PrintPanel`.
                .onDisappear { Task { stage.view.window?.makeFirstResponder(stage.view) } }
                .accessibilityElement(children: .contain).accessibilityLabel("New Book")
                .padding(.leading, 90).padding(.top, 58)
                .transition(stage.reduceMotion ? .opacity : .scale(scale: 0.94, anchor: UnitPoint(x: 0.35, y: 0.1)).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func day(_ name: String, _ date: Binding<Date>) -> some View {
        HStack { Text(name).accessibilityHidden(true); Spacer(); DatePicker(name, selection: date, displayedComponents: .date).labelsHidden() }
    }

    private func summary(_ shelf: BookShelf) -> String {
        guard let plan = shelf.plan else { return "Looking at photos…" }
        if plan.chapters.isEmpty { return shelf.kind == .albums && shelf.picked.isEmpty ? "Choose one album or more" : "No photos there" }
        func count(_ n: Int, _ what: String) -> String { "\(n) \(what)\(n == 1 ? "" : "s")" }
        return count(plan.chapters.count, "chapter") + ", " + count(plan.photos, "photo")
    }

    private func kind(_ kind: BookShelf.Kind, _ shelf: BookShelf) -> some View {
        let isOn = shelf.kind == kind
        return Button { shelf.kind = kind } label: {
            Text(kind.rawValue).font(.system(size: 13, weight: isOn ? .semibold : .medium)).foregroundStyle(isOn ? .primary : .secondary)
                .frame(maxWidth: .infinity).frame(height: 28).contentShape(.capsule)
                .background { if isOn { Capsule().fill(.primary.opacity(0.09)) } }
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }

    @ViewBuilder private func albums(_ shelf: BookShelf) -> some View {
        if model.folders.isEmpty { Text("There are no albums in Apple Photos.").font(.system(size: 13)).foregroundStyle(.secondary).padding(4) } else {
            ScrollView {
                LazyVStack(spacing: 0) { ForEach(shelf.rows, id: \.album.id) { AlbumRow(album: $0.album, depth: $0.depth, shelf: shelf) } }
            }
            .scrollBounceBehavior(.basedOnSize).scrollEdgeEffectStyle(.soft, for: .all)
            .frame(height: min(Double(shelf.rows.count) * AlbumRow.height, 224))
        }
    }
}

private struct AlbumRow: View {
    static let height = 32.0
    let album: Album, depth: Int, shelf: BookShelf

    var body: some View {
        let isOpen = shelf.unfolded.contains(album.id), hasAll = shelf.hasAll(album), has = shelf.has(album)
        HStack(spacing: 4) {
            Button { if isOpen { shelf.unfolded.remove(album.id) } else { shelf.unfolded.insert(album.id) } } label: {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).rotationEffect(.degrees(isOpen ? 90 : 0))
                    .frame(width: 18, height: Self.height).contentShape(.rect)
            }
            .opacity(album.isFolder ? 1 : 0).disabled(!album.isFolder).accessibilityHidden(!album.isFolder).accessibilityLabel(isOpen ? "Close \(album.name)" : "Open \(album.name)")
            Button { shelf.pick(album) } label: {
                HStack(spacing: 8) {
                    Image(systemName: hasAll ? "checkmark.circle.fill" : has ? "minus.circle.fill" : "circle").font(.system(size: 15)).foregroundStyle(has ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    Text(album.name.trimmingCharacters(in: .whitespaces)).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }
                .frame(height: Self.height).contentShape(.rect)
            }
            .accessibilityLabel(album.name).accessibilityAddTraits(hasAll ? .isSelected : [])
        }
        .buttonStyle(.plain).padding(.leading, Double(depth) * 16)
    }
}
