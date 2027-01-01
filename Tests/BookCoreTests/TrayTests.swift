import Foundation
import Testing
@testable import BookCore

/// July with four pages: a and b, c, nothing, d. "a" has a caption and a chosen part.
private func book() -> YearBook {
    var month = MonthBook(year: 2025, month: 7)
    month.pages = [["a", "b"], ["c"], [], ["d"]].map { ids in
        var page = Page(photos: ids.map { photo($0) })
        page.fitAtOnce()
        return page
    }
    month.pages[0].placed[0].caption = "Lunch"; month.pages[0].placed[0].focus = part
    month.aside = [photo("loose")]
    return YearBook(cover: Cover(year: 2025, months: [month]), months: [month])
}
private let part = Focus(x: 0.2, y: 0.5, zoom: 2)
private func everyPhoto(_ year: YearBook) -> [String] { year.months.flatMap { $0.pages.flatMap(ids) + $0.aside.map(\.id) }.sorted() }

@Suite struct TheTray {
    private func placed(_ id: String, _ year: YearBook) -> Placed? { year.page(of: id)?.placed.first { $0.id == id } }

    /// Each way off a page, and each way back.
    @Test func aCaptionWaitsWithItsPhoto() {
        let start = book(), pages = start.pages.map(\.id)
        let off: [(String, (inout YearBook) -> Void)] = [
            ("taken off", { $0.drop(photo("a"), on: .loose(7)) }),
            ("to another month", { $0.drop(photo("a"), on: .loose(3)) }),
            ("replaced", { $0.drop(photo("loose"), on: .replace("a")) }),
            ("another one lies across", { $0.layAcross("b", of: pages[0]) }),
            ("its page is removed", { $0.edit(monthOf: pages[0]) { $0.deletePage(pages[0]) } }),
            ("its double page is removed", { $0.edit(monthOf: pages[0]) { $0.deleteSpread(pages[1]) } }),
            ("removed from the month", { $0.edit(month: 7) { _ = $0.remove("a") } }),
            ("the pages are made again", { year in var new = MonthBook(year: 2025, month: 7); new.pages = [Page(photos: [photo("b"), photo("c"), photo("d")])]; year.put(new) }),
        ]
        for (what, leave) in off {
            var year = start
            leave(&year)
            #expect(year.page(of: "a") == nil && everyPhoto(year) == everyPhoto(start), "\(what)")
            let there = year, last = year.pages.last!.id, other = year.pages.flatMap(\.placed)[0].id
            let back: [(inout YearBook) -> Void] = [{ $0.drop(photo("a"), on: .add(last)) }, { $0.drop(photo("a"), on: .replace(other)) },
                                                    { $0.drop(photo("a"), on: .loose(9)); $0.drop(photo("a"), on: .add(last)) },
                                                    { let count = $0.page(last)!.placed.count + 1; $0.setCount(count, on: last, from: [photo("a")]) }]
            for (i, put) in back.enumerated() {
                year = there
                put(&year)
                #expect(placed("a", year)?.caption == "Lunch" && placed("a", year)?.focus == part, "\(what), back by way \(i)")
                #expect(everyPhoto(year) == everyPhoto(start) && year.months.allSatisfy { $0.kept?["a"] == nil }, "\(what): never in two places, nor its words")
            }
        }
    }
    @Test func theSmallestTakesItsCaptionAlong() {
        var year = book()
        year.edit(month: 7) { $0.pages[0].placed[1].slot = Slot(x: 0, y: 0, width: 200, height: 150); $0.pages[0].placed[0].slot = Slot(x: 0, y: 0, width: 20, height: 15) }
        year.setCount(1, on: year.pages[0].id, from: [])
        #expect(year.months[0].aside.map(\.id) == ["loose", "a"] && year.months[0].kept == ["a": .init(caption: "Lunch", focus: part)])
    }
    @Test func whatLeavesTheTrayLeavesNoWordsThere() {
        var year = book()
        year.drop(photo("a"), on: .loose(7))
        #expect(year.months[0].kept?.count == 1)
        year.move(["a": "moved/a"])
        #expect(year.months[0].kept?["moved/a"]?.caption == "Lunch" && year.months[0].kept?.count == 1, "it follows a photo that was moved in its folder")
        year.reshape(["moved/a": photo("moved/a", w: 3000, h: 3000)])
        #expect(year.months[0].kept == ["moved/a": .init(caption: "Lunch", focus: nil)], "the part was one of the old picture")
        year.edit(month: 7) { $0.aside.removeAll { $0.id == "moved/a" } }
        #expect(year.months[0].kept == nil)
    }

