import Foundation
import Testing
@testable import BookCore

@Suite struct AutomaticLayout {
    /// The shapes of phone photos, as they follow each other in a month: upright, across, square, a panorama.
    static let shapes = [0.75, 0.75, 1.33, 0.56, 1.78, 0.75, 1.0, 1.33, 0.56, 0.75, 4.0, 1.5, 0.75, 1.78, 0.47, 1.33, 0.75, 0.56, 1.33, 0.75]
    static func aspects(_ count: Int, from start: Int = 0) -> [Double] { (0..<count).map { shapes[($0 + start) % shapes.count] } }
    func slots(_ aspects: [Double], _ width: Double = 250, _ height: Double = 250) async throws -> [Slot] {
        try await TreeLayouter().slots(aspects: aspects, width: width, height: height)
    }
    func size(_ slot: Slot) -> Double { slot.width * slot.height }

    /// Whole photos inside the area, `gap` or more apart, and the group in the middle, touching two opposite sides.
    func expectGood(_ slots: [Slot], _ aspects: [Double], _ width: Double, _ height: Double, gap: Double = PageSize.gap, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(slots.count == aspects.count, sourceLocation: sourceLocation)
        #expect(zip(slots, aspects).allSatisfy { abs($0.width / $0.height / $1 - 1) < 1e-6 }, sourceLocation: sourceLocation)
        for (i, a) in slots.enumerated() { for b in slots[(i + 1)...] {
            let apart = max(b.x - a.x - a.width, a.x - b.x - b.width, b.y - a.y - a.height, a.y - b.y - b.height)
            #expect(apart > gap - 1e-6, sourceLocation: sourceLocation)
        } }
        let left = slots.map(\.x).min()!, top = slots.map(\.y).min()!, right = width - slots.map { $0.x + $0.width }.max()!, bottom = height - slots.map { $0.y + $0.height }.max()!
        #expect(abs(left - right) < 1e-6 && abs(top - bottom) < 1e-6 && abs(min(left, top)) < 1e-6, sourceLocation: sourceLocation)
    }

    /// A narrow photo has its caption on more lines than was guessed, and got smaller for it, with wide gaps beside it.
    @Test func aNarrowPhotoWithACaptionFillsItsPlace() async throws {
        var wide: [String] = []
        for mix in GalleryPage.mixes { for count in 2...12 {
            guard let made = GalleryPage(.saal28x19, mix, .words, count: count) else { continue }
            let page = try await made.laidOut(by: TreeLayouter()), slots = page.placed.map(\.slot)
            let i = page.placed.firstIndex { $0.caption != nil }!, a = slots[i]
            for (j, b) in slots.enumerated() where j != i && min(a.y + a.height, b.y + b.height) - max(a.y, b.y) > a.height * 0.7 {
                let gap: Double = max(b.x - a.x - a.width, a.x - b.x - b.width)
                if gap > 5.8, gap < 12 { wide.append("\(mix.name), \(count) photos: \(gap)") }
            }
        } }
        // Now and then the other page would be much emptier.
        #expect(wide.count <= 3, "\(wide)")
    }

