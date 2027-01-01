import AppKit
import BookCore
import SwiftUI

/// What stands in the window when there is no book to show: the intro before anything else, or why there are no photos. After the
/// intro, one hint points at the next step.
@MainActor @Observable final class Intro {
    enum Scene { case first, views, noAccess, noPhotos }
    static let seen = "introSeen", hinted = "hintDone"

    @ObservationIgnored private unowned let stage: Stage
    private var model: BookModel { stage.model }
    private let settings = UserDefaults.standard
    private var isOpen: Bool
    /// The second page: what the four views are for.
    private var isOnViews = false
    /// macOS asks for the photos, or the first book is being opened.
    private(set) var isAsking = false

    init(_ stage: Stage) {
        self.stage = stage
        isOpen = Self.isFirstTime(settings, hasBooks: stage.model.hasSavedBooks)
        needsHint = settings.bool(forKey: Self.seen) && !settings.bool(forKey: Self.hinted)
    }
    /// Every version so far remembers the open book as "year", so whoever has that knows the app.
    static func isFirstTime(_ settings: UserDefaults, hasBooks: Bool) -> Bool { !settings.bool(forKey: seen) && settings.object(forKey: "year") == nil && !hasBooks }

    var scene: Scene? { isAsking && model.access == true ? nil : isOpen ? isOnViews ? .views : .first : model.access == false ? .noAccess : model.isEmpty ? .noPhotos : nil }

    func start() async { if !isOpen { await model.start() } }
    /// Back from System Settings, from Apple Photos or from the Finder.
    func lookAgain() async { if !isOpen, scene != nil { await model.start() } }

    /// From the Help menu.
    func open() {
        guard scene == nil else { return }
        stage.guide.leave()
        // Nothing stays open behind it, and Return is for the intro alone.
        stage.tools?.finish(); stage.closePanels()
        stage.view.window?.makeFirstResponder(stage.view)
        isOnViews = false; isOpen = true
    }
    /// The one button of each scene. The one of the views leads to the question for the photos, which macOS asks only once.
    func goOn() {
        switch scene {
        case .first: isOnViews = true
        case .views:
            if isAsking { return }
            if !settings.bool(forKey: Self.seen) { settings.set(true, forKey: Self.seen); needsHint = true }
            if model.years != nil { return close() }
            isAsking = true
            Task { [model] in await model.start(); isOpen = false; isAsking = false }
        case .noAccess where model.photoFolder != nil, .noPhotos where model.photoFolder != nil: chooseFolder()
        case .noAccess: NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
        case .noPhotos: if let photos = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") { NSWorkspace.shared.open(photos) }
        case nil: break
        }
    }
    // The other button, where no photo is there yet: a folder in place of Apple Photos, or back.
    var offersOther: Bool { switch scene { case .views: model.years == nil; case .noAccess, .noPhotos: true; case .first, nil: false } }
    func other() { if model.photoFolder == nil { chooseFolder() } else { take(.applePhotos) } }
    private func chooseFolder() { if let folder = PhotoSource.askForFolder(model.photoFolder) { take(.folder(folder)) } }
    /// Takes the photos from another place, as long as none of them has been shown. False when it is too late for that, see `Workbench`.
    @discardableResult func take(_ place: PhotoSource.Place) -> Bool {
        guard scene != nil, !isAsking, model.years == nil || model.isEmpty, let source = model.library as? PhotoSource else { return false }
        source.choose(place)
        switch scene {
        case .views: goOn()
        case .noAccess, .noPhotos:
            // Until the new place was looked at, nobody knows whether it has photos.
            isAsking = true
            // The stage may be another one before this is over, see `Workbench`.
            Task { [model] in
                // The app may just have looked at the old place again, because the dialog was closed.
                while model.isStarting { try? await Task.sleep(for: .milliseconds(20)) }
                await model.start()
                isAsking = false
            }
        case .first, nil: break
        }
        return true
    }
    /// Return goes on. Escape closes the intro only when it is seen again.
    func key(_ event: NSEvent) {
        if [36, 76].contains(event.keyCode) { goOn() } else if event.keyCode == 53, scene == .first || scene == .views, model.years != nil { close() }
    }
    private func close() {
        isOpen = false
        if stage.kind == .canvas, stage.isHome { stage.view.open() } else { stage.view.gather() }
        pointOut()
    }

