import BookCore
import Foundation
import Testing
@testable import PhotoBook

private extension Leaves {
    /// Runs until nothing moves, and tells how long that took.
    @discardableResult mutating func run(_ dt: Double = 1 / 120) -> Double {
        var time = 0.0
        while step(dt), time < 20 { time += dt }
        return time
    }
}

struct LeavesTests {
    @Test func oneLeafTurnsOneSpread() {
        var book = Leaves(place: 5, last: 20)
        book.go(to: 6)
        #expect(book.leaves.count == 1 && book.goal == 6 && book.place == 5)
        let time = book.run()
        #expect(book.place == 6 && book.isResting && time > 0.6 && time < 1.3)
        book.go(to: 5); #expect(book.leaves[0].isForward == false && book.leaves[0].low == 5); book.run()
        #expect(book.place == 5)
    }

    @Test func aLongJumpIsAShortFanThatMissesNoSpread() {
        var book = Leaves(place: 3, last: 80)
        book.go(to: 70)
        #expect(book.leaves.count == 7 && book.leaves[0].low == 3 && book.leaves[6].high == 70)
        #expect(zip(book.leaves, book.leaves.dropFirst()).allSatisfy { $0.high == $1.low })
        var before = book.position, isSteady = true
        while book.step(1 / 60) { isSteady = isSteady && book.position >= before - 1e-9; before = book.position }
        #expect(isSteady && book.place == 70)
        book.go(to: 0)
        let time = book.run()
        #expect(time < 3)
        #expect(book.place == 0 && book.front == 0)
    }

    @Test func theCoverOpensAndClosesAtBothEnds() {
        var book = Leaves(place: 0, last: 4)
        #expect(book.front == 0 && book.back == .pi)
        book.go(to: 1)
        #expect(book.leaves.count == 1 && book.leaves[0].isBoard)
        _ = book.step(0.4)
        #expect(book.front > 0 && book.front < .pi && book.back == .pi)
        book.run(); #expect(book.front == .pi && book.place == 1)
        book.go(to: 99); #expect(book.goal == 5 && book.leaves.last!.isBoard)
        book.run(); #expect(book.place == 5 && book.back == 0 && book.front == .pi)
        book.go(to: 4); _ = book.step(0.4); #expect(book.back > 0 && book.back < .pi)
        book.run(); #expect(book.place == 4 && book.back == .pi)
    }

    @Test func anEmptyBookStaysShut() {
        var book = Leaves(place: 0, last: 0)
        book.go(to: 1)
        let isLifted = book.lift(forward: true, at: 0, hand: .holding)
        #expect(book.isResting && !isLifted)
    }

    @Test func quickKeysAddLeavesAndTheOtherWayWaits() {
        var book = Leaves(place: 5, last: 20)
        book.go(to: 6); _ = book.step(0.05); book.go(to: 7); _ = book.step(0.05); book.go(to: 8)
        #expect(book.leaves.count == 3 && book.goal == 8)
        book.go(to: 6)
        #expect(book.goal == 6 && book.leaves.allSatisfy { $0.isForward })
        book.run(); #expect(book.place == 6 && book.isResting)
    }

    /// As when an arrow key is held: far more pages than can turn one by one.
    @Test(arguments: [11.0, 30]) func aHeldKeyDoesNotRunOnAfterwards(rate: Double) {
        for isForward in [true, false] {
            let start = isForward ? 1 : 220
            var book = Leaves(place: start, last: 225), before = book.position, isSteady = true, most = 0, sharp: [Int: Bool] = [:], isSettled = true
            func look() {
                isSteady = isSteady && (isForward ? book.position >= before - 1e-9 : book.position <= before + 1e-9)
                before = book.position; most = max(most, book.leaves.count)
                for leaf in book.leaves where leaf.progress > 0 {
                    if let known = sharp[leaf.low], known != leaf.isSmall { isSettled = false }
                    sharp[leaf.low] = leaf.isSmall
                }
            }
            let steps = Int((120 / rate).rounded())
            for i in 1...100 {
                book.go(to: start + (isForward ? i : -i))
                #expect(zip(book.leaves, book.leaves.dropFirst()).allSatisfy { isForward ? $0.high == $1.low : $0.low == $1.high }, "no page is left out")
                for _ in 0..<steps { _ = book.step(1 / 120); look() }
            }
            var time = 0.0
            while book.step(1 / 120), time < 20 { time += 1 / 120; look() }
            #expect(book.place == start + (isForward ? 100 : -100) && book.isResting && time < 2, "\(time) s")
            #expect(isSteady && isSettled && most < 20, "\(most) leaves at once")
        }
    }

