import BookCore
import Foundation

/// Which months stand side by side on the wall, and in how many rows each line has its spreads, so that the year fills the window.
/// It only depends on how much room every month needs. A month without pages gets the room its pages will take, so filling it moves
/// no other month.
struct WallShape: Equatable {
    /// `high` is a square page's height.
    static let wide = 200.0, high = 100.0, gapX = 14.0, gapY = 20.0, title = 52.0, betweenX = 46.0, betweenY = 44.0

    /// `items` counts the cover as 0 and then the months. `stretch` is what every gap between two spreads gets on top, so that the line
    /// ends at the right edge; between two months it is `monthStretch` times as much.
    struct Line: Equatable { let items: Range<Int>, rows: Int, stretch: Double }
    private(set) var lines: [Line] = [], width = 1.0, between = betweenY
    static let monthStretch = 2.5

    /// How many places a month needs: its spreads or, if that is more, those its photos will fill, and one for loose photos. In a month with pages
    /// loose photos count only as far as filling leaves some: a book that was cut short is not drawn small for hundreds of them.
    static func places(spreads: Int, placed: Int, loose: Int) -> Int {
        let photos = spreads == 0 ? loose : placed + min(loose, max(placed, 26))
        // Measured: about 6 photos on a page, and 8 of 100 are near-identical.
        return max(spreads, Int(((1 + Double(photos) / 6.5).rounded(.up) / 2).rounded(.up))) + 1
    }
    static func height(_ rows: Int, _ high: Double = high) -> Double { Double(rows) * (high + gapY) - gapY }
    /// How high the cover is: at most three rows.
    static func cover(_ rows: Int, _ high: Double = high) -> Double { height(min(rows, 3), high) }
    static func columns(_ places: Int, _ rows: Int) -> Int { (places + rows - 1) / rows }

    /// What a line would look like. `ugly` is measured in units of height, like everything that is compared here.
    private struct Option {
        let from: Int, rows: Int, high: Double
        var end: Int, width = 0.0, gaps = 0.0, ribbon = 0.0, tall = 0.0, waste = 0.0
        var ugly: Double { 60 * ribbon + 90 * tall + 40 * waste }
        var height: Double { title + WallShape.height(rows, high) + betweenY }

        init(from: Int, rows: Int, high: Double) { self.from = from; self.rows = rows; self.high = high; end = from }
        mutating func add(_ places: [Int]) {
            if end > from { width += betweenX; gaps += monthStretch }
            if end == 0 { width += cover(rows, high) * WallShape.high / high } else {
                let need = places[end - 1], columns = WallShape.columns(need, rows), used = WallShape.columns(need, columns)
                width += Double(columns) * (wide + gapX) - gapX; gaps += Double(columns - 1)
                // A month should fill the window when the camera flies there: neither a ribbon nor a tower.
                let aspect = Double(columns) * (wide + gapX) / (WallShape.height(rows, high) + title)
                ribbon = max(ribbon, aspect - 3)
                if need > 3 { tall = max(tall, 0.9 - aspect) }
                waste = max(waste, 1 - Double(used) / Double(rows))
            }
            end += 1
        }
        /// Its height, and how bad it looks in a wall this wide.
        func cost(_ width: Double) -> Double { height + ugly + 30 * pow(max((width - self.width) / max(gaps, 0.5) / gapX - 0.5, 0), 1.3) }
    }

    /// `shape` is the width of the room on screen divided by its height. `old` is the wall until now: it keeps its lines as long as they
    /// are still nearly the best ones, so that a month that got more pages than expected does not throw the others about.
    init(places: [Int], shape: Double, high: Double = high, keeping old: WallShape? = nil) {
        let count = places.count + 1
        var best = Double.infinity, chosen: [Option] = []
        func look(at lines: [Option], _ width: Double, favour: Double = 1) {
            let height = lines.map(\.height).reduce(0, +)
            let total = (max(width / shape, height - Self.betweenY) + lines.map { $0.cost(width) }.reduce(0, +) - height) * favour
            if total < best || total == best && width < self.width { best = total; chosen = lines; self.width = width }
        }

        var ending: [[Option]] = Array(repeating: [], count: count + 1)
        for rows in 1...8 { for from in 0..<count {
            var line = Option(from: from, rows: rows, high: high)
            for _ in from..<count { line.add(places); ending[line.end].append(line) }
        } }
        // A book of many albums has thousands of widths; a part of them, evenly picked, gives a wall as good.
        let widths = Set(ending.joined().map(\.width)).sorted()
        for width in stride(from: 0, to: widths.count, by: widths.count / 1000 + 1).map({ widths[$0] }) {
            // The best lines for this width, built up item by item.
            var cost = [0.0] + Array(repeating: Double.infinity, count: count), way: [Option?] = Array(repeating: nil, count: count + 1)
            for end in 1...count {
                for line in ending[end] where line.width <= width && cost[line.from] < .infinity {
                    let sum = cost[line.from] + line.cost(width)
                    if sum < cost[end] { cost[end] = sum; way[end] = line }
                }
            }
            var lines: [Option] = [], end = count
            while end > 0, let line = way[end] { lines.insert(line, at: 0); end = line.from }
            if end == 0 { look(at: lines, width) }
        }
        if let old, old.lines.last?.items.upperBound == count {
            let lines = old.lines.map { line in var option = Option(from: line.items.lowerBound, rows: line.rows, high: high); for _ in line.items { option.add(places) }; return option }
            look(at: lines, lines.map(\.width).max()!, favour: 0.7)
        }
        lines = chosen.map { Line(items: $0.from..<$0.end, rows: $0.rows, stretch: $0.gaps > 0 ? (width - $0.width) / $0.gaps : 0) }
        // What is left below goes between the lines.
        let height = chosen.map(\.height).reduce(0, +) - Self.betweenY
        between = Self.betweenY + clamp((width / shape - height) / Double(max(lines.count - 1, 1)), 0, 50)
    }
}