    @Test func booksFromBeforeOpenAndSaveUnchanged() throws {
        let coder = JSONEncoder()
        coder.outputFormatting = .sortedKeys
        let old = Data("""
        {"aside":[{"date":773053740,"height":3000,"id":"b","width":4000}],"month":7,"pages":[{"border":"thin","id":"CE9E8D4E-782A-45B5-8F74-5B711C3959A9","placed":[{"caption":"Lunch","photo":{"date":773053740,"height":3000,"id":"a","width":4000},"slot":{"height":187.5,"width":250,"x":10,"y":41.25}}],"style":"normal","text":"","title":""}],"year":2025}
        """.utf8)
        var opened = try JSONDecoder().decode(MonthBook.self, from: old)
        let again = try coder.encode(opened)
        #expect(opened.kept == nil && String(decoding: again, as: UTF8.self) == String(decoding: old, as: UTF8.self))
        opened.remove("a")
        let saved = try JSONDecoder().decode(MonthBook.self, from: coder.encode(opened))
        #expect(saved == opened && saved.kept?["a"]?.caption == "Lunch")
    }
}

@Suite struct PagesByHand {
    @Test func aMonthBeginsWithOneEmptyPage() throws {
        var year = book()
        year.edit(month: 7) { $0.setLook(.night); $0.pages[0].border = .wide; $0.pages[1].border = .wide; $0.pages[3].border = .wide }
        let waiting = [photo("m1"), photo("m2"), photo("a")], before = everyPhoto(year)
        let begun = year.begin(month: 9, with: waiting), page = try #require(begun), september = try #require(year.month(9))
        #expect(september.pages.map(\.id) == [page] && september.pages[0].placed.isEmpty && september.pages[0].look == .night && september.pages[0].border == .wide, "it looks like the others")
        #expect(september.aside.map(\.id) == ["m1", "m2"] && everyPhoto(year) == (before + ["m1", "m2"]).sorted(), "a photo of another page stays there")
        let again = year.begin(month: 9, with: []), full = year.begin(month: 7, with: [])
        #expect(again == nil && full == nil, "only where there is none")
    }
    @Test func aDoublePageLeavesTheOthersAsTheyFaceEachOther() throws {
        let start = book(), p = start.pages.map(\.id)
        for beside in [p[0], p[1]] {
            var year = start
            let added: UUID? = year.edit(monthOf: beside) { $0.addSpread(after: beside) } ?? nil, new = try #require(added)
            #expect(year.pages.count == 6 && [0, 1, 4, 5].map { year.pages[$0].id } == p && year.pages[2].id == new && year.pages[2...3].allSatisfy(\.placed.isEmpty))
            year.edit(monthOf: new) { $0.deleteSpread(new) }
            #expect(year == start)
        }
        var year = start
        year.edit(monthOf: p[3]) { $0.deletePage(p[3]); $0.addSpread(after: p[2]) }
        #expect(year.months[0].pages.count == 6 && year.spreads.last?.left?.placed.isEmpty == true, "also after the page that only fills up a month")
    }
    @Test func aDoublePageGoesWithItsPhotosToTheTray() {
        var year = book()
        let p = year.pages.map(\.id), before = everyPhoto(year)
        year.edit(monthOf: p[1]) { $0.deleteSpread(p[1]) }
        #expect(year.pages.map(\.id) == [p[2], p[3]] && everyPhoto(year) == before && year.months[0].aside.map(\.id) == ["loose", "a", "b", "c"])
        year.edit(monthOf: p[3]) { $0.deletePage(p[3]) }
        let filler = year.pages[1].id
        year.edit(monthOf: filler) { $0.deleteSpread(filler) }
        #expect(year.pages.isEmpty && everyPhoto(year) == before)
    }
}