    @Test func aHeldKeyReachesTheBackAndStopsThere() {
        var book = Leaves(place: 0, last: 30)
        for i in 1...60 { book.go(to: min(i, 31)); for _ in 0..<4 { _ = book.step(1 / 120) } }
        let time = book.run()
        #expect(book.place == 31 && book.back == 0 && time < 3)
    }

    @Test func onlyTheInsideOfAFanIsDrawnSmall() {
        var book = Leaves(place: 3, last: 80)
        book.go(to: 60)
        #expect(book.leaves.map(\.isSmall) == [false, true, true, true, true, true, false])
        book = Leaves(place: 5, last: 20)
        for i in 6...8 { book.go(to: i); _ = book.step(0.15); #expect(!book.leaves.contains { $0.isSmall }) }
    }

    @Test func aFlickCountsAsTheHandMadeItHoweverFewFramesThereWere() {
        /// From the edge to `end` within `seconds`, seen so many times, then held still.
        func turns(to end: Double, seconds: Double, seen: Int, still: Double = 0) -> Bool {
            var way = HandWay()
            for i in 0...seen { let t = Double(i) / Double(seen); way.add(1 + (end - 1) * t, at: 5 + seconds * t) }
            way.add(end, at: 5 + seconds + still)
            return way.turns
        }
        for seen in [1, 2, 5, 40] {
            #expect(turns(to: 0.55, seconds: 0.14, seen: seen), "a flick, seen \(seen) times")
            #expect(!turns(to: 0.45, seconds: 0.5, seen: seen, still: 0.3), "not far enough, and held still")
            #expect(turns(to: -0.25, seconds: 0.6, seen: seen, still: 0.3), "past the middle")
        }
        var back = HandWay()
        for i in 0...10 { back.add(1 - 0.12 * Double(i), at: Double(i) * 0.02) }
        for i in 1...6 { back.add(-0.2 + 0.1 * Double(i), at: 0.2 + Double(i) * 0.02) }
        #expect(!back.turns, "taken back again")
    }

    @Test func aPageLetGoFallsWhereItIsNearerOrWhereItIsThrown() {
        func turned(_ way: Double, seconds: Double, thenStill: Bool) -> Bool {
            var book = Leaves(place: 5, last: 20)
            let isLifted = book.lift(forward: true, at: 0.45, hand: .holding); #expect(isLifted)
            let steps = Int(seconds * 120)
            for i in 1...steps { book.move(to: CGPoint(x: 1 - way * Double(i) / Double(steps), y: 0.4)); _ = book.step(1 / 120) }
            if thenStill { for _ in 0..<60 { _ = book.step(1 / 120) } }
            book.letGo(); book.run()
            #expect(book.isResting)
            return book.place == 6
        }
        #expect(!turned(0.6, seconds: 0.5, thenStill: true))
        #expect(turned(1.3, seconds: 0.5, thenStill: true))
        #expect(turned(0.5, seconds: 0.12, thenStill: false))
        #expect(!turned(0.1, seconds: 0.3, thenStill: false))
    }

    @Test func thePaperReachesTheFingerAndNeverStretches() {
        var book = Leaves(place: 5, last: 20)
        _ = book.lift(forward: true, at: 0.5, hand: .holding)
        for goal in [CGPoint(x: 0.6, y: 0.3), CGPoint(x: -0.2, y: 0.1), CGPoint(x: -3, y: 0.5), CGPoint(x: 0.9, y: -2)] {
            book.move(to: goal); for _ in 0..<240 { _ = book.step(1 / 120) }
            let leaf = book.leaves[0], at = leaf.at
            #expect(hypot(at.x, at.y + 0.5) <= hypot(1, 1) + 0.01 && hypot(at.x, at.y - 0.5) <= 1.01, "\(goal) \(at)")
            // Where the bend puts the held corner.
            let bend = leaf.bend!, beyond = bend.x + 0.5 * bend.y - bend.line
            let along = beyond < .pi * bend.radius ? bend.line + bend.radius * sin(beyond / bend.radius) : bend.line - (beyond - .pi * bend.radius)
            let x = 1 + bend.x * (along - bend.x - 0.5 * bend.y), y = 0.5 + bend.y * (along - bend.x - 0.5 * bend.y)
            if goal.x > -1, goal.y > -1 { #expect(hypot(x - at.x, y - at.y) < 0.001, "\(goal): \(x), \(y) instead of \(at)") }
            // The spine keeps the leaf.
            #expect([-0.5, 0.5].allSatisfy { bend.y * $0 <= bend.line + 1e-6 })
        }
        #expect(abs(book.leaves[0].reach(CGPoint(x: 0.6, y: 0.3)).x - 0.6) < 1e-9)
    }

    /// Held at any place, paper of any shape neither stretches nor tears off at the spine.
    @Test(arguments: [0.67, 1, 1.34]) func leavesBendInTheirOwnShape(tall: Double) {
        for y in [-0.5, 0.1, 0.5] {
            var book = Leaves(place: 5, last: 20, tall: tall)
            let isLifted = book.lift(forward: true, at: y, hand: .holding)
            #expect(isLifted && abs(book.leaves[0].corner.y) <= tall / 2 && (abs(y) < 0.2 || abs(book.leaves[0].corner.y) == tall / 2), "the hand has the corner")
            for part in stride(from: 0.02, through: 0.98, by: 0.04) {
                book.move(to: part); for _ in 0..<200 { _ = book.step(1 / 60) }
                guard let bend = book.leaves[0].bend else { continue }
                #expect([-tall / 2, tall / 2].allSatisfy { bend.y * $0 <= bend.line + 1e-6 }, "\(y) \(part)")
            }
            book.letGo(turned: true); for _ in 0..<200 { _ = book.step(1 / 60) }
            #expect(book.place == 6 && book.leaves.isEmpty)
            book.go(to: 9); _ = book.step(0.2)
            #expect(book.leaves.allSatisfy { $0.corner.y == tall / 2 })
        }
    }

    @Test func landingDoesNotDependOnTheFrameRate() {
        func after(_ dt: Double) -> CGPoint {
            var book = Leaves(place: 5, last: 20)
            book.go(to: 6); for _ in 0..<Int((0.5 / dt).rounded()) { _ = book.step(dt) }
            return book.leaves[0].at
        }
        #expect(abs(after(1 / 120).x - after(1 / 30).x) < 1e-6)
    }
}

struct StripTests {
    @Test func growingThumbsKeepTheirWidthAndStayUnderThePointer() {
        for count in [6, 30, 80] {
            let layout = StripLayout(widths: [0.5] + Array(repeating: 1, count: count), gaps: [0] + (0..<count).map { $0 % 9 == 0 ? 10 : 2 }, room: 900)
            #expect(layout.width <= 900.001 || layout.unit == 8)
            let rest = layout.spots(pointer: 0, amount: 0)
            #expect(rest.allSatisfy { $0.scale == 1 })
            var before = -1
            for x in stride(from: 0.0, through: layout.width, by: layout.width / 200) {
                let spots = layout.spots(pointer: x, amount: 1)
                #expect(abs(spots.last!.x + layout.widths.last! * spots.last!.scale - layout.width) < 0.5 && spots[0].x >= 0)
                let i = layout.index(at: x, in: spots)!
                #expect(i >= before, "the pointer never goes back"); before = i
                #expect(layout.widths[i] * spots[i].scale >= layout.widths[i] * 0.99)
            }
            #expect(before == count)
        }
    }

    /// Twelve chapters, in the smallest window and in a usual one.
    @Test(arguments: [732.0, 1212]) func aLongBookFitsIntoTheWindow(room: Double) {
        for count in [20, 63, 100, 225] {
            let gaps: [Double] = [0] + (0..<count).map { $0 % (count / 12 + 1) == 0 ? 10 : 2 }
            let layout = StripLayout(widths: [0.5] + Array(repeating: 1, count: count), gaps: gaps, room: room)
            #expect(layout.width <= room + 0.001 && layout.unit > 2, "\(count): \(layout.width)")
            for x in [0, layout.width / 2, layout.width] {
                let spots = layout.spots(pointer: x, amount: 1), i = layout.index(at: x, in: spots)!
                let end = spots[count].x + layout.widths[count] * spots[count].scale
                #expect(spots[0].x >= 0 && abs(end - layout.width) < 0.5)
                #expect(i == 0 || i == count || layout.widths[i] * spots[i].scale > 20, "under the pointer a page is large enough to see")
            }
            let first = layout.index(at: 0, in: layout.spots(pointer: 0, amount: 1)), final = layout.index(at: layout.width, in: layout.spots(pointer: layout.width, amount: 1))
            #expect(first == 0 && final == count, "both ends can be clicked")
        }
    }
}

@MainActor struct BookPlacementTests {
    private func year() async throws -> YearBook {
        var year = YearBook(cover: Cover(year: 2025, months: []))
        let photos = (0..<40).map { Photo(id: "\($0)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_751_500_000 + Double($0) * 7200)) }
        year.put(year.fill(month: 7, from: [Source(name: "Sea", photos: photos)], quality: [:]) { _, _ in nil }.book)
        for i in year.months[0].pages.indices { for p in year.months[0].pages[i].placed.indices { year.months[0].pages[i].placed[p].slot = Slot(x: 0, y: 0, width: 270, height: 200) } }
        return year
    }

    @Test func otherShapesFitAnyWindowToo() throws {
        for product in shapes.dropFirst() {
            var year = YearBook(cover: Cover(year: 2025)); year.choose(product)
            for size in [CGSize(width: 1000, height: 640), CGSize(width: 1440, height: 900), CGSize(width: 2560, height: 1300)] {
                let shape = BookPlacement.shape(size, year, pages: 60)
                let open = CGRect(x: shape.middle.x - shape.side, y: shape.middle.y - shape.high / 2, width: 2 * shape.side, height: shape.high)
                #expect(CGRect(x: 40, y: 56, width: size.width - 80, height: size.height - 56 - 132).contains(open), "\(size) \(open)")
                #expect(shape.high == shape.high.rounded() && abs(open.minY - open.minY.rounded()) < 1e-9 && open.contains(shape.cover.insetBy(dx: 1, dy: 1)))
                // Pages of 280 x 188 mm meet a whole height only every 70 points of width; the best of twelve widths is never more than 1/7 point away from one.
                #expect(abs(shape.high - shape.side * year.tall) < 0.15, "\(product.id) \(size) \(shape.side) \(shape.high)")
                // The turner's picture of the cover and the stage's have the same size, in whole points: also a screen that is no Retina one shows no step between them.
                let cover = BookPlacement.shape(size, year, pages: 0).cover, flat = BookPlacement().scene(year, loose: [:], camera: Camera(), size: size, focus: Focused(spread: year.spreads[0].id)).pages[0].place.rect
                #expect(cover.width == cover.width.rounded() && cover.height == cover.height.rounded() && flat == cover, "\(product.id) \(size) \(flat) \(cover)")
            }
        }
    }

    @Test func theBookFitsAnyWindowAndMeetsThePixels() {
        for size in [CGSize(width: 820, height: 560), CGSize(width: 1000, height: 640), CGSize(width: 1440, height: 900), CGSize(width: 2560, height: 1300), CGSize(width: 1441, height: 811)] {
            let shape = BookPlacement.shape(size, YearBook(cover: Cover(year: 2025)), pages: 60)
            let open = CGRect(x: shape.middle.x - shape.side, y: shape.middle.y - shape.side / 2, width: 2 * shape.side, height: shape.side)
            #expect(CGRect(x: 40, y: 56, width: size.width - 80, height: size.height - 56 - 132).contains(open), "\(size) \(open)")
            #expect(CGRect(origin: .zero, size: size).contains(shape.cover))
            #expect([open.minX, open.minY, open.width].allSatisfy { $0 == $0.rounded() })
        }
    }

    @Test func theBoardsStandClearOfTheSideBar() {
        for size in [CGSize(width: 820, height: 560), CGSize(width: 1440, height: 900)] {
            let shape = BookPlacement.shape(size, YearBook(cover: Cover(year: 2025)), pages: 60)
            let right = Double(shape.middle.x) + shape.side, most = Double(size.width) - Rail.room - 20
            #expect(right <= most)
        }
    }

    @Test func underTheClosedBackNothingShows() async throws {
        let year = try await year(), all = year.spreads, view = BookPlacement(), size = CGSize(width: 1440, height: 900)
        var focus = Focused(spread: all.last!.id, isClose: true)
        func seen() -> Int {
            let scene = view.scene(year, loose: [:], camera: Camera(), size: size, focus: focus)
            let pages = scene.pages.count(where: { $0.place.opacity > 0.05 }), photos = scene.photos.count(where: { $0.place.opacity > 0.05 })
            return pages + photos
        }
        let open = seen()
        focus.isAtBack = true
        #expect(open > 2 && seen() == 0)
        focus.isAtBack = false
        #expect(seen() == open)
    }

    /// The white behind a cover's title reaches the edge of the paper, and its picture ends there.
    @Test func theWordsOfACoverStayOnThePaper() throws {
        for product in shapes {
            var year = YearBook(cover: Cover(year: 2025)); year.choose(product)
            let page = year.coverSpots(at: BookPlacement.shape(CGSize(width: 1440, height: 900), year, pages: 0).cover, isFitted: true).page
            let words = try #require(PagePainter.texts(of: page)), area = words.area
            let high = Double(page.place.rect.height / page.place.rect.width) * page.width, right = area.x + area.width, bottom = area.y + area.height
            #expect(area.x >= 0 && area.y >= 0, "\(product.id)")
            #expect(right <= page.width + 1e-9 && bottom <= high + 0.001, "\(product.id)")
        }
    }

    @Test func onlyTheOpenSpreadShowsAndItsNeighboursWait() async throws {
        let year = try await year(), all = year.spreads, view = BookPlacement(), size = CGSize(width: 1440, height: 900)
        let shape = BookPlacement.shape(size, year, pages: year.pages.count)
        for (i, spread) in all.enumerated() {
            let scene = view.scene(year, loose: [:], camera: Camera(), size: size, focus: Focused(spread: spread.id))
            let shown = scene.pages.filter { $0.place.opacity > 0.05 }
            #expect(Set(shown.map(\.spread)) == [spread.id])
            #expect(scene.pages.allSatisfy { $0.isBound })
            if i == 0 { #expect(shown[0].place.rect.origin == shape.cover.origin && abs(shown[0].place.rect.width - shape.cover.width) <= 0.5, "the turner rounds to whole points") } else { #expect(shown.first { $0.side == .right }!.place.rect.minX == shape.middle.x && shown.count == 2) }
            // Unseen, but close enough to being seen that their photos are loaded.
            let waiting = Set(scene.pages.filter { $0.place.opacity > 0.004 && $0.place.opacity < 0.05 }.map(\.spread))
            #expect(waiting == Set([i - 1, i + 1].filter(all.indices.contains).map { all[$0].id }))
            #expect(scene.pages.filter { waiting.contains($0.spread) }.allSatisfy { $0.place.depth < -1 })
        }
    }
}

@Test func theShadersCompile() throws { _ = try TurnerKit() }
