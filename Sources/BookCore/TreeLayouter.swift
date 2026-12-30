import Foundation

/// Works out an automatic page: whole photos, equal gaps, the group centred and as large as it can be.
/// This is our own work, thought out from the geometry alone; nothing in it comes from another program.
///
/// The page is cut again and again, across or down, until every piece holds one photo. Photos side by side share their height and
/// photos on top of each other share their width, so the cuts alone decide every size. The search keeps the photos in their order
/// and finds, for every run of them and every shape that run can take, the cuts that make the photos largest and most alike.
/// It leaves the gaps out; the best page of every shape then gets them and is judged as it would be printed.
public struct TreeLayouter: PageLayouter {
    public init() {}

    public func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        try await slots(aspects: aspects, importance: aspects.map { _ in 1 }, width: width, height: height)
    }
    public func slots(aspects: [Double], importance: [Double], width: Double, height: Double) async throws -> [Slot] {
        if aspects.isEmpty { return [] }
        // Around 1, so that size counts as much as ever against empty paper and order; a page of favourites only is a page like any other.
        let mean = importance.reduce(0, +) / Double(importance.count), shares = importance.map { $0 / mean }
        // Thinner gaps only where so many photos share so little paper that gaps alone would fill it.
        for gap in [1, 0.5, 0.25, 0.1, 0].map({ $0 * PageSize.gap }) {
            if let slots = best(aspects, shares, width, height, gap) { return slots }
        }
        throw LayoutError(String(localized: "There is no room for the photos on this page."))
    }

    /// The first photo opens the page and may be a little larger.
    private func weight(_ photo: Int) -> Double { photo == 0 ? 1.1 : 1 }

    private func best(_ aspects: [Double], _ importance: [Double], _ width: Double, _ height: Double, _ gap: Double) -> [Slot]? {
        let alike = aspects.map { _ in 1.0 }, plain = cheapest(aspects, alike, width, height, gap)
        guard let plain, importance != alike else { return plain }
        return cheapest(aspects, importance, width, height, gap, instead: plain) ?? plain
    }

    /// The page that costs least. The look comes first: a photo that counts more gets a larger place only on a page that stays at least nine tenths as
    /// full as `plain` and, with all photos counted the same, costs at most a fifth more; otherwise it just does not get smaller.
    ///
    /// `plain` is the page where all count the same. The cost cannot see to this alone: it is one sum for the whole page, so another such photo, or less
    /// empty paper, can pay for a smaller one. Of the pages `instead` of the plain one those come first where none of these photos is the smallest, as
    /// long as it grows and not only the others shrink. nil when there is no such page. Both numbers were chosen by looking at some 50 pairs of pages.
    private func cheapest(_ aspects: [Double], _ importance: [Double], _ width: Double, _ height: Double, _ gap: Double, instead plain: [Slot]? = nil) -> [Slot]? {
        var best: (slots: [Slot], cost: Double)?, bestIsPoor = true
        let weights = importance.enumerated().map { weight($0.offset) * $0.element }, chosen = importance.indices.filter { importance[$0] > 1 }
        func isSmallest(_ one: Int, _ slots: [Slot]) -> Bool { slots.indices.allSatisfy { $0 == one || slots[$0].width * slots[$0].height > slots[one].width * slots[one].height * 1.001 } }
        let small = plain.map { slots in chosen.filter { isSmallest($0, slots) } } ?? []
        func full(_ slots: [Slot]) -> Double { slots.reduce(0) { $0 + $1.width * $1.height } }
        let alike = aspects.indices.map(weight), most = plain.map { 1.2 * cost($0, alike, paper: width * height) } ?? .infinity, least = plain.map { 0.9 * full($0) } ?? 0
        // Two neighbours may change places when the page is clearly better for it. With many photos there is choice enough without.
        for swap in 0..<(aspects.count <= 12 ? aspects.count : 1) {
            if swap > 0, aspects[swap - 1] == aspects[swap], importance[swap - 1] == importance[swap] { continue }
            var order = Array(aspects.indices)
            if swap > 0 { order.swapAt(swap - 1, swap) }
            let runs = search(order.map { (aspects[$0], weights[$0]) })
            for top in runs[0][order.count] {
                guard let placed = place(top, runs, order, width, height, gap) else { continue }
                let cost = cost(placed, weights, paper: width * height)
                guard let plain else { if cost < best?.cost ?? .infinity { best = (placed, cost) }; continue }
                if full(placed) < least || self.cost(placed, alike, paper: width * height) > most || chosen.contains(where: { placed[$0].width < plain[$0].width * (1 - 1e-9) }) { continue }
                let isPoor = chosen.contains { isSmallest($0, placed) } || small.contains { placed[$0].width < plain[$0].width * 1.01 }
                if best == nil || (isPoor ? 1 : 0, cost) < (bestIsPoor ? 1 : 0, best!.cost) { best = (placed, cost); bestIsPoor = isPoor }
            }
        }
        return best?.slots
    }

    /// A run of photos cut in one way. Without gaps its height times `aspect` is its width.
    private struct Cut {
        let aspect: Double
        /// How small and uneven the photos are: the sum of 1 / √size when the run is 1 high, or 1 wide. Lower is better.
        let ifHigh, ifWide: Double
        var isRow = false, middle = 0, first = 0, second = 0
    }

    /// `[from][to]` holds the best cuts for the photos from..<to, one for each shape.
    private func search(_ photos: [(aspect: Double, weight: Double)]) -> [[[Cut]]] {
        let n = photos.count
        // Up to 20 photos everything is tried; beyond that fewer shapes and fewer places to cut keep it quick.
        let perDoubling = n <= 20 ? 20.0 : 4, shapes = Int(perDoubling) * 8
        var runs = Array(repeating: Array(repeating: [Cut](), count: n + 1), count: n)
        for (i, photo) in photos.enumerated() {
            runs[i][i + 1] = [Cut(aspect: photo.aspect, ifHigh: photo.weight / photo.aspect.squareRoot(), ifWide: photo.weight * photo.aspect.squareRoot())]
        }
        for length in 1...n where length > 1 {
            for from in 0...(n - length) {
                let to = from + length
                var found = [(cut: Cut, cost: Double)?](repeating: nil, count: shapes)
                for middle in stride(from: from + 1, to: to, by: n <= 20 ? 1 : max(1, length / 8)) {
                    // Two groups side by side are read one after the other, which makes the eye go down and up again.
                    let detour = 1 + 0.1 * Double(min(middle - from, to - middle) - 1) / Double(n)
                    for (i, a) in runs[from][middle].enumerated() {
                        for (j, b) in runs[middle][to].enumerated() {
                            // Side by side the widths add up, on top of each other the heights do. The cost is that of a run of size 1.
                            for isRow in [true, false] {
                                let aspect = isRow ? a.aspect + b.aspect : 1 / (1 / a.aspect + 1 / b.aspect), root = aspect.squareRoot()
                                let cost = isRow ? root * (a.ifHigh + b.ifHigh) * detour : (a.ifWide + b.ifWide) / root
                                let shape = min(max(Int((log2(aspect) + 4) * perDoubling), 0), shapes - 1)
                                if let old = found[shape], old.cost <= cost { continue }
                                found[shape] = (Cut(aspect: aspect, ifHigh: cost / root, ifWide: cost * root, isRow: isRow, middle: middle, first: i, second: j), cost)
                            }
                        }
                    }
                }
                runs[from][to] = found.compactMap { $0?.cut }
            }
        }
        return runs
    }

    /// The photos as large as the paper allows, now with gaps; nil when the gaps leave too little of one.
    private func place(_ top: Cut, _ runs: [[[Cut]]], _ order: [Int], _ width: Double, _ height: Double, _ gap: Double) -> [Slot]? {
        // With gaps a run's width is `slope` times its height plus `extra`.
        func line(_ cut: Cut, _ from: Int, _ to: Int) -> (slope: Double, extra: Double) {
            if to - from == 1 { return (cut.aspect, 0) }
            let a = line(runs[from][cut.middle][cut.first], from, cut.middle), b = line(runs[cut.middle][to][cut.second], cut.middle, to)
            if cut.isRow { return (a.slope + b.slope, a.extra + b.extra + gap) }
            let slope = 1 / (1 / a.slope + 1 / b.slope)
            return (slope, slope * (a.extra / a.slope + b.extra / b.slope - gap))
        }
        var slots = Array(repeating: Slot.none, count: order.count)
        func put(_ cut: Cut, _ from: Int, _ to: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
            if to - from == 1 { slots[order[from]] = Slot(x: x, y: y, width: w, height: h); return }
            let a = runs[from][cut.middle][cut.first], b = runs[cut.middle][to][cut.second], first = line(a, from, cut.middle)
            if cut.isRow {
                let left = first.slope * h + first.extra
                put(a, from, cut.middle, x, y, left, h)
                put(b, cut.middle, to, x + left + gap, y, w - left - gap, h)
            } else {
                let upper = (w - first.extra) / first.slope
                put(a, from, cut.middle, x, y, w, upper)
                put(b, cut.middle, to, x, y + upper + gap, w, h - upper - gap)
            }
        }
        let all = line(top, 0, order.count), h = min(height, (width - all.extra) / all.slope), w = all.slope * h + all.extra
        put(top, 0, order.count, (width - w) / 2, (height - h) / 2, w, h)
        return slots.allSatisfy { min($0.width, $0.height) > gap / 2 && min($0.width, $0.height) > 0 } ? slots : nil
    }

    /// What is wrong with a page. The weights were chosen by looking at some 500 pages made from real photo shapes.
    private func cost(_ slots: [Slot], _ weights: [Double], paper: Double) -> Double {
        let n = Double(slots.count), sizes = slots.map { $0.width * $0.height }
        let small = sizes.enumerated().reduce(0) { $0 + weights[$1.offset] * (paper / n / $1.element).squareRoot() } / n
        let empty = 1 - sizes.reduce(0, +) / paper
        // Up to two and a half times as large looks lively, much more looks wrong.
        let uneven = pow(max(0, log2(sizes.max()! / sizes.min()! / 2.5)), 2)
        var disorder = 0.0
        for (i, a) in slots.enumerated() {
            // Reading goes right and down. Up again on the right is a new column; up or back to the left is out of order.
            for b in slots[(i + 1)...] where b.y < a.y + 0.001 {
                if b.x < a.x + 0.001 { return .infinity }
                if b.y < a.y - 0.001 { disorder += 0.06 / n }
            }
        }
        return small + 0.8 * empty + 0.15 * uneven + disorder
    }
}
