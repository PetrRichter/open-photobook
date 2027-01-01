import SwiftUI

/// How large the app's own words and buttons are. Pages and what is printed do not change with it.
@MainActor @Observable final class Reading {
    static let shared = Reading()
    nonisolated static let key = "largerText"

    var isLarge = UserDefaults.standard.bool(forKey: key) { didSet { UserDefaults.standard.set(isLarge, forKey: Self.key) } }
    var scale: Double { isLarge ? 1.25 : 1 }
    /// The smallest window: the open side bar beside the 460 points `Stage.fitInset` keeps for the book.
    var leastWidth: Double { isLarge ? 900 : 820 }
    /// The same as `scale`, for layouts, which SwiftUI may work out on any thread.
    nonisolated static var saved: Double { UserDefaults.standard.bool(forKey: key) ? 1.25 : 1 }
}

/// The window never gets smaller than its side bar and a readable page need, and follows the switch.
struct LeastWindow: ViewModifier {
    func body(content: Content) -> some View { content.frame(minWidth: Reading.shared.leastWidth, minHeight: 560) }
}

/// The size of a button, bar or card of the app; it grows with the words in it.
@MainActor func ui(_ size: Double) -> Double { size * Reading.shared.scale }

/// A symbol with its name under it. The name is part of the button's label already, so VoiceOver does not hear it twice.
struct NamedIcon: View {
    let name: LocalizedStringResource, icon: String, isOn: Bool, sign: Color?
    /// `isOn`: the symbol may have the accent colour, its small name is too hard to read in it. `sign`: the symbol is a warning in this colour.
    init(_ name: LocalizedStringResource, _ icon: String, isOn: Bool = false, sign: Color? = nil) { self.name = name; self.icon = icon; self.isOn = isOn; self.sign = sign }
    var body: some View {
        VStack(spacing: 1) {
            // Only a warning has a colour of its own. Without one it takes the tint around it, which `.foreground` would not: that is the ink.
            Group { if let sign { symbol.foregroundStyle(sign) } else { symbol } }.frame(height: ui(17))
            // `Color.primary` and not `.primary`: that would be the first step of the colour around it.
            Text(name).font(.ui(size: 10, weight: .medium)).foregroundStyle(isOn ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.foreground)).opacity(isOn ? 1 : 0.7).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, ui(7)).frame(minWidth: ui(46)).fixedSize(horizontal: true, vertical: false)  // in a full bar long names would lie over each other
    }
    private var symbol: some View { Image(systemName: icon).font(.ui(size: 13, weight: .medium)) }
}

/// The faint ground of a chosen segment or a field. It gets a line around it for whoever asked macOS for more contrast.
struct Ground<Outline: InsettableShape>: View {
    let outline: Outline, strength: Double, dark: Double
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme
    /// `dark` is its strength in dark mode, where the glass of a panel leaves little of a faint ground.
    init(_ outline: Outline, _ strength: Double, dark: Double? = nil) { self.outline = outline; self.strength = strength; self.dark = dark ?? strength }
    var body: some View {
        outline.fill(.primary.opacity(scheme == .dark ? dark : strength)).overlay { if contrast == .increased { outline.strokeBorder(Color.primary, lineWidth: 1) } }
    }
}

/// The faint light on a plain button while the pointer is on it. One that is off, or already chosen, stays as it is.
private struct Pointed<Outline: InsettableShape>: ViewModifier {
    let outline: Outline, isChosen: Bool
    @State private var isPointed = false
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        // Only there while it is lit: one on every button at all times costs Flow a little while it travels.
        content.overlay { if isPointed, isEnabled, !isChosen { Ground(outline, 0.07, dark: 0.12).allowsHitTesting(false).transition(.opacity) } }
            .onHover { isIn in withAnimation(.easeOut(duration: 0.12)) { isPointed = isIn } }
    }
}
extension View {
    func pointed(_ outline: some InsettableShape, unless isChosen: Bool = false) -> some View { modifier(Pointed(outline: outline, isChosen: isChosen)) }
}

extension Font {
    /// The font of the app's controls; a view that uses it follows the switch by itself.
    @MainActor static func ui(size: Double, weight: Weight = .regular) -> Font { .system(size: size * Reading.shared.scale, weight: weight) }
}
