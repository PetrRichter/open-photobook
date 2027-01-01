import BookCore
import Foundation

/// The photos the grid shows, in order, and where a new month starts. Made away from the main thread when there are many.
struct Listing: Sendable {
    struct Group: Sendable { let name: String, month: Int?; let range: Range<Int> }
    private(set) var photos: [Photo] = [], index: [String: Int] = [:], groups: [Group] = []

    init() {}
    init(_ months: [(name: String, month: Int?, photos: [Photo])]) {
        photos.reserveCapacity(months.reduce(0) { $0 + $1.photos.count }); index.reserveCapacity(photos.capacity)
        for month in months {
            let start = photos.count
            for photo in month.photos where index[photo.id] == nil { index[photo.id] = photos.count; photos.append(photo) }
            if photos.count > start { groups.append(Group(name: month.name, month: month.month, range: start..<photos.count)) }
        }
    }
    /// Any photos, by the month they were taken in.
    static func byDate(_ photos: [Photo], clocks: Clocks = .home) -> Listing {
        let calendar = bookCalendar
        func name(_ date: Date) -> String { "\(shortMonth(monthNames[calendar.component(.month, from: date) - 1])) \(calendar.component(.year, from: date))" }
        var months: [(name: String, month: Int?, photos: [Photo])] = [], end = Date.distantPast
        let dated = photos.map { (photo: $0, date: clocks.date($0)) }.sorted { ($0.date, $0.photo.id) < ($1.date, $1.photo.id) }
        for (photo, date) in dated {
            if months.isEmpty || date >= end {
                end = calendar.dateInterval(of: .month, for: date)?.end ?? .distantFuture
                months.append((date.timeIntervalSince1970 < -3_000_000_000 ? "" : name(date), nil, []))
            }
            months[months.count - 1].photos.append(photo)
        }
        return Listing(months)
    }
    func without(_ used: Set<String>) -> Listing {
        Listing(groups.map { group in (group.name, group.month, photos[group.range].filter { !used.contains($0.id) }) })
    }
    func group(of i: Int) -> Int? {
        var low = 0, high = groups.count
        while low < high { let middle = (low + high) / 2; if groups[middle].range.upperBound <= i { low = middle + 1 } else { high = middle } }
        return low < groups.count ? low : nil
    }
    /// The first photo taken at this time or later.
    func first(from date: Date) -> Int {
        var low = 0, high = photos.count
        while low < high { let middle = (low + high) / 2; if photos[middle].date < date { low = middle + 1 } else { high = middle } }
        return low
    }
}

/// How the window is divided: square photos from edge to edge on the left, the open book in the middle of the rest.
struct LiveFrame: Equatable {
    static let gap = 2.0, top = 70.0
    let size: CGSize
    /// The grid's part of the window's width.
    let share: Double
    let count: Int
    /// How high a page is that is 1 wide.
    let tall: Double
    let columns: Int, cell: Double, left: Double

    /// `window`: how wide the whole window is, where the open side bar takes some of it. The photos keep their size when it opens.
    init(size: CGSize, share: Double, count: Int, tall: Double = 1, window: Double = 0) {
        self.size = size; self.share = share; self.count = count; self.tall = tall
        // A narrow grid keeps its photos large and slides out to the left.
        // At the usual place three whole columns have to stand there, also in the smallest window.
        let least: Double = min(300, Self.normal * max(window, size.width))
        let width: Double = min(max(share * size.width, least), max(size.width, least))
        columns = max(3, Int((width / (width > 820 ? 146 : 118)).rounded()))
        cell = (width - Self.gap * Double(columns - 1)) / Double(columns)
        left = min(share * size.width - width, 0)
    }
    var pitch: Double { cell + Self.gap }
    var split: Double { share * size.width }

    func rect(_ i: Int) -> CGRect { CGRect(x: left + Double(i % columns) * pitch, y: Self.top + Double(i / columns) * pitch, width: cell, height: cell) }
    var height: Double { Self.top + Double((count + columns - 1) / columns) * pitch - Self.gap + 96 }
    /// How far down the grid can be scrolled.
    var end: Double { max(height - size.height, 0) }
    func rows(from top: Double, to bottom: Double) -> Range<Int> {
        let first = max(Int((top - Self.top) / pitch), 0), last = max(Int(((bottom - Self.top) / pitch).rounded(.up)), first)
        return min(first * columns, count)..<min(last * columns, count)
    }

    /// The photo the eye rests on. At the very top that is the first one and at the end the last one, so that the book reaches both.
    func eye(_ top: Double) -> Int {
        let part = end > 0 ? clamp(top / end, 0, 1) : 0, row = max(top + part * size.height - Self.top, 0) / pitch
        let across = (row - row.rounded(.down)) * Double(columns), i = Int(row) * columns + Int(across)
        return min(max(i, 0), max(count - 1, 0))
    }
    /// How far to scroll so that the eye rests at this height of the grid.
    func top(for y: Double) -> Double { clamp(y / (1 + size.height / max(end, 1)), 0, end) }
    /// How far to scroll so that the eye rests on this photo: `eye` goes along a row while the grid moves by one.
    func top(toSee i: Int) -> Double { top(for: Self.top + (Double(i / columns) + (Double(i % columns) + 0.5) / Double(columns)) * pitch) }

    /// So much of the folded side bar's room the open book takes.
    static let nearer = 28.0
    /// The left page. When the grid takes the whole width, the book becomes a small one in the corner.
    var page: CGRect {
        let rest = max(size.width - split - Rail.room + Self.nearer, 10), t = smooth((share - 0.74) / 0.2), small = min(300, size.width * 0.3)
        let large = max(120, min((rest - 76) / 2, (size.height - 276) / tall)), side = mix(large, small / 2, t)
        // In the middle of the rest, but where that is narrow rather towards the edge than over the grid.
        let x = min(mix(split + max(rest / 2, side + 3), size.width - small / 2 - 26, t), size.width - side - 16)
        let y = mix((size.height - 66) / 2 + 2, size.height - small * tall / 4 - 108, t)
        return CGRect(x: x - side, y: y - side * tall / 2, width: side, height: side * tall)
    }
    var isSmall: Bool { share > 0.82 }

    /// Where the divider comes to rest after it was let go.
    static func snapped(_ share: Double, speed: Double) -> Double {
        let x = clamp(share + clamp(speed * 0.1, -0.14, 0.14), 0, 1)
        if x < 0.17 { return 0 }
        if x > 0.76 { return 1 }
        return [Self.normal, 0.5].first { abs(x - $0) < 0.055 } ?? x
    }
    static let normal = 0.33
}
