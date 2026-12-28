import Foundation

/// A ready-made arrangement to choose for a page. Photos are cropped to its cells.
public struct LayoutTemplate: Identifiable, Hashable, Sendable {
    public let id: String
    private let plan: Plan
    /// Goes to the edges of the paper, whatever border the page has.
    let isFull: Bool

    /// A cut goes through the whole piece; its parts have relative sizes and can be cut again. A pile lies over each other, in fractions of the area.
    private indirect enum Plan: Sendable {
        case cell, cut(columns: Bool, [(size: Double, Plan)]), pile([Slot])

        var name: String {
            switch self {
            case .cell: "x"
            case .cut(let columns, let parts): (columns ? "c(" : "r(") + parts.map { "\($0.size):" + $0.1.name }.joined(separator: ",") + ")"
            case .pile(let slots): "p(" + slots.map { "\($0.x),\($0.y),\($0.width),\($0.height)" }.joined(separator: "|") + ")"
            }
        }
        func slots(in area: Slot, gap: Double) -> [Slot] {
            switch self {
            case .cell: return [area]
            case .pile(let slots): return slots.map { Slot(x: area.x + $0.x * area.width, y: area.y + $0.y * area.height, width: $0.width * area.width, height: $0.height * area.height) }
            case .cut(let columns, let parts):
                let unit = ((columns ? area.width : area.height) - gap * Double(parts.count - 1)) / parts.map(\.size).reduce(0, +)
                var at = columns ? area.x : area.y
                return parts.flatMap { size, plan in
                    defer { at += size * unit + gap }
                    return plan.slots(in: columns ? Slot(x: at, y: area.y, width: size * unit, height: area.height) : Slot(x: area.x, y: at, width: area.width, height: size * unit), gap: gap)
                }
            }
        }
    }

    public static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    public func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private init(_ columns: Bool, _ stripes: [(size: Double, cells: [Double])]) {
        plan = .cut(columns: columns, stripes.map { ($0.size, .cut(columns: !columns, $0.cells.map { ($0, .cell) })) })
        isFull = false
        // As it has always been: books keep these names.
        id = (columns ? "c" : "r") + stripes.map { s in "\(s.size):" + s.cells.map { "\($0)" }.joined(separator: ",") }.joined(separator: "|")
    }

    private init(_ plan: Plan, isFull: Bool = false) { self.plan = plan; self.isFull = isFull; id = (isFull ? "full " : "") + plan.name }

    public func slots(in area: Slot, gap: Double) -> [Slot] { plan.slots(in: area, gap: gap) }

