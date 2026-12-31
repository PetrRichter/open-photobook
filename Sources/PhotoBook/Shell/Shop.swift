import AppKit
import BookCore
import SwiftUI

enum Purchase { case bought, cancelled, waiting }

/// Whoever takes the money: the App Store, or a stand-in in tests and checks.
@MainActor protocol Cashier: AnyObject {
    func price() async throws -> String
    func buy() async throws -> Purchase
    /// Throws `CancellationError` when the person changed their mind.
    func restore() async throws
    func owns() async -> Bool
    /// Calls back when something was bought, allowed or paid back elsewhere.
    func watch(_ changed: @escaping @MainActor () async -> Void)
}

/// How VoiceOver names something that belongs to the extras while it is locked, as the lock says it to others.
func asExtra(_ name: String, _ isLocked: Bool) -> String { isLocked ? String(localized: "\(name), an extra") : name }

/// Beside whatever leads to the offer. VoiceOver hears it from `asExtra`.
struct SmallLock: View {
    var size = 9.0
    var body: some View { Image(systemName: "lock.fill").font(.ui(size: size, weight: .bold)).foregroundStyle(.secondary).accessibilityHidden(true) }
}
/// The name of a command in a menu, with a lock while it belongs to the extras.
struct ExtraName: View {
    let name: Text, isLocked: Bool
    init(_ name: Text, isLocked: Bool) { self.name = name; self.isLocked = isLocked }
    var body: some View { if isLocked { Label { name } icon: { Image(systemName: "lock.fill") }.labelStyle(.titleAndIcon) } else { name } }
}

/// The extras of the App Store version. Without a cashier, as in the self-built app, nothing is ever locked or offered.
@MainActor @Observable final class Shop {
    private let cashier: Cashier?
    private var owned = false
    private(set) var isOpen = false { didSet { if isOpen != oldValue { door.set(isOpen ? true : nil, .smooth(duration: 0.22)) } } }
    /// What the window shows of it.
    let door = Doorway<Bool>()
    private(set) var isBusy = false
    private(set) var price: String?
    private(set) var note: String?
    /// The price is on its way, or did not come: without it nobody has to decide.
    private(set) var isLoading = false
    private(set) var lacksPrice = false
    /// Why the offer came, where that is not plain.
    private(set) var reason: String?
    /// What the person was about to do; it goes on by itself after the purchase.
    @ObservationIgnored private var wanted: (() -> Void)?

    init(_ cashier: Cashier?) {
        self.cashier = cashier
        cashier?.watch { [weak self] in await self?.look() }
    }

    var isSelling: Bool { cashier != nil && !owned }
    var extras: Extras { Extras(isUnlocked: !isSelling) }

    /// Asks the App Store what is owned, and the price if it is still needed.
    func look() async {
        guard let cashier else { return }
        let asksPrice = price == nil && !isLoading
        if asksPrice { isLoading = true; lacksPrice = false }
        defer { if asksPrice { isLoading = false } }
        owned = await cashier.owns()
        if owned { return goOn() }
        guard asksPrice else { return }
        price = try? await cashier.price()
        lacksPrice = price == nil
    }

    func offer(because reason: String? = nil, for wanted: (() -> Void)? = nil) {
        guard isSelling else { return }
        self.reason = reason; self.wanted = wanted; note = nil; isOpen = true
        if price == nil { Task { await look() } }
    }
    /// While a purchase is on its way what was wanted is kept, for it may still succeed.
    func close() { if isOpen { isOpen = false }; note = nil; if !isBusy { wanted = nil } }
    /// Nothing is left to sell while the panel is open: it says thank you, unless something was wanted, which is answer enough.
    var isThanking: Bool { isOpen && !isSelling }
    private func goOn() {
        note = nil
        guard let next = wanted else { return }
        wanted = nil
        if isOpen { isOpen = false }
        next()
    }

    func buy() async {
        await ask { cashier in
            switch try await cashier.buy() {
            case .bought: self.owned = true; self.goOn()
            case .cancelled: break
            case .waiting: self.note = String(localized: "The purchase has to be approved first. The extras unlock by themselves then.")
            }
        }
    }
    func restore() async {
        await ask { cashier in
            try await cashier.restore()
            await self.look()
            if !self.owned { self.note = String(localized: "No earlier purchase was found for this Apple Account.") }
        }
    }
    private func ask(_ question: (Cashier) async throws -> Void) async {
        guard let cashier, !isBusy else { return }
        isBusy = true; note = nil
        do { try await question(cashier) } catch is CancellationError {} catch { note = String(localized: "The App Store did not answer. (\(error.localizedDescription))") }
        isBusy = false
        if !isOpen { wanted = nil }
    }
}

