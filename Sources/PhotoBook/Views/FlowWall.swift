import Foundation

/// The year as a wall of photos that fills the window: the closed book on top, where the window's title and buttons are, and below it a
/// cell for each month, with its name on a strip above the photos.
enum FlowWall {
    static let gap = 3.0, name = 26.0
    static func photos(_ cell: CGRect) -> CGRect { CGRect(x: cell.minX, y: cell.minY + name, width: cell.width, height: cell.height - name) }
    /// Photos of a month without pages.
    static let pale = 0.5

    static func hero(_ size: CGSize) -> CGRect { CGRect(x: 0, y: 0, width: size.width, height: (size.height * 0.4).rounded()) }
    static func cover(_ size: CGSize, _ tall: Double = 1) -> CGRect {
        // In a low window it would reach under the title and the buttons.
        let hero = hero(size), bar = 20 + 40 * Reading.saved, high = min(hero.height * 0.74, hero.maxY - 14 - bar).rounded(), side = high / tall
        return CGRect(x: (hero.midX - side / 2).rounded(), y: max(hero.midY - high / 2 + 10, bar).rounded(), width: side, height: high)
    }

    /// What stays free for the bar at the bottom: in a low window it would lie over most of the last row, in a high one it covers little.
    static func foot(_ size: CGSize) -> Double { 76 * clamp((900 - size.height) / 200, 0, 1) }

    /// As many rows as give cells the shape of two photos side by side.
    static func cells(_ count: Int, _ size: CGSize) -> [CGRect] {
        guard count > 0 else { return [] }
        let top = hero(size).maxY + gap, room = size.height - top - foot(size)
        func ugly(_ rows: Int) -> Double { abs(log(size.width / (Double(count) / Double(rows)).rounded(.up) / (room / Double(rows)) / 1.9)) }
        let rows = (1...count).min { ugly($0) < ugly($1) }!
        return (0..<rows).flatMap { row -> [CGRect] in
            let columns = (row + 1) * count / rows - row * count / rows, w = (size.width + gap) / Double(columns), h = (room + gap) / Double(rows)
            return (0..<columns).map { CGRect(x: Double($0) * w, y: top + Double(row) * h, width: w - gap, height: h - gap) }
        }
    }

    /// Where the button of a month without pages goes: what the name leaves free of its strip.
    @MainActor static func button(_ cell: CGRect, after text: String) -> CGRect {
        let x = cell.minX + 18 + min(PagePainter.nameWidth(text, height: 17), cell.width - 64)
        return CGRect(x: x, y: cell.minY, width: cell.maxX - 6 - x, height: name)
    }

    /// Rows of the same height that end at the same edge. Very wide or tall photos are cut a little.
    static func mosaic(_ aspects: [Double], in cell: CGRect) -> [CGRect] {
        let count = aspects.count, gap = 1.5
        var rows = min(max(Int((0.74 * Double(count) * cell.height / cell.width).squareRoot().rounded()), 1), max(count, 1))
        // A few photos in a large cell would be one row of tall strips: rather two rows, if that cuts the photos less.
        let shape: Double = cell.width / cell.height, strip: Double = shape / Double(max(count, 1))
        if rows == 1, count > 3, strip < 0.52 {
            func cut(_ tile: Double) -> Double { aspects.map { abs(log(tile / $0)) }.reduce(0, +) }
            if cut(4 * strip) < cut(strip) { rows = 2 }
        }
        let h = (cell.height + gap) / Double(rows)
        return (0..<rows).flatMap { row -> [CGRect] in
            let mine = aspects[(row * count / rows)..<((row + 1) * count / rows)].map { clamp($0, 0.66, 1.6) }
            let k = (cell.width - gap * Double(mine.count - 1)) / mine.reduce(0, +)
            var x = cell.minX
            return mine.map { aspect in defer { x += aspect * k + gap }; return CGRect(x: x, y: cell.minY + Double(row) * h, width: aspect * k, height: h - gap) }
        }
    }

    /// A month's double pages in its cell, below its name, as large as they fit.
    static func spreads(_ count: Int, in cell: CGRect, _ tall: Double = 1) -> [CGRect] {
        guard count > 0 else { return [] }
        let area = photos(cell).insetBy(dx: 10, dy: 5), gap = 8.0
        func side(_ columns: Int) -> Double {
            let rows = (count + columns - 1) / columns
            return min((area.width - gap * Double(columns - 1)) / Double(columns) / 2, (area.height - gap * Double(rows - 1)) / Double(rows) / tall)
        }
        let columns = (1...count).max { side($0) < side($1) }!, s = max(side(columns), 1), h = s * tall, rows = (count + columns - 1) / columns
        let left = area.midX - (Double(columns) * (2 * s + gap) - gap) / 2, top = area.midY - (Double(rows) * (h + gap) - gap) / 2
        return (0..<count).map { CGRect(x: left + Double($0 % columns) * (2 * s + gap), y: top + Double($0 / columns) * (h + gap), width: 2 * s, height: h) }
    }
}
