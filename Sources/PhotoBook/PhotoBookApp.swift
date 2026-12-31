import BookCore
import SwiftUI

@main
struct PhotoBookApp: App {
    @NSApplicationDelegateAdaptor(Leaving.self) private var leaving
    @State private var bench: Workbench

    init() {
        #if !CHECKS
        // A second copy, in Downloads or from before an update, would write its months over those of the first one.
        if let id = Bundle.main.bundleIdentifier,
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { !$0.isTerminated && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            _ = other.activate(options: [])
            exit(0)
        }
        #endif
        let bench = Workbench()
        _bench = State(initialValue: bench)
        Leaving.bench = bench
    }

    /// Only the App Store version sells anything; the shop's own check has a stand-in.
    static func makeCashier() -> Cashier? {
        #if CHECKS
        ProcessInfo.processInfo.environment["PB_ONLY"] == "Shop" || ProcessInfo.processInfo.environment["PB_PART"] == "Shop" ? PretendCashier() : nil
        #elseif STORE
        AppStoreCashier()
        #else
        nil
        #endif
    }

    static func makeModel() -> BookModel {
        #if CHECKS
        // This build never comes near real books or Apple Photos.
        let env = ProcessInfo.processInfo.environment
        guard let demo = env["PB_DEMO"], let books = env["PB_BOOKS"] else { print("PB_DEMO and PB_BOOKS are missing"); exit(1) }
        for key in ["year", Stage.places] { UserDefaults.standard.removeObject(forKey: key) }  // every check starts with the same book, at its start
        // Only the intro's own check is someone's first time. These settings are the check build's own: it has another id than the real app.
        Reading.shared.isLarge = env["PB_LARGE"] != nil
        UserDefaults.standard.removeObject(forKey: BookShelf.lastSize)
        for key in [Intro.seen, Intro.hinted, Guide.offered] { UserDefaults.standard.set(env["PB_ONLY"] != "Intro", forKey: key) }
        let trash = URL(filePath: books).appending(path: "Trash \(ProcessInfo.processInfo.processIdentifier)")
        let store = BookStore(folder: URL(filePath: books)) {
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: $0, to: trash.appending(path: $0.lastPathComponent))
        }
        return BookModel(library: FolderLibrary(URL(filePath: demo)), store: store, layouter: TreeLayouter())
        #else
        let folder = URL.applicationSupportDirectory.appending(path: "PhotoBook")
        return BookModel(library: PhotoSource(memory: folder.appending(path: "Folders")), store: BookStore(folder: folder), layouter: TreeLayouter())
        #endif
    }

    var body: some SwiftUI.Scene {
        Window("Open Photobook", id: "main") {
            Shell(model: bench.model, stage: bench.stage).id(ObjectIdentifier(bench.stage)).modifier(LeastWindow())
                .modifier(StaysOpen(model: bench.model))
            #if CHECKS
                .overlay(alignment: .top) { CaptionView() }
                .task { await CheckRun.start(bench.model, bench.stage) }
            #endif
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 900)
        .commands { BookCommands(bench: bench) }
    }
}

/// Closing the only window ends the app, and by the time that asks, the window is gone: so its button is off while something would be lost.
private struct StaysOpen: ViewModifier {
    let model: BookModel
    func body(content: Content) -> some View { content.windowDismissBehavior(model.isUnsaved || model.work != nil ? .disabled : .automatic) }
}

/// Asks before the app ends when something would be lost with it.
@MainActor final class Leaving: NSObject, NSApplicationDelegate {
    static weak var bench: Workbench?

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        #if CHECKS
        return .terminateNow  // a check never opens a dialog
        #else
        guard let bench = Self.bench else { return .terminateNow }
        (bench.stage.tools as? Tools)?.endCrop(keep: true)
        while let loss = bench.model.lossAtQuitting() {
            switch ask(about: loss) {
            case .alertFirstButtonReturn: if loss != .changes { return .terminateCancel }
            case .alertSecondButtonReturn: return loss == .changes ? .terminateCancel : .terminateNow
            default: return .terminateNow
            }
        }
        return .terminateNow
        #endif
    }

    private func ask(about loss: BookModel.Loss) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        switch loss {
        case .changes:
            alert.messageText = String(localized: "Your last changes are not saved")
            alert.informativeText = String(localized: "They could not be written to the disk. Often it is full: make room, then try again.")
            alert.addButton(withTitle: String(localized: "Try Again"))
            alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"  // AppKit gives Escape only to the English word
        case .files:
            alert.messageText = String(localized: "Your files are not finished yet")
            alert.informativeText = String(localized: "If you quit now, they are missing or incomplete.")
            alert.addButton(withTitle: String(localized: "Keep Going"))
        case .pages:
            alert.messageText = String(localized: "Pages are still being made")
            alert.informativeText = String(localized: "If you quit now, you have to start making them again.")
            alert.addButton(withTitle: String(localized: "Keep Going"))
        }
        alert.addButton(withTitle: String(localized: "Quit Anyway"))
        return alert.runModal()
    }
}

