import Foundation
import Testing
@testable import BookCore

let t0 = Date(timeIntervalSince1970: 1_751_360_400) // 1 July 2025, 09:00 UTC

func photo(_ id: String, minutes: Double = 0, w: Int = 4000, h: Int = 3000) -> Photo {
    Photo(id: id, width: w, height: h, date: t0.addingTimeInterval(minutes * 60))
}

/// Puts photos in a row, so book logic can be tested without real layouts.
struct RowLayouter: PageLayouter {
    func slots(aspects: [Double], width: Double, height: Double) async throws -> [Slot] {
        let w = width / Double(max(aspects.count, 1))
        return aspects.indices.map { Slot(x: Double($0) * w, y: 0, width: w, height: w / aspects[$0]) }
    }
}

func ids(_ page: Page) -> [String] { page.placed.map(\.photo.id) }

@Suite struct Splitting {
    @Test func everyPhotoLandsOnExactlyOnePageInOrder() {
        let photos = (0..<38).map { photo("p\($0)", minutes: Double($0) * 200) }
        let pages = splitIntoPages(photos, target: 10)
        #expect(pages.flatMap { $0 }.map(\.id) == photos.map(\.id))
        #expect(pages.allSatisfy { (2...16).contains($0.count) })
    }

    @Test func splitsAtTheLongBreak() {
        let morning = (0..<5).map { photo("m\($0)", minutes: Double($0)) }
        let nextDay = (0..<7).map { photo("n\($0)", minutes: 1440 + Double($0)) }
        #expect(splitIntoPages(morning + nextDay, target: 6).map(\.count) == [5, 7])
    }

    @Test func smallAndEmptyTrips() {
        #expect(splitIntoPages([], target: 6).isEmpty)
        #expect(splitIntoPages([photo("a")], target: 6).map(\.count) == [1])
    }
}

@Suite struct Drafting {
    let sources = [
        Source(name: "Camera Roll", photos: [photo("c1", minutes: -500), photo("c2", minutes: 9000)]),
        Source(name: "Sisikon ", photos: (0..<4).map { photo("s\($0)", minutes: 1440 * 22 + Double($0)) }),
        Source(name: "Walensee", photos: (0..<4).map { photo("w\($0)", minutes: Double($0)) }),
    ]

    @Test func monthOpensThenTripsByDateThenCameraRoll() {
        let book = draft(year: 2025, month: 7, sources: sources, aside: [], opener: "w2")
        #expect(book.pages.map(\.title) == ["July 2025", "Walensee · 1 July", "Sisikon · 23 July", "Camera Roll"])
        #expect(book.pages[0].style == .month)
        #expect(ids(book.pages[0]) == ["w2"])
        #expect(ids(book.pages[1]) == ["w0", "w1", "w3"])
    }

    @Test func setAsidePhotosAreKeptInTheTray() {
        let book = draft(year: 2025, month: 7, sources: sources, aside: ["s1"], opener: nil)
        #expect(book.aside.map(\.id) == ["s1"])
        #expect(!book.pages.contains { ids($0).contains("s1") })
    }

    @Test func leftOutPhotosDoNotStretchTheTripDates() {
        let trip = Source(name: "Trip", photos: [photo("a"), photo("b"), photo("copy", minutes: 60 * 24 * 40)])
        #expect(draft(year: 2025, month: 7, sources: [trip], aside: ["copy"], opener: nil).pages[1].title == "Trip · 1 July")
    }

    @Test func aPhotoInTwoAlbumsAppearsOnceInTheTrip() {
        let shared = photo("x", minutes: 2)
        let book = draft(year: 2025, month: 7, sources: [
            Source(name: "Camera Roll", photos: [shared, photo("c")]),
            Source(name: "Trip", photos: [shared, photo("t")]),
        ], aside: [], opener: nil)
        #expect(book.pages.first { $0.title.hasPrefix("Trip") }.map(ids) == ["t", "x"])
        #expect(book.pages.flatMap(ids).filter { $0 == "x" }.count == 1)
    }

    @Test func tripTitleShowsDateRange() {
        let range = [photo("a"), photo("b", minutes: 1440 * 2)]
        #expect(tripTitle("Clariden", range) == "Clariden · 1–3 July")
        let across = [photo("a", minutes: -1440 * 2), photo("b")]
        #expect(tripTitle("Clariden", across) == "Clariden · 29 June – 1 July")
    }