    /// Always the same two cells beside each other, the first of this height.
    private struct TwoCells: PageLayouter {
        let height: Double
        func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] { [Slot(x: 0, y: 0, width: 60, height: self.height), Slot(x: 64, y: 0, width: 100, height: self.height)] }
    }
    /// Its words need less paper than was planned: what is left may not push the photo clearly below the one beside it.
    @Test func aPhotoWithACaptionBeginsBesideItsNeighbour() async throws {
        var page = Page(photos: (0..<2).map { Photo(id: "\($0)", width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_750_000_000 + Double($0))) })
        page.placed[0].caption = "The boat"
        for height in [54.0, 70, 120] {
            let made = try await page.laidOut(by: TwoCells(height: height)), low = made.placed[0].slot.y - made.placed[1].slot.y
            #expect(low > -1e-9 && low <= 3, "\(height) mm: \(low)")
            let words = try #require(made.captionArea(0))
            #expect(words.y + words.height <= made.placed[1].slot.y + height + 1e-6)
        }
    }

    @Test(arguments: [1, 2, 3, 4, 5, 7, 9, 12, 13, 20, 21]) func photosAreWholeApartAndInTheMiddle(count: Int) async throws {
        for (width, height) in [(250.0, 250.0), (276, 120)] {
            let aspects = Self.aspects(count, from: count)
            expectGood(try await slots(aspects, width, height), aspects, width, height)
        }
    }

    @Test func thePageIsFullAndNoPhotoIsTiny() async throws {
        var covered = 0.0
        for start in [0, 3, 6, 9] { for count in 5...11 {
            let sizes = try await slots(Self.aspects(count, from: start)).map(size), share = sizes.reduce(0, +) / 62500
            covered += share / 28
            #expect(share > 0.6, "\(count) photos from \(start)")
            #expect(sizes.max()! / sizes.min()! < 7, "\(count) photos from \(start)")
        } }
        #expect(covered > 0.85)
    }

    @Test func timeFlowsToTheRightAndDown() async throws {
        for start in [0, 4, 8] { for count in 2...10 {
            let slots = try await slots(Self.aspects(count, from: start))
            #expect(slots[1...].allSatisfy { $0.x > slots[0].x + 1 || $0.y > slots[0].y + 1 }, "the first photo is at the top left")
            for (i, a) in slots.enumerated() { #expect(slots[(i + 1)...].allSatisfy { $0.x > a.x + 1 || $0.y > a.y + 1 }) }
        } }
        // Twelve of a kind are read in rows.
        let rows = try await slots(Array(repeating: 1, count: 12), 250, 187)
        #expect(rows.indices.sorted { (rows[$0].y.rounded(), rows[$0].x) < (rows[$1].y.rounded(), rows[$1].x) } == Array(0..<12))
    }

    @Test func theSamePhotosAlwaysGetTheSamePage() async throws {
        let aspects = Self.aspects(6)
        #expect(try await slots(aspects) == slots(aspects))
    }

    /// Five of a kind have two large places and three small ones.
    @Test(arguments: 0..<5) func aFavouriteGetsALargerPlace(favourite: Int) async throws {
        let page = try await Page(photos: (0..<5).map { photo("\($0)", minutes: Double($0)) }).laidOut(by: TreeLayouter(), favourites: ["\(favourite)"])
        let sizes = page.placed.map { size($0.slot) }
        #expect(page.placed.map(\.id) == (0..<5).map(String.init) && !page.needsLayout)
        #expect(sizes[favourite] > sizes.max()! - 1 && sizes[favourite] > sizes.min()! * 1.5)
    }

    @Test func aFavouriteIsNeverSmallerForIt() async throws {
        for count in [2, 3, 6, 7] {
            let aspects = Self.aspects(count, from: 3), plain = try await slots(aspects).map(size)
            for i in 0..<count {
                let chosen = try await TreeLayouter().slots(aspects: aspects, importance: aspects.indices.map { $0 == i ? 2 : 1 }, width: 250, height: 250)
                expectGood(chosen, aspects, 250, 250)
                #expect(size(chosen[i]) > plain[i] * 0.99, "photo \(i) of \(count)")
            }
        }
    }

    @Test func favouritesOnlyAreAPageLikeAnyOther() async throws {
        let aspects = Self.aspects(6)
        #expect(try await TreeLayouter().slots(aspects: aspects, importance: aspects.map { _ in 2 }, width: 250, height: 250) == slots(aspects))
    }

    @Test func onePhotoFillsTheAreaCentred() async throws {
        #expect(try await slots([2], 200, 200) == [Slot(x: 0, y: 50, width: 200, height: 100)])
        #expect(try await slots([], 200, 200).isEmpty)
    }

    /// Under a long text only 40 mm are left. Photos stay whole there, with thinner gaps if they have to.
    @Test(arguments: [2, 12, 80]) func manyPhotosOnLittlePaper(count: Int) async throws {
        let aspects = Self.aspects(count)
        expectGood(try await slots(aspects, 250, 40), aspects, 250, 40, gap: 0)
    }

    @Test func extremeShapesFindAPlace() async throws {
        for aspects in [[12, 0.1], [20, 20, 20], [0.05, 0.05], [8, 1, 0.1, 1]] { expectGood(try await slots(aspects), aspects, 250, 250) }
    }

    /// Not optimised, as here, it takes some thirty times as long as in the app, where 20 photos need about 20 ms.
    @Test func itIsQuick() async throws {
        let time = try await ContinuousClock().measure { for count in [3, 6, 9, 12] { _ = try await slots(Self.aspects(count)) } }
        #expect(time < .seconds(10))
    }
}