/// The open book and the stage it is on. Both start anew when the photos come from another place: everything they know of photos is of the old one.
@MainActor @Observable final class Workbench {
    private(set) var model: BookModel
    private(set) var stage: Stage
    private var isChanging = false
    private let settings: UserDefaults
    private let makeModel: @MainActor () -> BookModel

    /// Where the choice of photos is kept, and what opens the books with it; a test has its own.
    init(settings: UserDefaults = .standard, makeModel: @escaping @MainActor () -> BookModel = { PhotoBookApp.makeModel() }) {
        self.settings = settings; self.makeModel = makeModel
        let model = makeModel()
        self.model = model
        stage = Stage(model: model, cashier: PhotoBookApp.makeCashier(), settings: settings)
    }

    /// Not while macOS asks for the photos. Once it is answered, the first look at a large place can take long, and it may be the wrong one.
    var canChange: Bool { model.canChange && !isChanging && (!stage.intro.isAsking || model.access == true) }
    func takeFolder() { if let folder = PhotoSource.askForFolder(model.photoFolder) { take(.folder(folder)) } }
    func takeApplePhotos() { if model.photoFolder != nil, model.years == nil || model.isEmpty || PhotoSource.confirmApplePhotos() { take(.applePhotos) } }

    func take(_ place: PhotoSource.Place) {
        guard canChange, !stage.intro.take(place) else { return }
        isChanging = true
        Task {
            defer { isChanging = false }
            (stage.tools as? Tools)?.endCrop(keep: true)
            // Whatever the old book still writes would lie over what is done in the new one.
            while model.isArranging { try? await Task.sleep(for: .milliseconds(50)) }
            guard model.canChange, model.saveAll() else { return }
            model.leave()
            PhotoSource.remember(place, in: settings)
            let new = makeModel()
            new.takeDeleted(from: model)
            model = new
            stage = Stage(model: new, cashier: PhotoBookApp.makeCashier(), settings: settings)
        }
    }
}

