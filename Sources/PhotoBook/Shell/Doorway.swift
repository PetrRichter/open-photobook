import SwiftUI

/// The way of a panel into the window and out of it. Whoever has the panel says at once whether it is open; `shown` is what the window holds of it.
/// SwiftUI now and then leaves out a panel that comes back while the old one is still leaving, also under another id, and it stays out until it is closed and
/// opened once more. So one that is opened again waits here until the old one has left.
@MainActor @Observable final class Doorway<Panel> {
    private(set) var shown: Panel? = nil { didSet { if shown != nil, oldValue == nil { openings += 1 } } }
    /// How often it came into the window. Each time it is a new view.
    private(set) var openings = 0
    /// The opening whose panel is in the window, from the moment it comes until its way out has ended, and how many parts of it are there:
    /// while one page of a panel takes the place of another there are two.
    @ObservationIgnored private var inWindow: (opening: Int, parts: Int)?
    @ObservationIgnored private var coming: Task<Void, Never>?

    func set(_ new: Panel?, _ animation: Animation?) {
        coming?.cancel(); coming = nil
        guard new != nil, shown == nil, inWindow != nil else { return withAnimation(animation) { shown = new } }
        coming = Task { [weak self] in
            // Better a try than none. Not sooner: the spring of the bookshelf alone takes some 0.7 s to come to rest, on a slow Mac longer, and
            // what comes in before that is what gets lost.
            let end = ContinuousClock.now + .seconds(2)
            while self?.inWindow != nil, ContinuousClock.now < end, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(15)) }
            guard let self, !Task.isCancelled else { return }
            withAnimation(animation) { self.shown = new }
        }
    }
    /// The panel tells of itself. One that leaves late says nothing about the one that came after it.
    func came(_ opening: Int) { inWindow = (opening, inWindow?.opening == opening ? (inWindow?.parts ?? 0) + 1 : 1) }
    func left(_ opening: Int) {
        guard let now = inWindow, now.opening == opening else { return }
        inWindow = now.parts > 1 ? (opening, now.parts - 1) : nil
    }
}

extension View {
    /// For each part of a panel that comes and goes through `door`; the panel also needs `door.openings` in its id.
    func through<Panel>(_ door: Doorway<Panel>) -> some View {
        let opening = door.openings
        return onAppear { door.came(opening) }.onDisappear { door.left(opening) }
    }
}
