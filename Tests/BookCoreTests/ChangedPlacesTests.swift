@testable import BookCore
import Foundation
import Testing

private func photo(_ id: String, day: Double) -> Photo { Photo(id: id, width: 4000, height: 3000, date: Date(timeIntervalSince1970: 1_751_400_000 + day * 86_400)) }

/// A July of three double pages, two photos on each page, one day apart; the first page has a title.
private func july() -> YearBook {
    var book = MonthBook(year: 2025, month: 7)
    book.pages = (0..<6).map { page in
        var new = Page(title: page == 0 ? "Lake" : "", photos: [photo("\(2 * page)", day: Double(2 * page)), photo("\(2 * page + 1)", day: Double(2 * page + 1))])
        new.template = LayoutTemplate.all(for: 2)[0].id
        new.fitAtOnce()
        return new
    }
    book.aside = [photo("spare", day: 9.1)]
    var year = YearBook(cover: Cover(year: 2025))
    year.put(book)
    return year
}

@Suite struct WhereTheBookChanged {
    /// Both ways: what an undo and what a redo has to show.
    private func places(_ change: (inout YearBook) -> Void) -> (back: [UUID], again: [UUID], spreads: [UUID], old: YearBook, new: YearBook) {
        let old = july()
        var new = old
        change(&new)
        return (old.changedPlaces(since: new).spreads, new.changedPlaces(since: old).spreads, old.spreads.map(\.id), old, new)
    }

    @Test func thePagesThatLookDifferentInOrder() {
        let moved = places { $0.drop(photo("11", day: 11), on: .add($0.pages[0].id)) }
        #expect(moved.back == [moved.spreads[1], moved.spreads[3]] && moved.again == moved.back)
        let titled = places { year in let id = year.pages[3].id; year.edit(monthOf: id) { _ = $0.setText(id, title: "Sea") } }
        #expect(titled.back == [titled.spreads[2]])
        #expect(titled.old.changedPlaces(since: titled.old) == ([], []))
    }

    @Test func pagesInAnotherOrderAndPagesThatCameOrWent() {
        let turned = places { $0.moveSpread($0.pages[2].id, to: $0.pages[4].id) }
        #expect(turned.back == [turned.spreads[2], turned.spreads[3]], "the first one stays where it was")
        let added = places { year in let id = year.pages[5].id; year.edit(monthOf: id) { _ = $0.addPage(after: id) } }
        #expect(added.again == [added.new.spreads[4].id] && added.back == [added.spreads[3]], "where the new last pages were, the last ones are now")
        let removed = places { year in let id = year.pages[2].id; year.edit(monthOf: id) { $0.deletePage(id) } }
        #expect(removed.back == [removed.spreads[2]] && removed.again.first == removed.new.spreads[2].id)
    }

    @Test func theEmptyPageAtTheEndCountsOnceSomethingWasOnIt() {
        var odd = july()
        let last = odd.pages[5].id
        odd.edit(monthOf: last) { $0.deletePage(last) }
        var new = odd
        let id = odd.pages[5].id
        new.drop(photo("late", day: 12), on: .add(id))
        #expect(odd.changedPlaces(since: new).spreads == [odd.spreads[3].id] && new.changedPlaces(since: odd).spreads == [new.spreads[3].id])
    }

    @Test func theCoverComesLastAndOnlyForWhatShowsOnIt() {
        let both = places { $0.cover.title = "Our Year"; $0.drop(photo("11", day: 11), on: .loose(7)) }
        #expect(both.back == [both.spreads[3], both.spreads[0]])
        let cover = places { $0.cover.title = "Our Year" }
        #expect(cover.back == [cover.spreads[0]])
        #expect(places { $0.setPageNumbers(true) }.back.isEmpty, "they are on every page")
        #expect(places { $0.choose(.saal28x19) }.back.count == 4, "all pages and the cover have another shape")
    }

    @Test func whatShowsOnNoPageNamesItsMonth() {
        let old = july()
        var new = old
        new.drop(photo("late", day: 3), on: .loose(7))
        #expect(old.changedPlaces(since: new) == ([], [7]))
        // The first pages of a month, undone. The cover took its photo from them.
        let none = YearBook(cover: Cover(year: 2025)), gone = none.changedPlaces(since: old)
        #expect(gone.months == [7] && gone.spreads == [none.spreads[0].id])
    }
}

@Suite struct PagesWherePhotosJoin {
    @Test func aMonthWithoutPagesGetsOneThatLooksLikeItsNeighbour() throws {
        var year = july()
        year.setLook(.night, on: .month(7))
        let new = year.addPage(in: 9), id = try #require(new), page = try #require(year.page(id))
        #expect(year.month(9)?.pages.map(\.id) == [id] && page.placed.isEmpty && page.look == .night)
        #expect(year.pageToJoin(for: photo("x", day: 70), in: 8) == nil)
        year.choose(.saal28x19)
        let lower = year.addPage(in: 8), low = try #require(lower)
        #expect(year.page(low)?.height == year.pageHeight)
        let broken = YearBook(cover: Cover(year: 2025), unreadable: [.month(3)])
        var still = broken
        let none = still.addPage(in: 3)
        #expect(none == nil && still == broken)
    }

    @Test func aPhotoJoinsThePagesOfItsDay() throws {
        var year = july()
        // Taken on the tenth day, like those of the third double page. Of equal pages the first one.
        #expect(year.pageToJoin(for: photo("spare", day: 9.1), in: 7) == year.pages[4].id)
        year.drop(photo("spare", day: 9.1), on: .add(year.pages[4].id))
        #expect(year.pageToJoin(for: photo("y", day: 9.2), in: 7) == year.pages[5].id, "the one with fewer photos")
        #expect(year.pageToJoin(for: photo("z", day: 0.2), in: 7) == year.pages[1].id, "rather the one without a title")
        // Under a photo across both pages nothing could be seen.
        year.layAcross("8", of: year.pages[4].id)
        #expect(year.pageToJoin(for: photo("y", day: 9.2), in: 7) == year.pages[2].id)
    }
}
