import Foundation

// How many pages: a wish for a chapter (`MonthBook.length`) or for the whole book (`Cover.length`), as the app counts. With one the photos get more or less room, and when the
// pages are full the weaker ones wait in the tray. Without one nothing here is asked, and the pages come out as they always did.

/// So many photos on a page at most, on average, when fewer pages are wished for. The layouts were tuned on pages of up to 12.
let fullestPage = 12

/// What making pages will come to, before a photo was looked at.
public struct Likely: Hashable, Sendable {
    /// As they are printed: each chapter fills its last double page.
    public let pages: Int
    /// Photos that will wait in the tray because there is no room for them.
    public let left: Int
    public init(pages: Int, left: Int) { self.pages = pages; self.left = left }
    public static func + (a: Likely, b: Likely) -> Likely { Likely(pages: a.pages + b.pages, left: a.left + b.left) }
    public static let nothing = Likely(pages: 0, left: 0)
}

/// `all` shared out in proportion to `weights`, each part at least `least` and at most `most`. It is less in all when no part can take more.
func sharedOut(_ all: Int, by weights: [Int], least: [Int], most: [Int]) -> [Int] {
    var parts = least
    for _ in 0..<max(all - least.reduce(0, +), 0) {
        var best: (at: Int, want: Double)?
        for i in parts.indices where parts[i] < most[i] {
            let want = Double(weights[i]) / Double(2 * parts[i] + 1)
            if best.map({ want > $0.want }) ?? true { best = (i, want) }
        }
        guard let best else { break }
        parts[best.at] += 1
    }
    return parts
}

/// How many pages each chapter may have, so that all of them together have `length`: by its number of photos, in double pages, because each begins on a left page.
/// `fixed` are the pages of chapters that stay as they are, or have a wish of their own; those have no share.
public func shares(of length: Int, photos: [Int: Int], fixed: [Int: Int] = [:]) -> [Int: Int] {
    let chapters = photos.filter { $0.value > 0 && fixed[$0.key] == nil }.keys.sorted(), counts = chapters.map { photos[$0] ?? 0 }
    let taken = fixed.values.map { ($0 + 1) / 2 }.reduce(0, +)
    let parts = sharedOut((length + 1) / 2 - taken, by: counts, least: counts.map { _ in 1 }, most: counts.map { max(($0 + 1) / 2, 1) })
    return Dictionary(uniqueKeysWithValues: zip(chapters, parts.map { 2 * $0 }))
}

/// Splits photos (sorted by date) into so many pages, all about as full, preferring to break where time passed. More pages than photos there are not.
func splitIntoPages(_ photos: [Photo], pages: Int) -> [[Photo]] {
    let n = photos.count
    if n == 0 { return [] }
    let k = min(max(pages, 1), n), t = Double(n) / Double(k), biggest = max(Int(t * 1.6), Int(t.rounded(.up)) + 1)
    /// A page ends near where it would if all were the same size, so only that much is tried.
    func ends(_ page: Int) -> ClosedRange<Int> { let middle = Int((Double(page) * t).rounded()); return max(page, middle - 2 * biggest)...min(n - (k - page), middle + 2 * biggest) }
    var best = [0: 0.0], cuts: [[Int: Int]] = []
    for page in 1...k {
        var new: [Int: Double] = [:], cut: [Int: Int] = [:]
        for end in page == k ? n...n : ends(page) {
            for start in max(0, end - biggest)..<end {
                guard let before = best[start] else { continue }
                var cost = before + pow(Double(end - start) - t, 2) / t
                if start > 0 {
                    let minutes = photos[start].date.timeIntervalSince(photos[start - 1].date) / 60
                    cost -= 1.5 * min(1, log10(1 + max(0, minutes)) / 3)
                }
                if cost < new[end] ?? .infinity { new[end] = cost; cut[end] = start }
            }
        }
        best = new; cuts.append(cut)
    }
    var parts: [[Photo]] = [], end = n
    for cut in cuts.reversed() { guard let start = cut[end] else { break }; parts.append(Array(photos[start..<end])); end = start }
    return parts.reversed()
}

