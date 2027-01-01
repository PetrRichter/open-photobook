import Foundation

// How the leaves of a book move, without any drawing. The places of a book: 0 is closed with the front up, 1 to `last` are its
// double pages, and `last` + 1 is closed with the back up.

/// A leaf on its way from one side to the other: a sheet of paper, or a board of the cover. Its own space counts in page widths
/// from the middle of the spine, y pointing down, and is mirrored for a leaf that goes back: every leaf starts at x = 1 and ends at -1.
struct Leaf {
    /// The places it lies between.
    let low, high: Int
    let isForward, isBoard: Bool
    /// Half its height.
    let half: Double
    /// The point of the flat leaf that is held, always on its outer edge, and where that point is now.
    let corner: CGPoint
    private(set) var at: CGPoint
    private(set) var speed = CGVector.zero

    /// Lifted by a finger, or only by the pointer that comes near.
    enum Hand { case holding, peeking }
    fileprivate(set) var hand: Hand?
    fileprivate var goal: CGPoint
    /// It falls onto the other side, not back.
    fileprivate(set) var turns = false
    /// Inside a quick fan, where a small picture is enough. Settled as it is laid, so that no page changes its sharpness in sight.
    fileprivate(set) var isSmall = false
    fileprivate var from = CGPoint.zero, time = 0.0, duration = 1.0, wait = 0.0, isArc = false, lift = 0.2, push = 0.0

    /// 0 lies where it was, 1 is turned.
    var progress: Double { clamp((1 - at.x) / 2, 0, 1) }
    /// Of a board, 0 to pi.
    var angle: Double { acos(clamp(at.x, -1, 1)) }
    var hasLanded: Bool { hand == nil && time >= duration }
    fileprivate var end: CGPoint { CGPoint(x: turns ? -1 : corner.x, y: corner.y) }

    fileprivate init(low: Int, high: Int, isForward: Bool, isBoard: Bool, half: Double, corner y: Double) {
        self.low = low; self.high = high; self.isForward = isForward; self.isBoard = isBoard; self.half = half
        corner = CGPoint(x: 1, y: y); at = corner; goal = corner
    }

    /// Paper does not stretch: the held point stays within reach of both ends of the spine.
    func reach(_ p: CGPoint) -> CGPoint {
        var p = p
        for _ in 0..<4 {
            for end in [-half, half] {
                let most = hypot(corner.x, corner.y - end), now = hypot(p.x, p.y - end)
                if now > most { p = CGPoint(x: p.x * most / now, y: end + (p.y - end) * most / now) }
            }
        }
        return p
    }
    /// On the way a leaf takes by itself.
    func onTheWay(_ part: Double, lift: Double) -> CGPoint { CGPoint(x: cos(.pi * part), y: corner.y - (corner.y < 0 ? -1 : 1) * lift * sin(.pi * part)) }

    fileprivate mutating func fall(turned: Bool) {
        isArc = turned && hypot(at.x - corner.x, at.y - corner.y) < 0.02
        hand = nil; turns = turned; from = at; time = 0; wait = 0
        let way = abs(end.x - from.x), fast = max(-speed.dx * (turned ? 1 : -1), 0)
        duration = isArc ? 0.95 : clamp(0.28 + 0.34 * way - 0.05 * fast, 0.24, 0.8)
        push = way > 0.01 ? clamp((turned ? -speed.dx : speed.dx) * duration / way, -1.2, 2.9) : 0
    }

    fileprivate mutating func step(_ dt: Double) -> Bool {
        if let hand {
            let s = SpringStep(stiffness: hand == .holding ? 26 : 13, damping: hand == .holding ? 0.92 : 0.85, dt: dt)
            let x = at.x - goal.x, y = at.y - goal.y, old = speed
            at = CGPoint(x: goal.x + s.xx * x + s.xv * old.dx, y: goal.y + s.xx * y + s.xv * old.dy)
            speed = CGVector(dx: s.vx * x + s.vv * old.dx, dy: s.vx * y + s.vv * old.dy)
            if hypot(at.x - goal.x, at.y - goal.y) < 0.0004, hypot(speed.dx, speed.dy) < 0.004 { at = goal; speed = .zero; return false }
            return true
        }
        var dt = dt
        if wait > 0 { wait -= dt; if wait > 0 { return true }; dt = -wait; wait = 0 }
        time = min(time + dt, duration)
        let t = time / duration
        if t >= 1 { at = end }
        else if isArc { at = onTheWay(0.45 * smooth(t) + 0.55 * (t < 0.5 ? 4 * t * t * t : 1 - pow(2 - 2 * t, 3) / 2), lift: lift) }
        else {  // leaves with the speed of the hand and comes to rest
            let e = push * t * (1 - t) * (1 - t) + t * t * (3 - 2 * t), rest = abs(end.x - from.x) / 2
            at = CGPoint(x: mix(from.x, end.x, e), y: mix(from.y, end.y, e) - (corner.y < 0 ? -1 : 1) * 0.1 * sin(.pi * clamp(e, 0, 1)) * rest)
        }
        return true
    }