    // MARK: The hint

    private var needsHint: Bool
    @ObservationIgnored private var pointed: Int?
    /// The book whose name stands in the hint.
    @ObservationIgnored private var named: Int?

    /// Points at "Make Pages" of the month with the most photos, in a book that has no pages yet.
    func pointOut() {
        if needsHint, !model.year.pages.isEmpty { endHint() }
        let isTime = needsHint && scene == nil && !stage.guide.isOn && !stage.view.isOpening && stage.kind == .canvas && model.fills.isEmpty
        let month = isTime ? model.year.numbers.filter { model.canFill($0) && stage.loose[$0] != nil }.max { stage.loose[$0]!.count < stage.loose[$1]!.count } : nil
        if month == pointed, month == nil || named == model.year.year { return }
        pointed = month; named = model.year.year
        stage.setPins(month.map { month in
            [Pin(id: "hint", anchor: stage.placement.makePages(month).at, side: .hint) { _ in AnyView(HintView(month: self.model.year.name(month), year: self.model.year.own == nil ? self.model.year.title : nil) { _ = self.closeHint() }) }]
        } ?? [], for: "intro")
    }
    /// True when there was one.
    func closeHint() -> Bool {
        guard pointed != nil else { return false }
        endHint(); pointOut()
        return true
    }
    private func endHint() { needsHint = false; settings.set(true, forKey: Self.hinted) }
}

/// On glass, right under "Make Pages": what to do, and for the year that opened by itself the way to another book.
private struct HintView: View {
    let month: String, year: String?, close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Click \(Image(systemName: "sparkles")) to arrange the photos of \(month).").font(.ui(size: 13, weight: .medium))
                if let year { Text("Another year, or a trip? Click “\(year)” at the top left.").font(.ui(size: 12)).foregroundStyle(.secondary) }
            }
            .lineLimit(1).fixedSize().padding(.vertical, ui(10))
            CloseButton(action: close).padding(.top, ui(4))
        }
        .padding(.leading, 15).padding(.trailing, 4).glassEffect(.regular, in: .rect(cornerRadius: ui(18)))
        .padding(14)  // room for the shadow of the glass
        .accessibilityElement(children: .contain).accessibilityLabel("Hint")
    }
}

/// The words on the left; the grey photos on the right are the stage's own (`Scatter`).
struct IntroView: View {
    let scene: Intro.Scene, stage: Stage
    @State private var isShown = false
    @State private var size = CGSize(width: 0, height: 900)