/// So many of these photos: all that have to `stay`, then the best of every day, then more of each day by how many it has.
func strongest(_ photos: [Photo], _ count: Int, stay: Set<String>, quality: [String: Double], day: (Photo) -> Date) -> [Photo] {
    if photos.count <= count { return photos }
    let free = photos.filter { !stay.contains($0.id) }
    func isBetter(_ a: Photo, _ b: Photo) -> Bool {
        let x = quality[a.id, default: 0], y = quality[b.id, default: 0]
        return x == y ? (a.date, a.id) < (b.date, b.id) : x > y
    }
    var ranked: [(rank: Double, photo: Photo)] = []
    for all in Dictionary(grouping: free, by: day).values {
        for (i, photo) in all.sorted(by: isBetter).enumerated() { ranked.append((i == 0 ? 0 : (Double(i) + 0.5) / Double(all.count), photo)) }
    }
    ranked.sort { $0.rank == $1.rank ? isBetter($0.photo, $1.photo) : $0.rank < $1.rank }
    let kept = Set(ranked.prefix(max(count - (photos.count - free.count), 0)).map(\.photo.id))
    return photos.filter { stay.contains($0.id) || kept.contains($0.id) }
}

extension YearBook {
    /// How many pages the wishes give each of these chapters, by how many photos each has; those without one are missing. A chapter's own wish counts first.
    public func lengths(photos: [Int: Int]) -> [Int: Int] {
        var own: [Int: Int] = [:]
        for month in months { if let length = month.length { own[month.month] = length } }
        guard let length = cover.length else { return own }
        // Pages whose photos are no longer there stay as they are too.
        var fixed = own
        for month in months where photos[month.month] == nil && fixed[month.month] == nil && !month.pages.isEmpty { fixed[month.month] = month.pages.count }
        return shares(of: length, photos: photos, fixed: fixed).merging(own) { $1 }
    }

    /// About what `fill` will make of these photos. Of what came over the years about one in twelve is near-identical to another one; where pages were made before,
    /// those lie in the tray already.
    public func likely(month number: Int, from sources: [Source], favourites: Set<String> = [], length: Int?) -> Likely {
        let isNew = month(number)?.pages.isEmpty ?? true, here = offered(for: number, sources, favourites) { _, _ in nil }
        let some = here.map { source in
            let kept = source.photos.enumerated().filter { !isNew || $0.offset % 12 != 5 }.map(\.element)
            return Source(name: source.name, photos: kept, clocks: source.clocks)
        }
        let opener = chooseOpener(some, aside: [], quality: [:], favourites: favourites, tall: tall)
        let book = draft(year: year, month: number, part: part(number), sources: some, aside: [], opener: opener, wish: length.map { Wish(pages: $0, stay: staying(number, favourites), quality: [:]) })
        if book.pages.allSatisfy(\.placed.isEmpty) { return .nothing }
        return Likely(pages: book.pages.count + book.pages.count % 2, left: book.leftOut?.weaker?.count ?? 0)
    }
    /// What a wish for fewer pages never takes out: favourites, and what a hand put there.
    func staying(_ number: Int, _ favourites: Set<String>) -> Set<String> { favourites.union(month(number)?.byHand ?? []) }
}

/// About how many pages a new book will have that is made of these chapters, with a wish for its length. `photos` are those of each chapter; one that several have
/// counts in the first.
public func likely(_ chapters: [OwnBook.Chapter], photos: [[Photo]], clocks: Clocks = .home, length: Int) -> Likely {
    let own = OwnBook(number: OwnBook.numbers.lowerBound, name: "", chapters: chapters), book = YearBook(cover: Cover(year: own.number, name: ""), own: own)
    var used: Set<String> = [], mine: [Int: [Photo]] = [:]
    for (i, all) in photos.enumerated() { mine[i + 1] = all.filter { used.insert($0.id).inserted } }
    let lengths = shares(of: length, photos: mine.mapValues(\.count))
    return mine.keys.sorted().reduce(.nothing) { sum, number in
        sum + book.likely(month: number, from: [Source(name: chapters[number - 1].name, photos: mine[number] ?? [], clocks: clocks)], length: lengths[number])
    }
}
