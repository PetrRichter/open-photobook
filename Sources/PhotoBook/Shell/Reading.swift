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
    let name: LocalizedStringResource, icon: String
    init(_ name: LocalizedStringResource, _ icon: String) { self.name = name; self.icon = icon }
    var body: some View {
        VStack(spacing: 1) {
            Image(systemName: icon).font(.ui(size: 13, weight: .medium)).frame(height: ui(17))
            Text(name).font(.ui(size: 10, weight: .medium)).opacity(0.7).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, ui(7)).frame(minWidth: ui(46)).fixedSize(horizontal: true, vertical: false)  // in a full bar long names would lie over each other
    }
}

extension Font {
    /// The font of the app's controls; a view that uses it follows the switch by itself.
    @MainActor static func ui(size: Double, weight: Weight = .regular) -> Font { .system(size: size * Reading.shared.scale, weight: weight) }
}
