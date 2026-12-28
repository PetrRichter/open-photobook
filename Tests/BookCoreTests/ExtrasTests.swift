import BookCore
import Testing

@Suite struct ExtrasTests {
    private let locked = Extras(isUnlocked: false), unlocked = Extras(isUnlocked: true)
    private func year(_ look: Look?) -> YearBook {
        var month = MonthBook(year: 2025, month: 7), page = Page(photos: [])
        page.look = look; month.pages = [page]
        return YearBook(cover: Cover(year: 2025, months: []), months: [month])
    }

    @Test func theFirstBookIsFree() {
        #expect(locked.allowsBook(beside: 0) && !locked.allowsBook(beside: 1) && !locked.allowsBook(beside: 4), "also with more books brought in from elsewhere")
        #expect(unlocked.allowsBook(beside: 40))
    }
    @Test(arguments: Look.allCases) func onlyWhiteIsFree(look: Look) {
        #expect(locked.allows(look, in: year(nil)) == (look == .white) && unlocked.allows(look, in: year(nil)))
    }
    @Test func aBookKeepsTheLooksItHas() {
        #expect(locked.allows(.warm, in: year(.warm)) && !locked.allows(.sky, in: year(.warm)))
        var covered = year(nil); covered.cover.look = .night
        #expect(locked.allows(.night, in: covered))
    }
}
