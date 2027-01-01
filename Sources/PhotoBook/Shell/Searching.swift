import SwiftUI

/// The rows of a list with folders, as far as those are unfolded. While something is searched for: what has these words in its name, however deep it lies, under
/// the folders it lies in.
func rowsInSight<Item>(_ items: [Item], _ words: String = "", depth: Int = 0, name: (Item) -> String, inside: (Item) -> [Item], isUnfolded: (Item) -> Bool) -> [(item: Item, depth: Int)] {
    var rows: [(item: Item, depth: Int)] = []
    for item in items {
        let below = words.isEmpty && !isUnfolded(item) ? [] : rowsInSight(inside(item), words, depth: depth + 1, name: name, inside: inside, isUnfolded: isUnfolded)
        if words.isEmpty || !below.isEmpty || name(item).localizedStandardContains(words) { rows.append((item, depth)); rows += below }
    }
    return rows
}

/// Over a long list of albums.
struct AlbumSearch: View {
    /// With fewer albums than this they are all in sight, or nearly.
    static let least = 13
    @Binding var words: String
    /// For the side bar, beside which the book can be worked on: Command-Delete is for the words then, not for the page.
    var isTyped: Binding<Bool>?
    @FocusState private var hasKeys: Bool

    init(words: Binding<String>, isTyped: Binding<Bool>? = nil) { _words = words; self.isTyped = isTyped }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.ui(size: 12, weight: .medium)).foregroundStyle(.secondary).accessibilityHidden(true)
            TextField("Search Albums", text: $words).textFieldStyle(.plain).font(.ui(size: 13)).autocorrectionDisabled().focused($hasKeys)
            if !words.isEmpty {
                Button { words = "" } label: { Image(systemName: "xmark.circle.fill").font(.ui(size: 12)).foregroundStyle(.secondary).contentShape(.circle) }.buttonStyle(.plain).accessibilityLabel("Clear").help("Clear")
            }
        }
        .padding(.horizontal, 12).frame(height: ui(32)).background { Ground(Capsule(), 0.06) }
        .onChange(of: hasKeys) { isTyped?.wrappedValue = hasKeys }.onDisappear { isTyped?.wrappedValue = false }
    }
}