/// The offer, in the middle of the window. What lies under it waits.
struct ShopPanel: View {
    let stage: Stage
    @FocusState private var hasKeys: Bool

    var body: some View {
        let shop = stage.shop
        ZStack {
            if shop.door.shown != nil {
                Button { shop.close() } label: { Color.black.opacity(0.22).contentShape(.rect) }.buttonStyle(.plain).focusable(false).accessibilityHidden(true)
                    .through(shop.door).id(shop.door.openings).transition(.opacity)
                VStack(spacing: 16) { if shop.isThanking { thanks } else { offer } }
                .padding(24).frame(width: ui(360)).glassEffect(.regular, in: .rect(cornerRadius: 28))
                .focusable().focusEffectDisabled().focused($hasKeys)
                .onExitCommand { shop.close() }
                .onAppear { hasKeys = true }
                .onDisappear { stage.takeKeysBack() }
                .accessibilityElement(children: .contain).accessibilityLabel("All Extras").accessibilityAddTraits(.isModal)
                .through(shop.door).id(shop.door.openings).transition(stage.reduceMotion ? .opacity : .scale(scale: 0.95).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // While it fades out it still lies over the whole window, and would take the next click for itself.
        .allowsHitTesting(shop.isOpen)
    }

    @ViewBuilder private var offer: some View {
        let shop = stage.shop
        // The reason needs the room of the looks in a small window, and has nothing to do with them.
        if shop.reason == nil {
            HStack(spacing: 5) { ForEach(Look.allCases.dropFirst(), id: \.self) { look in Swatch(look: look, side: 50).clipShape(.rect(cornerRadius: 9)).shadow(color: .black.opacity(0.2), radius: 3, y: 1) } }
                .accessibilityHidden(true)
        }
        VStack(spacing: 5) {
            Text("All Extras").font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text("Pay once. No subscription.").font(.ui(size: 13)).foregroundStyle(.secondary)
        }
        if let reason = shop.reason { small(Text(reason), size: 13) }
        VStack(alignment: .leading, spacing: 9) {
            line("books.vertical", "As many trip and album books as you like")
            line("paintpalette", "The looks Warm, Sky, Forest and Night")
            line("text.below.photo", "Words under and on your photos")
            line("checkmark.circle", "Books you have made always stay yours to change and print")
        }
        if let note = shop.note { small(Text(note)) } else if shop.lacksPrice { small(Text("The price could not be loaded.")) }
        VStack(spacing: 8) {
            Button { Task { if shop.lacksPrice { await shop.look() } else { await shop.buy() } } } label: {
                Group { if shop.isBusy || shop.isLoading { ProgressView().controlSize(.small).environment(\.colorScheme, .dark) } else { main } }.frame(maxWidth: .infinity)
            }
            .buttonStyle(PanelButton(isProminent: true, height: 38)).disabled(shop.isLoading).accessibilityLabel(main)
            HStack(spacing: 8) {
                Button { Task { await shop.restore() } } label: { Text("Restore Purchase").fixedSize().frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false))
                Button { shop.close() } label: { Text("Not Now").fixedSize().frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false))
            }
        }
        .disabled(shop.isBusy)
    }
    /// Nobody buys before the price is known.
    private var main: Text {
        if stage.shop.lacksPrice { return Text("Try Again") }
        return stage.shop.price.map { Text("Unlock for \($0)") } ?? Text("Unlock")
    }

    @ViewBuilder private var thanks: some View {
        Image(systemName: "checkmark.circle.fill").font(.ui(size: 40, weight: .semibold)).foregroundStyle(.tint).accessibilityHidden(true)
        VStack(spacing: 5) {
            Text("All Extras").font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text("All extras are unlocked. Thank you.").font(.ui(size: 13)).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        Button { stage.shop.close() } label: { Text("Done").frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: true, height: 38))
    }

    private func small(_ text: Text, size: Double = 12) -> some View {
        text.font(.ui(size: size)).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }
    private func line(_ icon: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).foregroundStyle(.tint).frame(width: ui(20)).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.ui(size: 13, weight: .medium))
    }
}