    @Test func aTitleOverTwoYearsNamesBoth() {
        let christmas = [photo("a", minutes: 1440 * 176), photo("b", minutes: 1440 * (176 + 365))]
        #expect(tripTitle("Grandma", christmas) == "Grandma · 24 December 2025 – 24 December 2026")
    }

    /// From a messenger, or scanned.
    @Test func aPhotoWithoutADateChangesNoTitleAndNoOrder() {
        let undated = Photo(id: "x", width: 4, height: 3, date: .distantPast)
        #expect(tripTitle("Rome", [undated, photo("a", minutes: 1440 * 2), photo("b", minutes: 1440 * 8)]) == "Rome · 3–9 July")
        #expect(tripTitle("Rome", [undated]) == "Rome")
        let rome = Source(name: "Rome", photos: [undated, photo("r", minutes: 1440 * 8)]), lake = Source(name: "Lake", photos: [photo("l")]), scans = Source(name: "Scans", photos: [Photo(id: "z", width: 4, height: 3, date: .distantPast)])
        #expect(draft(year: 2025, month: 7, sources: [scans, rome, lake], aside: [], opener: nil).pages.map(\.title).filter { !$0.isEmpty } == ["July 2025", "Lake · 1 July", "Rome · 9 July", "Scans"])
    }

    @Test func aMonthDoesNotEndWithAnEmptyPageWhereOneMoreHelps() {
        func pages(_ photos: [Photo]) -> [[String]] { draft(year: 2025, month: 7, sources: [Source(name: "Trip", photos: photos)], aside: [], opener: "0").pages.map(ids) }
        // Two pages of six, the second with a night after its second photo.
        let photos = (0..<13).map { photo("\($0)", minutes: Double($0) + ($0 > 6 ? 3000 : 0) + ($0 > 8 ? 600 : 0)) }
        #expect(pages(photos) == [["0"], ["1", "2", "3", "4", "5", "6"], ["7", "8"], ["9", "10", "11", "12"]])
        #expect(pages((0..<4).map { photo("\($0)", minutes: Double($0)) }).count == 2, "even already")
        // Two pages of four are too small to divide.
        let few = (0..<9).map { photo("\($0)", minutes: Double($0) + ($0 > 4 ? 90_000 : 0)) }
        #expect(pages(few).map(\.count).allSatisfy { $0 < 6 } ? pages(few).count == 3 : pages(few).count % 2 == 0)
    }
}

extension MonthBook {
    /// Drops a photo as the app does, in a year with only this month.
    @discardableResult mutating func drop(_ id: String, on target: DropTarget) -> Set<UUID> {
        var year = YearBook(cover: Cover(year: year, months: []), months: [self])
        let known = (pages.flatMap(\.placed).map(\.photo) + aside).first { $0.id == id }
        defer { self = year.month(month)! }
        return year.drop(known ?? photo(id), on: target)
    }
}

@Suite struct Editing {
    func book() -> MonthBook {
        var b = MonthBook(year: 2025, month: 7)
        b.pages = [Page(photos: [photo("a"), photo("b", w: 3000, h: 4000)]), Page(photos: [photo("c")])]
        b.aside = [photo("z")]
        return b
    }

    @Test func removingNeverLosesAPhoto() {
        var b = book()
        b.remove("a")
        #expect(b.aside.map(\.id) == ["z", "a"])
        b.deletePage(b.pages[1].id)
        #expect(b.pages.count == 1)
        #expect(b.aside.map(\.id) == ["z", "a", "c"])
    }

    @Test func unknownPhotosAndPagesChangeNothing() {
        var b = book()
        let before = b
        #expect(b.drop("a", on: .swap("nope")).isEmpty)
        #expect(b.remove("nope").isEmpty)
        #expect(b.drop("a", on: .add(UUID())).isEmpty)
        #expect(b == before)
    }

    @Test func addPageGoesAfterTheGivenOne() {
        var b = book()
        let new = b.addPage(after: b.pages[0].id)
        #expect(b.pages.map(\.id).firstIndex(of: new) == 1)
        #expect(b.pages.count == 3)
    }

    @Test func titleMakesRoomAboveThePhotos() async throws {
        var page = Page(photos: [photo("a"), photo("b")])
        let plain = try await page.laidOut(by: RowLayouter())
        page.title = "Sisikon"
        page.text = "Paddling on the lake."
        let titled = try await page.laidOut(by: RowLayouter())
        #expect(plain.placed[0].slot.y == PageSize.margin)
        #expect(titled.placed[0].slot.y > plain.placed[0].slot.y)
        #expect(titled.photoArea.height < plain.photoArea.height - 10)
    }
}

