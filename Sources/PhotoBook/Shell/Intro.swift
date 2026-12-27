import AppKit
import BookCore
import SwiftUI

/// What stands in the window when there is no book to show: the intro before anything else, or why there are no photos. After the
/// intro, one hint points at the next step.
@MainActor @Observable final class Intro {
    enum Scene { case first, noAccess, noPhotos }
    static let seen = "introSeen", hinted = "hintDone"

    @ObservationIgnored private unowned let stage: Stage
    private var model: BookModel { stage.model }
    private let settings = UserDefaults.standard
    private var isOpen: Bool
    /// macOS asks for the photos, or the first book is being opened.
    private(set) var isAsking = false

    init(_ stage: Stage) {
        self.stage = stage
        isOpen = Self.isFirstTime(settings, hasBooks: stage.model.hasSavedBooks)
        needsHint = settings.bool(forKey: Self.seen) && !settings.bool(forKey: Self.hinted)
    }
    /// Every version so far remembers the open book as "year", so whoever has that knows the app.
    static func isFirstTime(_ settings: UserDefaults, hasBooks: Bool) -> Bool { !settings.bool(forKey: seen) && settings.object(forKey: "year") == nil && !hasBooks }

    var scene: Scene? { isOpen ? isAsking && model.access == true ? nil : .first : model.access == false ? .noAccess : model.isEmpty ? .noPhotos : nil }

    func start() async { if !isOpen { await model.start() } }
    /// Back from System Settings or from Apple Photos.
    func lookAgain() async { if !isOpen, scene != nil { await model.start() } }

    /// From the Help menu.
    func open() { if scene == nil { isOpen = true } }
    /// The one button of each scene. The first leads to the question for the photos, which macOS asks only once.
    func goOn() {
        switch scene {
        case .first:
            if isAsking { return }
            if !settings.bool(forKey: Self.seen) { settings.set(true, forKey: Self.seen); needsHint = true }
            if model.years != nil { return close() }
            isAsking = true
            Task { await model.start(); isOpen = false; isAsking = false }
        case .noAccess: NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!)
        case .noPhotos: if let photos = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") { NSWorkspace.shared.open(photos) }
        case nil: break
        }
    }
    /// Return goes on. Escape closes the intro only when it is seen again.
    func key(_ event: NSEvent) {
        if [36, 76].contains(event.keyCode) { goOn() } else if event.keyCode == 53, scene == .first, model.years != nil { close() }
    }
    private func close() {
        isOpen = false
        if stage.kind == .canvas, stage.isHome { stage.view.open() } else { stage.view.gather() }
        pointOut()
    }

    // MARK: The hint

    private var needsHint: Bool
    @ObservationIgnored private var pointed: Int?

    /// Points at "Make pages" of the month with the most photos, in a book that has no pages yet.
    func pointOut() {
        if needsHint, !model.year.pages.isEmpty { endHint() }
        let isTime = needsHint && scene == nil && !stage.view.isOpening && stage.kind == .canvas && model.fills.isEmpty
        let month = isTime ? model.year.numbers.filter { model.canFill($0) && stage.loose[$0] != nil }.max { stage.loose[$0]!.count < stage.loose[$1]!.count } : nil
        if month == pointed { return }
        pointed = month
        stage.setPins(month.map { month in
            [Pin(id: "hint", anchor: stage.placement.makePages(month).at, side: .hint) { _ in AnyView(HintView(month: self.model.year.name(month)) { _ = self.closeHint() }) }]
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

/// One line on glass, right under "Make pages".
private struct HintView: View {
    let month: String, close: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Text("Click \(Image(systemName: "sparkles")) to arrange the photos of \(month).").font(.system(size: 13, weight: .medium)).lineLimit(1).fixedSize()
            CloseButton(action: close)
        }
        .padding(.leading, 15).padding(.trailing, 4).frame(height: 36).glassEffect(.regular, in: .capsule)
        .padding(14)  // room for the shadow of the glass
        .accessibilityElement(children: .contain).accessibilityLabel("Hint")
    }
}

/// The words on the left; the grey photos on the right are the stage's own (`Scatter`).
struct IntroView: View {
    let scene: Intro.Scene, stage: Stage
    @State private var isShown = false
    @State private var width = 0.0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52).padding(.leading, -5).accessibilityHidden(true)
                Text("Open Photobook").font(.system(size: 17, weight: .semibold))
            }
            Text(title).font(.system(size: 50, weight: .bold)).tracking(-1).lineSpacing(-4).fixedSize().accessibilityAddTraits(.isHeader).padding(.top, 14)
            if scene == .first {
                VStack(alignment: .leading, spacing: 18) {
                    row("photo.on.rectangle.angled", "Choose your photos", "A year, a trip, an album or a few days.")
                    row("book", "Make the pages", "One click arranges them. Drag to change anything.")
                    row("printer", "Save for printing", "One PDF for the pages, one for the cover.")
                }
                .padding(.top, 28)
            } else {
                Text(scene == .noAccess ? "Turn on Open Photobook in System Settings,\nunder Privacy & Security, Photos." : "Add photos to Apple Photos, then come back here.")
                    .font(.system(size: 16)).foregroundStyle(.secondary).padding(.top, 16)
            }
            // Flat, not glass: prominent glass wipes out in `CheckRun.shot` what lies around it.
            Button(action: goOn) { Text(button).font(.system(size: 15, weight: .semibold)).frame(minWidth: 130) }
                .buttonStyle(PanelButton(isProminent: true, height: 42)).disabled(stage.intro.isAsking).padding(.top, 34)
            if scene == .first { Text("Your photos stay on this Mac. Your library is never changed.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 16) }
        }
        .fixedSize().id(scene).transition(.opacity)
        .opacity(isShown ? 1 : 0).offset(y: isShown || stage.reduceMotion ? 0 : 14)
        .padding(.top, 14)
        .padding(.leading, max(width * 0.07, 56))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        // Takes the clicks that the stage behind must not get.
        .contentShape(.rect).onTapGesture {}
        .onAppear { withAnimation(.easeOut(duration: 0.7)) { isShown = true } }
        .accessibilityElement(children: .contain)
    }

    private func row(_ icon: String, _ name: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(.secondary).frame(width: 30).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 15, weight: .semibold))
                Text(text).font(.system(size: 14)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String { switch scene { case .first: "Your photos,\nas a book."; case .noAccess: "No access to\nyour photos."; case .noPhotos: "No photos\nyet." } }
    private var button: String { switch scene { case .first: "Continue"; case .noAccess: "Open System Settings"; case .noPhotos: "Open Apple Photos" } }
    private func goOn() { stage.intro.goOn() }
}