    var body: some View {
        // Large words in a small window: closer together, so that the last line is still in it.
        let isTight = size.height < ui(scene == .views ? 640 : 540)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52).padding(.leading, -5).accessibilityHidden(true)
                Text("Open Photobook").font(.ui(size: 17, weight: .semibold))
            }
            Text(title).font(.ui(size: isTight ? 38 : 50, weight: .bold)).tracking(-1).lineSpacing(-4).fixedSize().accessibilityAddTraits(.isHeader).padding(.top, isTight ? 4 : 14)
            if scene == .first {
                VStack(alignment: .leading, spacing: isTight ? 11 : 18) {
                    row("photo.on.rectangle.angled", "Choose your photos", "A year, a trip, an album or a few days.")
                    row("book", "Make the pages", "One click arranges them.")
                    row("hand.draw", "Change what you like", "A short guide shows you how, with your own book.")
                    row("printer", "Save for printing", "One PDF for the pages, one for the cover.")
                }
                .padding(.top, isTight ? 18 : 28)
            } else if scene == .views {
                VStack(alignment: .leading, spacing: isTight ? 14 : 18) {
                    row(ViewKind.canvas.icon, "Canvas is the overview", "See the whole book, and move photos around.")
                    row(ViewKind.flow.icon, "Flow tells the story", "One row after the other, from beginning to end.")
                    row(ViewKind.live.icon, "Live is for choosing", "All your photos stand beside the open book.")
                    row(ViewKind.book.icon, "Book is for leafing through", "Turn the pages as in the printed book.")
                }
                .padding(.top, isTight ? 20 : 28)
                Text("You start in Canvas. Stay in the one you like best:\nyou can change your book in all four.").font(.ui(size: 14, weight: .medium)).padding(.top, isTight ? 18 : 22)
            } else {
                Text(words)
                    .font(.ui(size: 16)).foregroundStyle(.secondary).padding(.top, 16)
            }
            // Flat, not glass: prominent glass wipes out in `CheckRun.shot` what lies around it.
            // Side by side where the words need the height, else below each other: long names would lie over the grey photos.
            let stack = scene == .views ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            stack {
                Button(action: goOn) { Text(button).font(.ui(size: 15, weight: .semibold)).frame(minWidth: 130) }
                    .buttonStyle(PanelButton(isProminent: true, height: 42))
                if stage.intro.offersOther {
                    Button { stage.intro.other() } label: { Text(folder == nil ? "Use a Folder Instead…" : "Use Apple Photos").font(.ui(size: 15, weight: .semibold)) }
                        .buttonStyle(PanelButton(isProminent: false, height: 42))
                }
            }
            .disabled(stage.intro.isAsking).padding(.top, isTight ? 20 : 34)
            if scene == .first { Text("Your photos stay on this Mac. Your library is never changed.").font(.ui(size: 12)).foregroundStyle(.secondary).padding(.top, isTight ? 10 : 16) }
        }
        .fixedSize().id(scene).transition(.opacity)
        .opacity(isShown ? 1 : 0).offset(y: isShown || stage.reduceMotion ? 0 : 14)
        .padding(.top, 14)
        .padding(.leading, max(size.width * 0.07, 56))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        // Takes the clicks that the stage behind must not get.
        .contentShape(.rect).onTapGesture {}
        .onAppear { withAnimation(.easeOut(duration: 0.7)) { isShown = true } }
        .accessibilityElement(children: .contain)
    }

    private func row(_ icon: String, _ name: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.ui(size: 20)).foregroundStyle(.secondary).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.ui(size: 15, weight: .semibold))
                Text(text).font(.ui(size: 14)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The folder the photos come from, in place of Apple Photos.
    private var folder: URL? { stage.model.photoFolder }
    private var title: LocalizedStringKey {
        switch scene {
        case .first: "Your photos,\nas a book."
        case .views: "One book,\nfour views."
        case .noAccess: folder == nil ? "No access to\nyour photos." : "Your folder\nis not there."
        case .noPhotos: "No photos\nyet."
        }
    }
    /// Why there are no photos, and what helps.
    private var words: LocalizedStringKey {
        if let name = folder?.lastPathComponent {
            return scene == .noAccess ? "“\(name)” cannot be opened. Connect its disk,\nor choose the folder again if it was moved:\nyour books find their photos in it." : "There are no photos in “\(name)”.\nAdd some, or choose another folder."
        }
        return scene == .noAccess ? "Turn on Open Photobook in System Settings,\nunder Privacy & Security, Photos." : "Add photos to Apple Photos, then come back here."
    }
    private var button: LocalizedStringKey {
        switch scene {
        case .first: "Continue"
        // The other button takes a folder instead, so this one says instead of what.
        case .views: stage.intro.offersOther && folder == nil ? "Use Apple Photos" : "Continue"
        case .noAccess: folder == nil ? "Open System Settings" : "Choose a Folder…"
        case .noPhotos: folder == nil ? "Open Apple Photos" : "Choose a Folder…"
        }
    }
    private func goOn() { stage.intro.goOn() }
}
