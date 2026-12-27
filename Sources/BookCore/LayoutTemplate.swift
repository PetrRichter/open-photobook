import Foundation

/// A ready-made arrangement to choose for a page. Photos are cropped to its cells.
public struct LayoutTemplate: Identifiable, Hashable, Sendable {
    public let id: String
    /// Stripes across the page, each cut into cells. The numbers are relative sizes.
    let stripes: [(size: Double, cells: [Double])]
    let columns: Bool  // stripes stand side by side instead of on top of each other

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private init(_ columns: Bool, _ stripes: [(size: Double, cells: [Double])]) {
        self.columns = columns
        self.stripes = stripes
        id = (columns ? "c" : "r") + stripes.map { s in "\(s.size):" + s.cells.map { "\($0)" }.joined(separator: ",") }.joined(separator: "|")
    }

    public func slots(in area: Slot, gap: Double) -> [Slot] {
        func cut(_ sizes: [Double], _ length: Double) -> [(start: Double, length: Double)] {
            let unit = (length - gap * Double(sizes.count - 1)) / sizes.reduce(0, +)
            var at = 0.0
            return sizes.map { size in defer { at += size * unit + gap }; return (at, size * unit) }
        }
        return zip(stripes, cut(stripes.map(\.size), columns ? area.width : area.height)).flatMap { stripe, across in
            cut(stripe.cells, columns ? area.height : area.width).map { along in
                columns ? Slot(x: area.x + across.start, y: area.y + along.start, width: across.length, height: along.length)
                        : Slot(x: area.x + along.start, y: area.y + across.start, width: along.length, height: across.length)
            }
        }
    }

    /// The layout and order that crop the photos least: cell i takes photo `order[i]`. `keepingOrder` only chooses the layout.
    /// nil without photos, or when there are too many for any ready-made layout. `among` looks at these layouts only.
    public static func best(for photos: [Photo], in area: Slot, keepingOrder: Bool = false, among templates: [LayoutTemplate]? = nil) -> (template: LayoutTemplate, order: [Int])? {
        // The difference of two logarithms says how much of the photo is hidden. Its sum is smallest when the widest
        // photo gets the widest cell, and so on, so nothing has to be tried out.
        let shapes = photos.map { log($0.aspect) }, inOrder = Array(photos.indices)
        func byShape(_ shapes: [Double]) -> [Int] { keepingOrder ? inOrder : inOrder.sorted { (shapes[$0], $0) < (shapes[$1], $1) } }
        let sorted = byShape(shapes)
        var best: (template: LayoutTemplate, cells: [Double], places: [Int], cost: Double)?
        for template in templates ?? all(for: photos.count) {
            let slots = template.slots(in: area, gap: PageSize.gap)
            guard slots.allSatisfy({ $0.width > 0 && $0.height > 0 }) else { continue }
            let cells = slots.map { log($0.width / $0.height) }, places = byShape(cells)
            let cost = zip(sorted, places).reduce(0) { $0 + abs(shapes[$1.0] - cells[$1.1]) }
            if cost < best?.cost ?? .infinity { best = (template, cells, places, cost) }
        }
        guard let best else { return nil }
        var order = inOrder
        for (photo, place) in zip(sorted, best.places) { order[place] = photo }
        if keepingOrder { return (best.template, order) }
        // Where it costs nothing, the photos stay in their order: in cells of one shape, then among photos of one shape.
        for shape in [{ best.cells[$0] }, { shapes[order[$0]] }] as [(Int) -> Double] {
            for same in Dictionary(grouping: inOrder, by: shape).values {
                for (place, photo) in zip(same, same.map { order[$0] }.sorted()) { order[place] = photo }
            }
        }
        return (best.template, order)
    }

    public static func all(for count: Int) -> [LayoutTemplate] {
        if count < 1 { return [] }
        if count == 1 { return [LayoutTemplate(false, [(1, [1])])] }
        func even(_ n: Int) -> [Double] { Array(repeating: 1, count: n) }
        var found: [LayoutTemplate] = []
        for columns in [false, true] {
            // Even stripes, e.g. 7 photos as 3 + 4 or 2 + 2 + 3.
            for k in 1...count where count <= k * 5 && k <= 5 {
                let sizes = (0..<k).map { count / k + ($0 >= k - count % k ? 1 : 0) }
                found.append(LayoutTemplate(columns, sizes.map { (1, even($0)) }))
                if count % k != 0 { found.append(LayoutTemplate(columns, sizes.reversed().map { (1, even($0)) })) }
            }
            // One large photo with the others beside or below it.
            if (3...6).contains(count) {
                found.append(LayoutTemplate(columns, [(2, [1]), (1, even(count - 1))]))
                found.append(LayoutTemplate(columns, [(1, even(count - 1)), (2, [1])]))
            }
            // Pairs with shifted edges.
            if count % 2 == 0, count <= 8 {
                found.append(LayoutTemplate(columns, (0..<count / 2).map { (1, $0 % 2 == 0 ? [3, 2] : [2, 3]) }))
            }
        }
        var seen: Set<[Slot]> = []
        let square = Slot(x: 0, y: 0, width: 100, height: 100)
        return found.filter { seen.insert($0.slots(in: square, gap: 0).sorted { ($0.x, $0.y) < ($1.x, $1.y) }.map(\.rounded)).inserted }
    }
}

private extension Slot {
    var rounded: Slot { Slot(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded()) }
}
