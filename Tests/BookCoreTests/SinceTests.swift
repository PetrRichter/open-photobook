import CoreGraphics
import Foundation
import Testing
@testable import BookCore

/// Photos that were changed or moved since their pages were made.
@Suite struct Since {
    private func photo(_ id: String, _ width: Int = 400, _ height: Int = 300) -> Photo { Photo(id: id, width: width, height: height, date: Date(timeIntervalSince1970: 1_750_000_000)) }

    private func book() -> YearBook {
        var month = MonthBook(year: 2025, month: 7), free = Page(photos: [photo("a"), photo("b")]), chosen = Page(photos: [photo("c"), photo("d")])
        free.fitAtOnce()
        chosen.template = LayoutTemplate.all(for: 2)[0].id
        chosen.fitAtOnce()
        chosen.placed[0].focus = Focus(x: 0.1, y: 0.2, zoom: 2); chosen.placed[1].focus = Focus(x: 0.3, y: 0.4)
        month.pages = [free, chosen]; month.aside = [photo("e")]
        return YearBook(cover: Cover(year: 2025, months: [month]), months: [month])
    }

    @Test func aNewShapeTakesTheOldCropAway() {
        var year = book()
        let old = year
        #expect(year.held.map(\.id) == ["a", "b", "c", "d", "e"])
        #expect(year.reshape(["a": photo("a", 200, 150), "b": photo("b", 401, 300), "x": photo("x", 1, 2)]).isEmpty && year == old, "as it was, or nearly")
        let waiting = year.reshape(["a": photo("a", 300, 400), "c": photo("c", 300, 400), "e": photo("e", 100, 100)])
        let pages = year.months[0].pages
        #expect(waiting == [pages[0].id] && pages[0].needsLayout && !pages[1].needsLayout)
        #expect(pages[0].placed[0].photo.aspect == 0.75 && year.cover.front?.photo.aspect == 0.75 && year.months[0].aside[0].aspect == 1)
        #expect(pages[1].placed[0].focus == nil && pages[1].placed[0].slot == old.months[0].pages[1].placed[0].slot && pages[1].placed[1] == old.months[0].pages[1].placed[1])
    }

    /// The old places would nearly do for it, but not without cutting something off.
    @Test func aLittleOtherShapeAlsoGetsAPageOfItsOwn() {
        var year = book()
        #expect(year.reshape(["a": photo("a", 412, 300)]).count == 1)
    }

    @Test func movedPhotosAreTheSameForUndoToo() {
        var year = book(), history = YearHistory()
        year.own = OwnBook(number: 12_345, name: "Italy", chapters: [OwnBook.Chapter(name: "Rome", album: "Rome"), OwnBook.Chapter(name: "All", album: nil)])
        year.months[0].pages[0].across = "a"
        let old = year
        year.cover.title = "New"; year.months[0].pages[1].title = "Lake"
        history.record(old, year)
        let new = ["a": "In/a", "c": "In/c", "e": "In/e"]
        year.move(new, albums: ["Rome": "In/Rome"]); history.move(new, albums: ["Rome": "In/Rome"])
        #expect(year.held.map(\.id) == ["In/a", "b", "In/c", "d", "In/e"] && year.cover.front?.photo.id == "In/a" && year.months[0].pages[0].across == "In/a")
        #expect(year.own?.chapters.map(\.album) == ["In/Rome", nil] && year.months[0].pages[1].placed[0].focus == old.months[0].pages[1].placed[0].focus)
        history.undo(&year)
        #expect(year.cover.title == "2025" && year.held.map(\.id) == ["In/a", "b", "In/c", "d", "In/e"] && year.own?.chapters[0].album == "In/Rome")
    }

    @Test func aPictureSaysWhenItsPhotoWasTurned() {
        let wide = photo("a", 4000, 3000)
        #expect(wide.aspect(in: 1600, 1200) == wide.aspect && wide.aspect(in: 300, 400) == 0.75)
        #expect(photo("p", 10_000, 900).aspect(in: 64, 6) == photo("p", 10_000, 900).aspect, "a small picture is only rounded")
    }

    /// It covers the same place with its own shape, so it needs more pixels than the photo had when the page was made.
    @Test func aTurnedPhotoIsPrintedWithAllItsPixels() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var page = Page(photos: [photo("a", 4000, 3000)]), asked: [Int] = []
        page.placed[0].slot = Slot(x: 20, y: 20, width: 200, height: 150)
        try await writePDF([page], to: url) { _, pixels in asked.append(pixels); return solid(300, 400, red: 1) }
        #expect(asked == [2363, 3150])
        asked = []
        try await writePDF([page], to: url) { _, pixels in asked.append(pixels); return solid(400, 300, red: 1) }
        #expect(asked == [2363])
    }
}
