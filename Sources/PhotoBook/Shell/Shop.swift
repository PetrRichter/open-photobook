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
    private(set) var isOpen = false
    private(set) var isBusy = false
    private(set) var price: String?
    private(set) var note: String?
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
        owned = await cashier.owns()
        if owned { goOn() } else if price == nil { price = try? await cashier.price() }
    }

    func offer(for wanted: (() -> Void)? = nil) {
        guard isSelling else { return }
        self.wanted = wanted; note = nil; isOpen = true
        if price == nil { Task { await look() } }
    }
    func close() { if isOpen { isOpen = false }; wanted = nil; note = nil }
    private func goOn() {
        let next = wanted
        if isOpen { close() }
        next?()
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
    }
}

/// The offer, in the middle of the window. What lies under it waits.
struct ShopPanel: View {
    let stage: Stage
    @FocusState private var hasKeys: Bool

    var body: some View {
        let shop = stage.shop
        ZStack {
            if shop.isOpen {
                Button { shop.close() } label: { Color.black.opacity(0.22).contentShape(.rect) }.buttonStyle(.plain).focusable(false).accessibilityHidden(true).transition(.opacity)
                VStack(spacing: 16) {
                    HStack(spacing: 5) { ForEach(Look.allCases.dropFirst(), id: \.self) { look in Swatch(look: look, side: 50).clipShape(.rect(cornerRadius: 9)).shadow(color: .black.opacity(0.2), radius: 3, y: 1) } }
                        .accessibilityHidden(true)
                    VStack(spacing: 5) {
                        Text("All Extras").font(.ui(size: 20, weight: .bold)).accessibilityAddTraits(.isHeader)
                        Text("Pay once. No subscription.").font(.ui(size: 13)).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        line("books.vertical", "As many trip and album books as you like")
                        line("paintpalette", "The looks Warm, Sky, Forest and Night")
                        line("text.below.photo", "Words under and on your photos")
                        line("checkmark.circle", "Books you have made always stay yours to change and print")
                    }
                    if let note = shop.note { Text(note).font(.ui(size: 12)).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
                    VStack(spacing: 8) {
                        Button { Task { await shop.buy() } } label: { Text(shop.price.map { "Unlock for \($0)" } ?? "Unlock").frame(maxWidth: .infinity) }
                            .buttonStyle(PanelButton(isProminent: true, height: 38))
                        HStack(spacing: 8) {
                            Button { Task { await shop.restore() } } label: { Text("Restore Purchase").fixedSize().frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false))
                            Button { shop.close() } label: { Text("Not Now").fixedSize().frame(maxWidth: .infinity) }.buttonStyle(PanelButton(isProminent: false))
                        }
                    }
                    .disabled(shop.isBusy)
                }
                .padding(24).frame(width: ui(360)).glassEffect(.regular, in: .rect(cornerRadius: 28))
                .focusable().focusEffectDisabled().focused($hasKeys)
                .onExitCommand { shop.close() }
                .onAppear { hasKeys = true }
                .onDisappear { stage.takeKeysBack() }
                .accessibilityElement(children: .contain).accessibilityLabel("All Extras").accessibilityAddTraits(.isModal)
                .transition(stage.reduceMotion ? .opacity : .scale(scale: 0.95).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.smooth(duration: 0.22), value: shop.isOpen)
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