@Suite struct Saving {
    @Test func reopensExactlyAsSaved() throws {
        let store = BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        var b = MonthBook(year: 2025, month: 7)
        b.pages = [Page(title: "Ahoj · Žluťoučký", text: "x", photos: [photo("a")])]
        try store.save(b)
        #expect(try store.load(year: 2025, month: 7) == b)
        #expect(try store.load(year: 2025, month: 8) == nil)
        #expect(store.saved().map(\.month) == [7])
    }

    @Test func aDamagedFileIsReportedNotReplaced() throws {
        let store = BookStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.folder) }
        try store.save(MonthBook(year: 2025, month: 7))
        try Data("{broken".utf8).write(to: store.folder.appending(path: "2025-07.json"))
        #expect(throws: (any Error).self) { try store.load(year: 2025, month: 7) }
    }
}

@Suite struct FolderNames {
    @Test(arguments: [("7-July", 7), ("10 - Oktober", 10), (" 11 -  Novemeber", 11), ("1 - January ", 1), ("12-December", 12), ("7-Juli", 7), ("6 - červen", 6), ("02 - Fevrier", 2), ("8-AGOSTO 2025", 8)])
    func monthFromFolderName(name: String, month: Int) { #expect(monthNumber(name) == month) }

    @Test(arguments: ["Finals", "13-x", "2021", "1. Den", "Sisikon", "0-x", "3-Day Hike", "1 - Paris", "7-March", "7-"])
    func otherNamesAreNotMonths(name: String) { #expect(monthNumber(name) == nil) }
}

@Suite struct NearIdentical {
    let photos = [photo("a"), photo("b", minutes: 0.1), photo("c", minutes: 0.2), photo("d", minutes: 600)]

    @Test func keepsTheBestOfEachCluster() {
        let aside = nearIdentical(photos, quality: ["a": 0.1, "b": 0.9, "c": 0.3, "d": 0]) { _, _ in 0.1 }
        #expect(aside == ["a", "c"], "d was taken hours later, so it stays")
    }

    @Test func anEditedCopySavedWeeksLaterGoesAndTheOriginalDateStays() {
        let pair = [photo("original"), photo("copy", minutes: 60 * 24 * 17)]
        #expect(nearIdentical(pair, quality: ["copy": 1]) { _, _ in 0.057 } == ["copy"])
        #expect(nearIdentical(pair, quality: [:]) { _, _ in 0.114 }.isEmpty, "similar pictures from different days both stay")
    }

    /// The parked car of July 2025: two shots 17 s apart, plus an edited copy of the first.
    @Test func aLateCopyOfOneShotInABurstGoesToo() {
        let cars = [photo("car1"), photo("car2", minutes: 0.3), photo("copy of car1", minutes: 60 * 24 * 17)]
        let aside = nearIdentical(cars, quality: ["car1": 0.52, "car2": 0.47, "copy of car1": 0.54]) { x, y in
            [x.id, y.id].contains("car2") ? 0.25 : 0.057
        }
        #expect(aside == ["car2", "copy of car1"])
    }

    @Test func differentPicturesStay() {
        #expect(nearIdentical(photos, quality: [:]) { _, _ in 5 }.isEmpty)
        #expect(nearIdentical(photos, quality: [:]) { _, _ in nil }.isEmpty)
    }

    @Test func aChainOfSmallChangesIsNotOneCluster() {
        let aside = nearIdentical(photos, quality: ["a": 1, "b": 0, "c": 0.5]) { x, y in
            Set([x.id, y.id]) == ["a", "c"] ? 5 : 0.1
        }
        #expect(aside == ["b"])
    }

    @Test func aFavouriteStaysWhateverTheQualitySays() {
        let quality = ["a": 0.1, "b": 0.9, "c": 0.3]
        #expect(nearIdentical(photos, quality: quality, favourites: ["a"]) { _, _ in 0.1 } == ["b", "c"])
        #expect(nearIdentical(photos, quality: quality, favourites: ["a", "c"]) { _, _ in 0.1 } == ["a", "b"], "of two favourites the better one")
        let trip = Source(name: "Trip", photos: [photo("trip")]), roll = Source(name: "", photos: [photo("roll", minutes: 0.1)])
        #expect(nearIdentical(in: [trip, roll], quality: [:]) { _, _ in 0.1 } == ["roll"])
        #expect(nearIdentical(in: [trip, roll], quality: [:], favourites: ["roll"]) { _, _ in 0.1 } == ["trip"], "also against a trip's photo")
    }

    /// Edited in Apple Photos between the reading of two albums.
    @Test func onePhotoWithTwoSizesIsNotItsOwnTwin() {
        let trip = Source(name: "Trip", photos: [photo("a")]), roll = Source(name: "", photos: [photo("a", w: 3000), photo("b", minutes: 500)])
        #expect(nearIdentical(in: [roll, trip], quality: [:]) { _, _ in 0.01 } == ["b"])
        #expect(nearIdentical(in: [roll, trip], quality: [:]) { _, _ in 0.5 }.isEmpty)
    }

    @Test func anEditedCopyStaysOnlyAsTheFavourite() {
        let pair = [photo("original"), photo("copy", minutes: 60 * 24 * 17)]
        #expect(nearIdentical(pair, quality: [:], favourites: ["copy"]) { _, _ in 0.057 } == ["original"])
        #expect(nearIdentical(pair, quality: ["copy": 1], favourites: ["copy", "original"]) { _, _ in 0.057 } == ["copy"], "the right date decides again")
    }
}

@Suite struct Opener {
    @Test func bestLandscapeFromATripThatCanSpareIt() {
        let trip = Source(name: "Trip", photos: [photo("t1"), photo("t2"), photo("t3"), photo("tall", w: 3000, h: 4000)])
        let small = Source(name: "Small", photos: [photo("s")])
        let roll = Source(name: "Camera Roll", photos: (0..<5).map { photo("c\($0)") })
        let quality = ["t1": 0.2, "t2": 0.6, "t3": 0.7, "tall": 0.9, "s": 1, "c0": 1]
        #expect(chooseOpener([small, trip], aside: ["t3"], quality: quality) == nil, "3 left is too few to give one away")
        #expect(chooseOpener([roll, small, trip], aside: [], quality: quality) == "t3")
        #expect(chooseOpener([roll], aside: [], quality: quality) == "c0")
        #expect(chooseOpener([small], aside: [], quality: quality) == nil)
        // Phones take upright photos: better one of those than an empty first page.
        let upright = Source(name: "Walk", photos: (0..<4).map { photo("u\($0)", w: 3000, h: 4000) })
        #expect(chooseOpener([upright], aside: [], quality: ["u2": 0.8]) == "u2")
        #expect(chooseOpener([roll, upright], aside: [], quality: quality) == "c0", "a landscape photo still comes first")
    }

    @Test func aPortraitBookOpensWithAnUprightPhoto() {
        let trip = Source(name: "Trip", photos: (0..<4).map { photo("w\($0)") } + [photo("tall", w: 3000, h: 4000), photo("strip", w: 1000, h: 4000)])
        let quality = ["w1": 1, "strip": 0.9, "tall": 0.1]
        #expect(chooseOpener([trip], aside: [], quality: quality, tall: 4.0 / 3) == "tall" && chooseOpener([trip], aside: [], quality: quality) == "w1")
        #expect(chooseOpener([trip], aside: ["tall"], quality: quality, tall: 4.0 / 3) == "w1", "without one as ever")
    }

    @Test func aFavouriteOfTheRightShapeOpensTheMonth() {
        let trip = Source(name: "Trip", photos: (0..<4).map { photo("t\($0)") } + [photo("tall", w: 3000, h: 4000)])
        let roll = Source(name: "Camera Roll", photos: (0..<5).map { photo("c\($0)") })
        func opener(_ favourites: Set<String>, aside: Set<String> = []) -> String? { chooseOpener([roll, trip], aside: aside, quality: ["t2": 0.9, "c4": 1, "t0": 0.3], favourites: favourites) }
        #expect(opener([]) == "t2")
        #expect(opener(["t0", "t1"]) == "t0", "the best of the favourites")
        #expect(opener(["c1"]) == "c1", "also from the camera roll")
        #expect(opener(["c1", "t1"]) == "t1", "a trip still comes first")
        #expect(opener(["tall"]) == "t2", "an upright one does not fit")
        #expect(opener(["t1"], aside: ["t1"]) == "t2", "one that is left out opens nothing")
    }
}