    /// The paper bends around a cylinder that touches the page along a line. `line` is the line's direction across (x, y) and its distance
    /// from the middle of the spine; what lies beyond it goes up around the radius and on, upside down, above the page.
    struct Bend: Equatable { var x = 1.0, y = 0.0, line = 0.0, radius = 0.0 }
    var bend: Bend? {
        let dx = corner.x - at.x, dy = corner.y - at.y, way = hypot(dx, dy)
        guard way > 0.0008, !isBoard else { return nil }
        let nx = dx / way, ny = dy / way, p = progress
        // The spine holds the leaf, so the line never crosses it; close to that limit the bend gets tighter, but never a crease.
        let most = max(0, nx + corner.y * ny - abs(ny) * half), easy = max(0.0006, 0.175 * pow(sin(.pi * p), 0.85) + 0.045 * (1 - p) * (1 - p))
        let r = clamp((2 * most - way) / .pi, easy * 0.45, easy)
        // The length of paper beyond the line, so that the held point ends up exactly where it is held.
        var beyond: Double
        if way >= .pi * r { beyond = (way + .pi * r) / 2 } else {
            var a = 0.0, b = Double.pi
            for _ in 0..<30 { let m = (a + b) / 2; if m - sin(m) < way / r { a = m } else { b = m } }
            beyond = a * r
        }
        beyond = min(beyond, most)
        return Bend(x: nx, y: ny, line: nx + corner.y * ny - beyond, radius: r)
    }
}

/// Where a hand has held a leaf across its own space (1 to -1), and when. The leaf follows on a spring, one frame after the other; when a frame comes late
/// it has hardly left yet as the hand lets go, and a quick flick would fall back. The hand itself tells what was meant.
struct HandWay {
    private var seen: [(x: Double, time: Double)] = []
    /// The last tenth of a second counts, from where the hand was as it began.
    mutating func add(_ x: Double, at time: Double) {
        seen.append((x, time))
        while seen.count > 2, seen[1].time <= time - 0.1 { seen.removeFirst() }
    }
    /// How far it is and how fast decide whether the leaf falls onto the other side.
    var turns: Bool {
        guard let a = seen.first, let b = seen.last else { return false }
        return (1 - b.x) / 2 - (b.x - a.x) / max(b.time - a.time, 0.02) * 0.2 > 0.5
    }
}

struct Leaves {
    /// How many double pages there are.
    private(set) var last: Int
    /// Where the book lies open; leaves that are still on their way do not count.
    private(set) var place: Int
    /// All of them go the same way, the first one lands first.
    private(set) var leaves: [Leaf] = []
    /// How high a page is that is 1 wide; leaves on their way keep theirs.
    var tall: Double
    /// Asked for while leaves were going the other way.
    private var next: Int?

    init(place: Int, last: Int, tall: Double = 1) { self.tall = tall; self.last = last; self.place = last == 0 ? 0 : clamp(place, 0...last + 1) }

    /// Where the book will lie once everything has landed.
    var goal: Int { next ?? landing }
    private var landing: Int { leaves.last { $0.turns }.map { $0.isForward ? $0.high : $0.low } ?? place }
    var isResting: Bool { leaves.isEmpty }
    var isHeld: Bool { leaves.last?.hand == .holding }
    var isPeeking: Bool { leaves.last?.hand == .peeking }
    /// Between two places while leaves are on their way.
    var position: Double { leaves.reduce(Double(place)) { $0 + ($1.isForward ? 1 : -1) * $1.progress * Double($1.high - $1.low) } }
    /// How far the front and the back of the cover are open, 0 to pi.
    var front: Double { angle(0) }
    var back: Double { angle(last) }
    private func angle(_ low: Int) -> Double {
        if let board = leaves.first(where: { $0.isBoard && $0.low == low }) {
            return low == 0 && last > 0 ? (board.isForward ? board.angle : .pi - board.angle) : (board.isForward ? .pi - board.angle : board.angle)
        }
        return low == 0 ? (place == 0 ? 0 : .pi) : (place == last + 1 ? 0 : .pi)
    }

    /// Without moving.
    mutating func jump(to place: Int, last: Int? = nil) { self = Leaves(place: place, last: last ?? self.last, tall: tall) }