extension BookModel {
    /// Before the pages of a month are made again. A check never opens a dialog.
    static func confirmPagesAgain(_ name: String) -> Bool {
        #if CHECKS
        return true
        #else
        let alert = NSAlert()
        alert.messageText = String(localized: "Make the Pages Again?")
        alert.informativeText = String(localized: "New pages take the place of those of “\(name)”: their titles, captions, notes and layouts go. Photos in the tray stay there. “Bring Back the Pages from Before” in the same menu returns everything.")
        alert.addButton(withTitle: String(localized: "Make Pages Again"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = "\u{1b}"  // AppKit gives Escape only to the English word
        return alert.runModal() == .alertFirstButtonReturn
        #endif
    }
}

struct BookCommands: Commands {
    let bench: Workbench
    private var model: BookModel { bench.model }
    private var stage: Stage { bench.stage }
    /// The intro or the offer lies over everything. The bookshelf's own commands go on while it is open.
    private var isCovered: Bool { stage.intro.scene != nil || stage.shop.isOpen }
    private var isPrintable: Bool { !model.year.pages.isEmpty || !model.year.unreadable.isEmpty }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button { stage.shelf.open() } label: { ExtraName(Text("New Book…"), isLocked: stage.shelf.isNewLocked) }.keyboardShortcut("n").disabled(!model.canChange || model.years == nil || isCovered)
            Button("Your Books") { stage.shelf.toggle() }.keyboardShortcut("o").disabled(!model.canChange || model.years == nil || isCovered)
            Button("Bring In Books…") { stage.shelf.bringIn() }.disabled(!model.canChange || model.years == nil || isCovered)
            Button("Show My Books in Finder") { stage.desk.show([model.booksFolder()]) }
            Divider()
            Menu("Photos From") {
                Toggle("Apple Photos", isOn: Binding(get: { model.photoFolder == nil }, set: { _ in bench.takeApplePhotos() }))
                Toggle(isOn: Binding(get: { model.photoFolder != nil }, set: { _ in bench.takeFolder() })) {
                    Text("A Folder…")
                    if let folder = model.photoFolder { Text(verbatim: folder.lastPathComponent) }
                }
            }
            .disabled(!bench.canChange || stage.shop.isOpen)
        }
        CommandGroup(after: .appInfo) {
            if stage.shop.isSelling { Button("All Extras…") { stage.shop.offer() }.disabled(model.years == nil || stage.intro.scene != nil) }
        }
        CommandGroup(replacing: .saveItem) {
            // It stood in the group that is replaced here.
            Button("Close") { NSApp.keyWindow?.performClose(nil) }.keyboardShortcut("w")
            Divider()
            Button("Keep a Version") { stage.shelf.keepVersion() }.disabled(!model.canKeepVersion || isCovered)
            Button("Versions…") { stage.shelf.showVersions(of: model.year.year) }.disabled(!model.canChange || model.years == nil || isCovered)
            Divider()
            if let own = model.year.own {
                Button("Rename…") { stage.shelf.ask(toRename: own) }.disabled(!model.canChange || isCovered)
                Button("Delete…") { stage.shelf.ask(toDelete: own) }.disabled(!model.canDelete || isCovered)
                Divider()
            } else {
                Button("Start Over…") { stage.shelf.ask(toStartOver: model.year.year) }.disabled(!model.canStartOver || isCovered)
                Divider()
            }
            Button("Check for Printing") { stage.desk.toggle() }.keyboardShortcut("p", modifiers: [.command, .shift]).disabled(!isPrintable || isCovered)
            Button("Save for Printing…") { stage.desk.save() }.keyboardShortcut("p").disabled(!model.canExport || isCovered)
            Button("How to Order…") { stage.desk.showOrdering() }.disabled(!stage.desk.canOrder || isCovered)
            Button("Save a Proof…") { stage.desk.saveProof() }.keyboardShortcut("p", modifiers: [.command, .option]).disabled(!model.canExport || isCovered)
        }
        CommandGroup(replacing: .undoRedo) {
            Button("Undo") { model.undo() }.keyboardShortcut("z").disabled(!model.canUndo || stage.bookWaits)
            Button("Redo") { model.redo() }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(!model.canRedo || stage.bookWaits)
        }
        CommandGroup(before: .toolbar) {
            ForEach(ViewKind.allCases) { kind in
                Toggle(isOn: Binding(get: { stage.kind == kind }, set: { _ in stage.show(kind) })) { Text(kind.name); Text(kind.words) }
                    .keyboardShortcut(KeyEquivalent(Character(String(kind.rawValue + 1)))).disabled(stage.bookWaits)
            }
            Divider()
            // Live and Book show the open pages as large as there is room.
            let hasZoom = stage.kind == .canvas || stage.kind == .flow
            Button("Zoom In") { stage.zoomStep(0.5) }.keyboardShortcut("+").disabled(!hasZoom || stage.bookWaits)
            Button("Zoom Out") { stage.zoomStep(-0.5) }.keyboardShortcut("-").disabled(!hasZoom || stage.bookWaits)
            Button("Whole Book") { stage.showWhole() }.keyboardShortcut("0").disabled(stage.bookWaits)
            Button("Go to Page…") { stage.askForPage() }.keyboardShortcut("g", modifiers: [.command, .option]).disabled(stage.bookWaits || model.year.pages.isEmpty)
            Divider()
            Toggle("Larger Text and Buttons", isOn: Bindable(Reading.shared).isLarge)
            Divider()
        }
        ToolCommands(model: model, stage: stage)
        CommandGroup(replacing: .help) {
            Button("Show Me How It Works") { stage.guide.start() }.disabled(!stage.guide.canStart)
            Button("Show the Intro Again") { stage.intro.open() }.disabled(stage.intro.scene != nil || model.years == nil)
            Divider()
            Button("Open Photobook Help") { stage.desk.open(URL(string: "https://github.com/PetrRichter/open-photobook#readme")!) }
            Button("Ask a Question or Report a Problem") { stage.desk.open(URL(string: "https://github.com/PetrRichter/open-photobook/issues")!) }
            Button("Place Names by GeoNames (CC BY 4.0)") { stage.desk.open(URL(string: "https://www.geonames.org")!) }
            Button("Privacy") { stage.desk.open(URL(string: "https://open-photobook.com/privacy.html")!) }
        }
        CommandMenu(model.year.own == nil ? "Month" : "Chapter") { Group {
            let month = stage.month
            if let month {
                let isFilled = model.year.month(month)?.pages.isEmpty == false
                Button(isFilled ? "Make Pages for \(model.year.name(month)) Again" : "Make Pages for \(model.year.name(month))") { (stage.tools as? Tools)?.makePages(of: month) }.disabled(!model.canFill(month))
                if let tools = stage.tools as? Tools, !isFilled { Button("Add Empty Page") { tools.begin(month) }.disabled(!tools.canBegin(month)) }
                Button("Bring Back the Pages from Before") { model.bringBackPrevious(month) }.disabled(model.isFilling(month) || !model.hasPrevious(month))
                Button("Make Pages for New Photos") { model.fillLate(month) }.disabled(model.late[month] == nil || !model.canFill(month))
                Divider()
            }
            Button(model.year.own == nil ? "Make Pages for All Empty Months" : "Make Pages for All Empty Chapters") { model.fillEmpty() }.disabled(model.empty.isEmpty)
            if model.year.own != nil {
                Divider()
                if let month {
                    Button("Rename Chapter…") { stage.shelf.ask(toRenameChapter: month) }.disabled(!model.canChange)
                    if model.lacksAlbum(month) { Button("The Album Is Gone: Choose Other Photos…") { stage.shelf.choosePhotos(for: month) }.disabled(!model.canChange) }
                }
                Button("Chapters…") { stage.shelf.showChapters(of: model.year.year) }.disabled(!model.canChange)
            }
        }.disabled(stage.bookWaits) }
    }
}
