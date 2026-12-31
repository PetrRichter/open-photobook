import BookCore
import Foundation
import Testing
@testable import PhotoBook

private let size = CGSize(width: 1440, height: 900)

@MainActor struct LiveTests {
    /// The scene as it is when the grid was scrolled this far.
    private func scene(_ view: LivePlacement, _ year: YearBook, _ loose: [Int: [Photo]], top: Double = 0, open: UUID) -> StageScene {
        view.scene(year, loose: loose, camera: Camera(x: 720, y: top + 450, zoom: 1), size: size, focus: Focused(spread: open, isClose: true))
    }

    @Test func aPhotoOnAPageIsInTheGridOnceMore() async throws {
        let (year, loose) = try await demoYear(), view = LivePlacement(), open = year.spreads[2]
        let all = scene(view, year, loose, open: open.id), frame = view.frame(size)
        let grid = all.photos.filter { $0.place.opacity > 0 && $0.home.isLoose }
        #expect(Set(all.photos.map(\.id)).count == all.photos.count)
        // The first rows are filled from edge to edge and nothing covers anything.
        for i in 0..<frame.columns * 5 {
            let spot = grid.first { $0.photo.id == view.listing.photos[i].id }
            #expect(spot?.place.rect == frame.rect(i))
            #expect(spot?.id.isInGrid == (year.page(of: spot!.photo.id) != nil))
        }
        #expect(abs(frame.rect(frame.columns - 1).maxX - frame.split) < 0.001 && frame.rect(0).minX == 0)
        #expect(!grid.contains { $0.place.rect.maxX > frame.split + 0.001 })
        // Marks: a small book on what is in the book, a frame on what is on the open pages.
        for spot in grid {
            let page = year.page(of: spot.photo.id), isOpen = page.map { $0.id == open.left?.id || $0.id == open.right?.id } ?? false
            #expect((spot.mark.ring == 1) == isOpen && (spot.mark.book > 0) == (page != nil && !isOpen))
            if isOpen { #expect(spot.mark.page == open.number * 2 - (page!.id == open.left!.id ? 1 : 0)) }
        }
    }

    @Test func theBookStaysInTheWindowWhileTheGridScrolls() async throws {
        let (year, loose) = try await demoYear(), view = LivePlacement(), open = year.spreads[3].id
        let a = scene(view, year, loose, open: open), b = scene(view, year, loose, top: 700, open: open)
        for (one, other) in zip(a.pages, b.pages) { #expect(abs(other.place.rect.minY - one.place.rect.minY - 700) < 0.001 && one.place.rect.minX == other.place.rect.minX) }
        #expect(a.pages.filter { $0.place.opacity > 0 }.allSatisfy { $0.spread == open })
        for spot in b.photos where spot.home.isLoose && spot.place.opacity > 0 { #expect(spot.place.rect == view.frame(size).rect(view.listing.index[spot.photo.id]!)) }
    }

    @Test func theGridAndTheBookFollowEachOther() async throws {
        let (year, loose) = try await demoYear(), view = LivePlacement()
        for spread in year.spreads {
            let camera = view.camera(for: .spread(spread.id), year, loose: loose, size: size, from: Camera())
            let found = view.spread(top: camera.y - 450, size), at = year.spreads.firstIndex { $0.id == found }
            // Near the start and the end several spreads share the same rows.
            #expect(at != nil && abs(at! - spread.number) <= 2, "\(spread.number) \(at ?? -1)")
        }
        // Every way through the grid turns the book forward only.
        var last = 0
        for top in stride(from: 0, through: view.frame(size).end, by: 40) {
            guard let id = view.spread(top: top, size), let at = year.spreads.firstIndex(where: { $0.id == id }) else { continue }
            #expect(at >= last - 1); last = max(last, at)
        }
        #expect(last >= year.spreads.count - 3)
    }

    /// The first row would lie under the buttons of the window otherwise.
    @Test func theFirstPagesOpenAtTheVeryTop() async throws {
        let (year, loose) = try await demoYear(), view = LivePlacement()
        // `#expect` holds a Double and a CGFloat for different even when they are equal, so both sides are Doubles.
        #expect(view.camera(for: .spread(year.spreads[1].id), year, loose: loose, size: size, from: Camera()).y == Double(size.height / 2))
        #expect(view.camera(for: .spread(year.spreads[5].id), year, loose: loose, size: size, from: Camera()).y > size.height / 2 + 50)
    }

    @Test func theDividerSnaps() {
        #expect(LiveFrame.snapped(0.1, speed: 0) == 0 && LiveFrame.snapped(0.8, speed: 0) == 1)
        #expect(LiveFrame.snapped(0.36, speed: 0) == LiveFrame.normal && LiveFrame.snapped(0.47, speed: 0) == 0.5)
        #expect(LiveFrame.snapped(0.42, speed: 0) == 0.42 && LiveFrame.snapped(0.65, speed: 3) == 1)
    }

    @Test func theBookFitsBesideTheGrid() {
        for window in [size, CGSize(width: 1000, height: 640), CGSize(width: 820, height: 560), CGSize(width: 2560, height: 1400)] {
            for share in stride(from: 0.0, through: 1, by: 0.05) {
                let frame = LiveFrame(size: window, share: share, count: 300), book = CGRect(x: frame.page.minX, y: frame.page.minY, width: frame.page.width * 2, height: frame.page.height)
                #expect(CGRect(origin: .zero, size: window).contains(book), "\(window) \(share)")
                if share < 0.7 { #expect(book.minX > frame.split, "\(window) \(share)") }
                #expect(frame.cell > 88 && frame.cell < 220)
            }
        }
    }

    /// At its usual place the grid began outside the smallest window.
    @Test func threeWholeColumnsStandInTheSmallestWindow() {
        let window = CGSize(width: 820, height: 560), frame = LiveFrame(size: window, share: LiveFrame.normal, count: 300), last = Double(frame.rect(frame.columns - 1).maxX)
        #expect(frame.columns == 3 && frame.left == 0 && abs(last - frame.split) < 0.001)
        let beside = LiveFrame(size: CGSize(width: 460, height: 560), share: LiveFrame.normal, count: 300, window: 820)
        #expect(beside.cell == frame.cell && beside.left < 0, "with the side bar open the photos keep their size")
        #expect(LiveFrame(size: window, share: 0.2, count: 300).left < 0, "and pushed narrower it slides out")
    }

    @Test func aFlightStartsInTheGridAndEndsOnThePage() async throws {
        let (year, loose) = try await demoYear(), view = LivePlacement(), open = year.spreads[2]
        let spot = scene(view, year, loose, open: open.id).photos.first { $0.home == .page(open.left!.id) }!
        var trip = LivePlacement.Trip(from: CGRect(x: 10, y: 300, width: 117, height: 117))
        #expect(trip.moved(spot, 0).place.rect == trip.from)
        trip.time = LivePlacement.Trip.duration
        let end = trip.moved(spot, 0)
        #expect(abs(end.place.rect.midX - spot.place.rect.midX) < 0.001 && abs(end.place.rect.width - spot.place.rect.width) < 0.001 && end.crop == spot.crop && abs(end.place.turn) < 1e-9)
    }

    @Test func listsKeepTheirMonths() {
        let day = 86_400.0, photos = (0..<400).map { Photo(id: "\($0)", width: 4, height: 3, date: Date(timeIntervalSince1970: 1_735_700_000 + Double($0) * day)) }
        let all = Listing.byDate(photos.shuffled())
        #expect(all.photos.map(\.id) == photos.map(\.id))
        #expect(all.groups.count == 14 && all.groups[0].range == 0..<31)
        #expect(all.groups.allSatisfy { group in group.range.allSatisfy { all.group(of: $0) == all.groups.firstIndex { $0.range == group.range } } })
        let left = all.without(Set(photos[..<40].map(\.id)))
        #expect(left.photos.count == 360 && left.groups[0].range == 0..<19 && left.index["40"] == 0)
        #expect(all.first(from: photos[100].date) == 100)
        // The same photo in two albums is one photo.
        #expect(Listing([("a", nil, [photos[0], photos[1]]), ("b", nil, [photos[1], photos[2]])]).photos.count == 3)
    }

    /// Of a whole library only what is near the window is in the scene, and each frame is cheap.
    @Test func thirtyThousandPhotosAreFewInTheScene() async throws {
        let many = (0..<30_000).map { Photo(id: "many-\($0)", width: $0 % 3 == 0 ? 3000 : 4000, height: 3000, date: Date(timeIntervalSince1970: 1_300_000_000 + Double($0) * 15_000)) }
        let (year, loose) = try await demoYear(), view = LivePlacement(), open = year.spreads[2].id
        _ = scene(view, year, loose, open: open)
        view.show(Listing.byDate(many))
        let frame = view.frame(size)
        #expect(frame.end > 800_000)
        let start = ContinuousClock.now
        var most = 0, frames = 0
        for top in stride(from: 0, to: 120_000, by: 60.0) { most = max(most, scene(view, year, loose, top: top, open: open).photos.count); frames += 1 }
        let each = (ContinuousClock.now - start) / frames
        #expect(most < 350)
        #expect(each < .milliseconds(80), "\(each)")  // only that it does not go through all photos: this build is not optimised, and the check measures the real one
        // Every row in the window is there.
        let now = scene(view, year, loose, top: 500_000, open: open).photos.filter { $0.photo.id.hasPrefix("many") }.map(\.place.rect)
        for i in frame.rows(from: 500_000, to: 500_900) { #expect(now.contains(frame.rect(i))) }
    }
}