    /// Turns to a place: one leaf for the next one, a quick fan of leaves for one further away.
    mutating func go(to wanted: Int) {
        let wanted = last == 0 ? 0 : clamp(wanted, 0...last + 1)
        if isPeeking {  // the leaf the pointer has lifted goes on from there, or falls back
            let leaf = leaves[leaves.count - 1], isOnTheWay = leaf.isForward ? wanted >= leaf.high : wanted <= leaf.low
            leaves[leaves.count - 1].fall(turned: isOnTheWay)
            if !isOnTheWay { next = wanted == place ? nil : wanted; return hurry() }
        }
        var from = landing
        if wanted == from { next = nil; return }
        let isForward = wanted > from
        if let leaf = leaves.last, leaf.hand != nil || !leaf.turns || leaf.isForward != isForward { next = wanted; return hurry() }
        next = nil
        // A key that is held asks faster than pages turn. Leaves that have not started make way for one fan that goes all the way, so the book keeps up with the hand.
        let isHurried = leaves.count(where: { $0.wait > 0 }) > 3
        if isHurried { leaves.removeAll { $0.wait > 0 }; from = landing }
        var spans: [(low: Int, high: Int, isBoard: Bool)] = []
        let low = min(from, wanted), high = max(from, wanted), a = max(low, 1), b = min(high, last)
        if low == 0 { spans.append((0, 1, true)) }
        let sheets = min(b - a, 7)
        if sheets > 0 { for i in 0..<sheets { spans.append((a + (b - a) * i / sheets, a + (b - a) * (i + 1) / sheets, false)) } }
        if high == last + 1 { spans.append((last, last + 1, true)) }
        for (i, span) in (isForward ? spans : spans.reversed()).enumerated() {
            var leaf = Leaf(low: span.low, high: span.high, isForward: isForward, isBoard: span.isBoard, half: tall / 2, corner: tall / 2)
            leaf.fall(turned: true)
            let isFirst = isForward ? span.low == a : span.high == b, isLast = isForward ? span.high == b : span.low == a
            leaf.isSmall = sheets > 2 && !span.isBoard && !isLast && (isHurried || !isFirst)
            if sheets > 1, !span.isBoard { leaf.lift = 0.08 + 0.05 * Double(i % 3) } else if span.isBoard { leaf.duration = 1.1 }
            if let before = leaves.last {
                let gap = before.isBoard && leaf.isBoard ? 1.1 : before.isBoard || leaf.isBoard ? 0.5 : sheets > 1 ? 0.09 : 0.16
                leaf.wait = max(before.wait + gap - before.time, 0)
            }
            leaves.append(leaf)
        }
    }
    private mutating func hurry() { for i in leaves.indices where leaves[i].hand == nil { leaves[i].duration *= 0.6; leaves[i].time *= 0.6; leaves[i].wait *= 0.3 } }

    /// Lifts the next leaf at a height of its outer edge, at a corner when that is near; false when there is none, or others are still moving.
    mutating func lift(forward: Bool, at y: Double, hand: Leaf.Hand) -> Bool {
        if isPeeking, hand == .holding, leaves[leaves.count - 1].isForward == forward { leaves[leaves.count - 1].hand = .holding; return true }
        let low = forward ? place : place - 1
        guard leaves.isEmpty, last > 0, low >= 0, low <= last else { return false }
        var leaf = Leaf(low: low, high: low + 1, isForward: forward, isBoard: low == 0 || low == last, half: tall / 2, corner: abs(y) > 0.3 * tall ? (y < 0 ? -tall : tall) / 2 : y)
        leaf.hand = hand
        leaves = [leaf]
        return true
    }
    /// The held point goes here, in the leaf's own space.
    mutating func move(to p: CGPoint) { if let leaf = leaves.last, leaf.hand != nil { leaves[leaves.count - 1].goal = leaf.reach(p) } }
    mutating func move(to progress: Double) { if let leaf = leaves.last { move(to: leaf.onTheWay(progress, lift: 0.16)) } }
    /// Lets go. How far it is and how fast decide where it falls, unless that is known.
    mutating func letGo(turned: Bool? = nil) {
        guard let leaf = leaves.last, leaf.hand != nil else { return }
        leaves[leaves.count - 1].fall(turned: turned ?? (leaf.progress - leaf.speed.dx * 0.2 > 0.5))
    }

    /// False when all is still.
    mutating func step(_ dt: Double) -> Bool {
        var moves = false
        for i in leaves.indices { if leaves[i].step(dt) { moves = true } }
        while let first = leaves.first, first.hasLanded {
            if first.turns { place = first.isForward ? first.high : first.low }
            leaves.removeFirst()
            moves = true
        }
        if leaves.isEmpty, let next { go(to: next); moves = true }
        return moves
    }
}

func clamp(_ x: Int, _ range: ClosedRange<Int>) -> Int { min(max(x, range.lowerBound), range.upperBound) }
