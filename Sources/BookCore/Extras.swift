/// What one payment in the App Store version unlocks. The self-built app has everything.
/// A book that is there can always be opened, changed and printed: only a new one, and a look, captions or notes the book does not have yet, are asked about.
public struct Extras: Sendable {
    public let isUnlocked: Bool
    public init(isUnlocked: Bool) { self.isUnlocked = isUnlocked }

    /// Years do not count, only trips, albums and other books of one's own.
    public func allowsBook(beside others: Int) -> Bool { isUnlocked || others < 1 }
    /// Words under and on photos: captions and notes.
    public func allowsCaptions(in book: YearBook) -> Bool { isUnlocked || book.months.contains { $0.pages.contains { $0.notes != nil || $0.placed.contains { $0.caption != nil } } } }
    public func allows(_ look: Look, in book: YearBook) -> Bool {
        isUnlocked || look == .white || book.cover.look == look || book.months.contains { $0.pages.contains { $0.look == look } }
    }
}