    /// The layout and order that crop the photos least: cell i takes photo `order[i]`. `keepingOrder` only chooses the layout.
    /// nil without photos, or when there are too many for any ready-made layout. `among` looks at these layouts only.
    public static func best(for photos: [Photo], in area: Slot, keepingOrder: Bool = false, among templates: [LayoutTemplate]? = nil) -> (template: LayoutTemplate, order: [Int])? {
        // The difference of two logarithms says how much of the photo is hidden. Its sum is smallest when the widest
        // photo gets the widest cell, and so on, so nothing has to be tried out.
        let shapes = photos.map { log($0.aspect) }, inOrder = Array(photos.indices)
        func byShape(_ shapes: [Double]) -> [Int] { keepingOrder ? inOrder : inOrder.sorted { (shapes[$0], $0) < (shapes[$1], $1) } }
        let sorted = byShape(shapes)
        var best: (template: LayoutTemplate, cells: [Double], places: [Int], cost: Double)?
        for template in templates ?? plain(for: photos.count) {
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

    /// Everything there is to choose from for so many photos: two plain ones, the most striking ones, then all the others.
    public static func all(for count: Int) -> [LayoutTemplate] { made.indices.contains(count) ? made[count] : plain(for: count) }
    private static let made = (0...12).map { count in let plain = plain(for: count), rich = rich(count); return unlike(plain.prefix(2) + rich.striking + plain.dropFirst(2) + rich.others) }

    /// Larger and smaller stripes, a large photo with others around its corner, full pages, and photos lying over each other.
    private static func rich(_ count: Int) -> (striking: [LayoutTemplate], others: [LayoutTemplate]) {
        func even(_ n: Int, _ columns: Bool) -> Plan { n == 1 ? .cell : .cut(columns: columns, Array(repeating: (1, .cell), count: n)) }
        func pile(_ slots: [(Double, Double, Double, Double)]) -> Plan { .pile(slots.map { Slot(x: $0.0, y: $0.1, width: $0.2, height: $0.3) }) }
        if count < 1 { return ([], []) }
        if count == 1 {
            return ([LayoutTemplate(.cell, isFull: true)] + [(0.15, 0.15, 0.7, 0.7), (0.27, 0.27, 0.46, 0.46), (0, 0.24, 1, 0.52), (0.24, 0, 0.52, 1), (0, 0, 1, 0.64), (0, 0.36, 1, 0.64), (0, 0, 0.5, 1), (0.5, 0, 0.5, 1), (0, 0.52, 0.48, 0.48), (0.52, 0, 0.48, 0.48)]
                .map { LayoutTemplate(pile([$0])) }, [])
        }
        var full: [LayoutTemplate] = [], found: [LayoutTemplate] = []
        // One photo to the edges of the paper with the others in a row on it.
        if count <= 5 {
            let small = Double(count - 1), side = min(0.36, (0.9 - 0.04 * (small - 1)) / small)
            func row(_ i: Int) -> Double { 0.95 - Double(count - 1 - i) * side - Double(count - 2 - i) * 0.04 }
            full.append(LayoutTemplate(pile([(0, 0, 1, 1)] + (0..<count - 1).map { (row($0), 0.95 - side, side, side) }), isFull: true))
            full.append(LayoutTemplate(pile([(0, 0, 1, 1)] + (0..<count - 1).map { (0.95 - side, row($0), side, side) }), isFull: true))
        }
        if count <= 4 { full.append(LayoutTemplate(.cut(columns: true, Array(repeating: (1, .cell), count: count)), isFull: true)); full.append(LayoutTemplate(.cut(columns: false, Array(repeating: (1, .cell), count: count)), isFull: true)) }
        let piles: [Int: [[(Double, Double, Double, Double)]]] = [
            2: [[(0, 0, 0.66, 0.66), (0.4, 0.4, 0.6, 0.6)], [(0.34, 0, 0.66, 0.66), (0, 0.4, 0.6, 0.6)], [(0, 0.05, 0.72, 0.9), (0.55, 0.28, 0.45, 0.44)], [(0.1, 0, 0.8, 0.7), (0.28, 0.56, 0.44, 0.44)]],
            3: [[(0, 0, 0.56, 0.46), (0.24, 0.28, 0.54, 0.44), (0.46, 0.56, 0.54, 0.44)], [(0.44, 0, 0.56, 0.46), (0.22, 0.28, 0.54, 0.44), (0, 0.56, 0.54, 0.44)], [(0.12, 0.08, 0.76, 0.76), (0, 0.62, 0.38, 0.38), (0.62, 0.62, 0.38, 0.38)]],
            4: [[(0, 0, 0.56, 0.56), (0.5, 0.06, 0.5, 0.44), (0.05, 0.5, 0.45, 0.5), (0.44, 0.44, 0.56, 0.56)], [(0.14, 0.14, 0.72, 0.72), (0, 0, 0.36, 0.36), (0.64, 0.3, 0.36, 0.36), (0.1, 0.64, 0.36, 0.36)]],
            5: [[(0.2, 0.2, 0.6, 0.6), (0, 0, 0.38, 0.38), (0.62, 0, 0.38, 0.38), (0, 0.62, 0.38, 0.38), (0.62, 0.62, 0.38, 0.38)]],
            6: [[(0, 0, 0.42, 0.52), (0.58, 0, 0.42, 0.52), (0, 0.48, 0.42, 0.52), (0.58, 0.48, 0.42, 0.52), (0.3, 0.06, 0.4, 0.4), (0.3, 0.54, 0.4, 0.4)]],
        ]
        for columns in [false, true] {
            // Two stripes of different sizes, the fewer photos in the larger one.
            for first in 1..<count where first <= 5 && count - first <= 5 && (first != count - first || count == 2) {
                let sizes = first <= count - first ? (2.0, 1.0) : (1.0, 2.0)
                found.append(LayoutTemplate(.cut(columns: columns, [(sizes.0, even(first, !columns)), (sizes.1, even(count - first, !columns))])))
                if count == 2 { found.append(LayoutTemplate(.cut(columns: columns, [(1, .cell), (2, .cell)]))) }
            }
            // Three, one of them larger and with fewer photos.
            for large in 1...3 {
                let rest = count - large, small = rest / 2
                guard small >= large, rest - small <= 5 else { continue }
                for at in [1, 0, 2] {
                    var stripes: [(size: Double, Plan)] = [(1, even(small, !columns)), (1, even(rest - small, !columns))]
                    stripes.insert((2, even(large, !columns)), at: at)
                    found.append(LayoutTemplate(.cut(columns: columns, stripes)))
                }
            }
            // A large one in a corner with the others around it.
            for beside in 1...4 where (1...5).contains(count - 1 - beside) && count - 1 - beside >= beside {
                let small = even(beside, columns), below = even(count - 1 - beside, !columns)
                for isFirst in [true, false] {
                    let large: Plan = .cut(columns: !columns, isFirst ? [(2, .cell), (1, small)] : [(1, small), (2, .cell)])
                    found.append(LayoutTemplate(.cut(columns: columns, isFirst ? [(2, large), (1, below)] : [(1, below), (2, large)])))
                }
            }
            // Two halves, each with a large one, turned towards each other.
            if (6...10).contains(count) {
                let a = (count - 2) / 2, b = count - 2 - a
                found.append(LayoutTemplate(.cut(columns: columns, [(1, .cut(columns: !columns, [(2, .cell), (1, even(a, columns))])), (1, .cut(columns: !columns, [(1, even(b, columns)), (2, .cell)]))])))
            }
        }
        return (full + (piles[count] ?? []).map { LayoutTemplate(pile($0)) }, found)
    }
    /// Without those that look the same.
    private static func unlike(_ templates: [LayoutTemplate]) -> [LayoutTemplate] {
        var seen: Set<[Slot]> = [], names: Set<String> = []
        let square = Slot(x: 0, y: 0, width: 100, height: 100)
        return templates.filter { template in template.isFull ? names.insert(template.id).inserted : seen.insert(template.slots(in: square, gap: 0).sorted { ($0.x, $0.y) < ($1.x, $1.y) }.map(\.rounded)).inserted }
    }

    /// The ones automatic work chooses from: without borders of their own, and nothing lies over anything.
    static func plain(for count: Int) -> [LayoutTemplate] {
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
        return unlike(found)
    }
}

private extension Slot {
    var rounded: Slot { Slot(x: x.rounded(), y: y.rounded(), width: width.rounded(), height: height.rounded()) }
}
