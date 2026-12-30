import CoreGraphics
import Foundation
import Testing
@testable import BookCore

private func faces(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> PhotoSubject { PhotoSubject(x: x, y: y, width: width, height: height, hasFaces: true) }
private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.001 }

/// Crops that keep what matters in the photo. No photo is looked at here: the boxes are made up.
@Suite struct Subjects {
    let square = Slot(x: 50, y: 50, width: 100, height: 100)

    /// Where the box lies on the page.
    func box(_ subject: PhotoSubject, in slot: Slot, _ aspect: Double, _ focus: Focus) -> Slot {
        let whole = slot.covered(byAspect: aspect, focus: focus)
        return Slot(x: whole.x + subject.x * whole.width, y: whole.y + subject.y * whole.height, width: subject.width * whole.width, height: subject.height * whole.height)
    }

    // MARK: The crop

    @Test func aWidePhotoInATallPlaceShowsItsSubject() {
        // 150 high and 300 wide in a place 75 wide.
        let slot = Slot(x: 10, y: 20, width: 75, height: 150), subject = faces(0.6, 0.3, 0.1, 0.2), focus = slot.focus(on: subject, aspect: 2), seen = box(subject, in: slot, 2, focus)
        #expect(near(seen.x + seen.width / 2, 10 + 37.5), "in the middle, there is room on both sides")
        #expect(focus.y == 0.5 && focus.zoom == 1)
    }

    @Test func aTallPhotoInAWidePlaceShowsItsSubject() {
        let slot = Slot(x: 10, y: 20, width: 150, height: 75), subject = faces(0.4, 0.3, 0.2, 0.1), focus = slot.focus(on: subject, aspect: 0.5), seen = box(subject, in: slot, 0.5, focus)
        #expect(near(seen.y + seen.height / 2, 20 + 37.5))
        #expect(focus.x == 0.5 && focus.zoom == 1)
    }

    @Test func atTheEdgeOfThePhotoItIsAsNearToTheMiddleAsItGets() {
        #expect(square.focus(on: faces(0, 0.4, 0.1, 0.2), aspect: 3) == Focus(x: 0, y: 0.5))
        #expect(square.focus(on: faces(0.9, 0.4, 0.1, 0.2), aspect: 3) == Focus(x: 1, y: 0.5))
        #expect(square.focus(on: faces(0.4, 0, 0.2, 0.1), aspect: 1 / 3) == Focus(x: 0.5, y: 0))
        for x in stride(from: 0.0, through: 0.8, by: 0.1) {
            let subject = faces(x, 0.4, 0.2, 0.2), seen = box(subject, in: square, 3, square.focus(on: subject, aspect: 3))
            #expect(seen.x > 49.9 && seen.x + seen.width < 150.1, "\(x): all of it can be seen")
        }
    }

    @Test func oneLargerThanThePlaceShowsItsMiddle() {
        let subject = faces(0.3, 0.1, 0.6, 0.8), seen = box(subject, in: square, 3, square.focus(on: subject, aspect: 3))
        #expect(seen.width > 100 && near(seen.x + seen.width / 2, 100))
    }

    @Test func withoutASubjectItIsTheMiddle() {
        #expect(square.focus(on: nil, aspect: 3) == .middle && Slot.none.focus(on: faces(0, 0, 0.1, 0.1), aspect: 3) == .middle)
        #expect(Placed(photo: photo("a"), slot: square).shown == nil)
    }

    @Test func whatAHandChoseStays() {
        var placed = Placed(photo: photo("a", w: 3000, h: 1000), slot: square)
        placed.subject = faces(0, 0.4, 0.1, 0.2)
        #expect(placed.shown == Focus(x: 0, y: 0.5))
        placed.focus = Focus(x: 0.7, y: 0.5)
        #expect(placed.shown == Focus(x: 0.7, y: 0.5))
        placed.focus = .middle
        #expect(placed.shown == .middle, "the middle can be a choice too")
    }

    // MARK: The box

    @Test func itIsAroundTheFacesButNotTheStrangersBehindThem() throws {
        let two = try #require(PhotoSubject(faces: [CGRect(x: 0.2, y: 0.3, width: 0.1, height: 0.2), CGRect(x: 0.5, y: 0.4, width: 0.1, height: 0.2), CGRect(x: 0.9, y: 0.1, width: 0.02, height: 0.03)],
                                            salient: [CGRect(x: 0, y: 0, width: 1, height: 1)]))
        #expect(two == faces(0.2, 0.3, 0.4, 0.3))
        #expect(PhotoSubject(faces: [], salient: [CGRect(x: 0.5, y: 0.5, width: 0.7, height: 0.2)]) == PhotoSubject(x: 0.5, y: 0.5, width: 0.5, height: 0.2, hasFaces: false), "never past the photo")
        #expect(PhotoSubject(faces: [], salient: []) == nil)
    }

    // MARK: In the book

    /// Two pages with a ready-made layout, one photo in the tray, the cover with the first photo.
    func book() -> YearBook {
        var month = MonthBook(year: 2025, month: 7)
        month.pages = [["a", "b"], ["c", "d"]].map { ids in Page(photos: ids.map { photo($0) }).arranged(LayoutTemplate.all(for: 2)[0]) }
        month.aside = [photo("loose")]
        return YearBook(cover: Cover(year: 2025, months: [month]), months: [month])
    }
    /// As `BookModel.edit` does it.
    func edited(_ old: YearBook, _ known: [String: PhotoSubject], _ change: (inout YearBook) -> Void) -> YearBook {
        var new = old
        change(&new)
        var found: [YearBook.Seat: PhotoSubject] = [:]
        for seat in new.unseen(since: old) { found[seat] = known[seat.photo.id] ?? old.subject(of: seat.photo.id) }
        new.see(found)
        return new
    }

    @Test func onlyPhotosThatGetAnotherPlaceAreLookedAt() throws {
        let old = book(), page = old.months[0].pages[0], loose = photo("loose")
        var year = old
        #expect(year.unseen(since: old).isEmpty)
        year.edit(monthOf: page.id) { $0.setText(page.id, title: "Lake") }
        year.cover.title = "Our year"
        #expect(year.unseen(since: old).isEmpty, "words are no reason to crop a photo of an old book in another way")
        year = old; year.drop(loose, on: .replace("c"))
        #expect(year.unseen(since: old) == [.page(loose)])
        year = old; year.cover.setPhoto(loose, on: .back)
        #expect(year.unseen(since: old) == [.cover(.back, loose)])
        year = old; year.put(page.arranged(LayoutTemplate.all(for: 2)[1]))
        #expect(year.unseen(since: old) == [.page(photo("a")), .page(photo("b"))])
        year = old; year.edit(monthOf: page.id) { $0.setFocus("a", Focus(x: 0, y: 0.5)) }
        #expect(year.unseen(since: old) == [.page(photo("a"))], "for the print check")
    }

    @Test func onlyCroppedPhotosAreLookedAt() async throws {
        // As a fill does it: automatic pages, and the cover.
        var month = MonthBook(year: 2025, month: 7)
        for ids in [["a", "b", "c"], ["d"]] { month.pages.append(try await PrintChecks.arranged(Page(photos: ids.map { photo($0) }))) }
        let old = YearBook(cover: Cover(year: 2025))
        var year = old
        year.put(month)
        #expect(year.unseen(since: old) == [.cover(.front, photo("a"))])
        #expect(year.cropped(year.unseen(since: old)) == [.cover(.front, photo("a"))])
        // A ready-made layout crops some of them, once it is there.
        let filled = year, id = month.pages[0].id
        year.edit(monthOf: id) { $0.setLayout(id, template: LayoutTemplate.all(for: 3)[0].id, border: .thin) }
        for i in year.months[0].pages[0].placed.indices { year.months[0].pages[0].placed[i].slot = .none }
        let seats = year.unseen(since: filled)
        #expect(seats == Set(["a", "b", "c"].map { .page(photo($0)) }) && year.cropped(seats).isEmpty, "nobody knows yet")
        year.edit(monthOf: id) { $0.pages[0].fitAtOnce() }
        #expect(year.cropped(seats) == Set(try #require(year.page(id)).placed.filter(\.isCropped).map { .page($0.photo) }) && !year.cropped(seats).isEmpty)
        year.see([.page(photo("a")): faces(0.1, 0.1, 0.1, 0.1)])
        #expect(!year.cropped(seats).contains(.page(photo("a"))) && year.cropped([.page(photo("d")), .page(photo("nowhere"))]).isEmpty)
    }

    @Test func undoingSomethingElseKeepsWhatWasFoundMeanwhile() {
        let before = book(), id = before.months[0].pages[0].id, known = faces(0.1, 0.1, 0.1, 0.1)
        // Found between a change of words and its undo.
        var now = before
        now.edit(monthOf: id) { $0.setText(id, text: "By the lake") }
        now.see([.page(photo("a")): known, .cover(.front, photo("a")): known])
        var undone = before
        undone.keepSubjects(of: now)
        #expect(undone.subject(of: "a") == known && undone.cover.front?.subject == known && undone.months[0].pages[0].text.isEmpty)
        // Cropped anew by the very step that is undone: the old crop comes back.
        now = before
        now.put(before.months[0].pages[0].arranged(LayoutTemplate.all(for: 2)[1])); now.cover.design = .framed
        now.see([.page(photo("a")): known, .cover(.front, photo("a")): known])
        undone = before
        undone.keepSubjects(of: now)
        #expect(undone == before)
    }

    @Test func whatIsFoundOutAboutAPhotoMakesNoOtherBookOfIt() {
        let before = book(), id = before.months[0].pages[0].id
        var now = before
        now.see([.page(photo("a")): faces(0.1, 0.1, 0.1, 0.1), .cover(.front, photo("a")): faces(0.1, 0.1, 0.1, 0.1)])
        #expect(now != before && now.isLike(before) && before.isLike(before))
        #expect(!before.isLike(now), "a subject that got lost is a difference")
        now.edit(monthOf: id) { $0.setText(id, text: "By the lake") }
        #expect(!now.isLike(before))
        var other = before
        other.drop(photo("loose"), on: .replace("c"))
        #expect(!other.isLike(before))
    }

    @Test func theSubjectStaysWithThePhoto() throws {
        let known = ["loose": faces(0.1, 0.2, 0.1, 0.1)], first = book()
        var year = edited(first, known) { $0.drop(photo("loose"), on: .replace("c")) }
        #expect(year.subject(of: "loose") == known["loose"] && year.subject(of: "a") == nil)
        #expect(year.see([.page(photo("loose")): faces(0, 0, 1, 1)]).isEmpty, "what is known is not changed")
        year.drop(photo("loose"), on: .swap("a"))
        #expect(year.page(of: "loose")?.id == first.months[0].pages[0].id && year.subject(of: "loose") == known["loose"])
        year.drop(photo("loose"), on: .add(year.months[0].pages[1].id))
        #expect(year.page(of: "loose")?.placed.first { $0.id == "loose" }?.subject == known["loose"])
        // A tool that puts back a page from before the photo was looked at.
        let page = try #require(year.page(of: "loose"))
        var older = page
        for i in older.placed.indices { older.placed[i].subject = nil }
        #expect(edited(year, [:]) { $0.put(older) } == year)
        // The cover knows it from the page.
        year = edited(year, [:]) { $0.cover.setPhoto(photo("loose"), on: .front) }
        #expect(year.cover.front?.subject == known["loose"] && year.cover.placed(.front, on: year.sheet)?.shown?.zoom == 1)
    }

    @Test func aCoverNobodyChangedStillFollowsTheFirstPage() {
        let known = Dictionary(uniqueKeysWithValues: ["a", "b", "c", "d", "x"].map { ($0, faces(0.1, 0.1, 0.1, 0.1)) }), old = YearBook(cover: Cover(year: 2025))
        let year = edited(old, known) { $0.put(book().months[0]) }
        #expect(year.cover.front?.photo.id == "a" && year.cover.front?.subject == known["a"])
        var month = MonthBook(year: 2025, month: 7)
        month.pages = [Page(photos: [photo("x")])]
        let next = edited(year, known) { $0.put(month) }
        #expect(next.cover.front?.photo.id == "x" && next.cover.front?.subject == known["x"])
    }

    @Test func itIsSavedAndBooksFromBeforeStayAsTheyAre() throws {
        let old = book(), coder = JSONEncoder()
        coder.outputFormatting = .sortedKeys
        for data in [try coder.encode(old.months[0]), try coder.encode(old.cover)] { #expect(!String(decoding: data, as: UTF8.self).contains("subject")) }
        // As the app saved it before.
        let month = Data("""
        {"aside":[],"month":7,"pages":[{"border":"thin","id":"CE9E8D4E-782A-45B5-8F74-5B711C3959A9","placed":[{"focus":{"x":0.25,"y":1},"photo":{"date":773053740,"height":3000,"id":"a","width":4000},"slot":{"height":250,"width":123,"x":10,"y":10}},{"photo":{"date":773053740,"height":3000,"id":"b","width":4000},"slot":{"height":250,"width":123,"x":137,"y":10}}],"style":"normal","text":"","title":""}],"year":2025}
        """.utf8), cover = Data("""
        {"design":"full","front":{"photo":{"date":773053740,"height":3000,"id":"a","width":4000}},"look":"white","spine":"2025","subtitle":"","text":"","title":"2025","year":2025}
        """.utf8)
        let opened = try JSONDecoder().decode(MonthBook.self, from: month), front = try JSONDecoder().decode(Cover.self, from: cover)
        #expect(opened.pages[0].placed.map(\.shown) == [Focus(x: 0.25, y: 1), nil], "cropped as before")
        #expect(try coder.encode(opened) == month && coder.encode(front) == cover)
        // And with subjects.
        var year = old
        year.see([.page(photo("a")): faces(0.1234567, 0.2, 0.3, 0.4), .cover(.front, photo("a")): faces(0.1, 0.2, 0.3, 0.4)])
        #expect(try JSONDecoder().decode(MonthBook.self, from: coder.encode(year.months[0])) == year.months[0])
        #expect(try JSONDecoder().decode(Cover.self, from: coder.encode(year.cover)) == year.cover)
        #expect(year.months[0].pages[0].placed[0].subject?.x == 0.1235)
    }

    // MARK: The print check

    /// The first page of a good book: one photo in a place of its own, twice as high as it is wide.
    func printed(_ subject: PhotoSubject, _ focus: Focus?, slot: Slot = Slot(x: 85, y: 40, width: 100, height: 200)) async throws -> (year: YearBook, page: UUID) {
        var year = try await PrintChecks.book(), page = Page(photos: [photo("one")])
        page = page.arranged(LayoutTemplate.plain(for: 1)[0])
        page.placed[0].slot = slot; page.placed[0].subject = subject; page.placed[0].focus = focus
        year.months[0].pages[4] = page
        return (year, page.id)
    }
    func kinds(_ year: YearBook, known: [String: Photo] = [:]) -> [PrintProblem.Kind] { PrintCheck.problems(in: year, known: known).map(\.kind) }

    @Test func aFaceThatIsCutIsFoundAndShown() async throws {
        let left = faces(0.05, 0.3, 0.1, 0.2)
        let first = try await printed(left, nil), noFace = try await printed(PhotoSubject(x: 0.05, y: 0.3, width: 0.1, height: 0.2, hasFaces: false), .middle)
        #expect(kinds(first.year).isEmpty, "the first crop shows it")
        #expect(kinds(noFace.year).isEmpty, "it is about faces")
        for focus in [Focus.middle, Focus(x: 1, y: 0, zoom: 1.6)] {
            let (year, page) = try await printed(left, focus), problem = try #require(PrintCheck.problems(in: year).first)
            #expect(kinds(year) == [.cutFace("one", page: page)] && !problem.isMustFix && problem.photo?.id == "one" && problem.month == 3 && problem.page == 5)
            let done = try #require(year.fixing(problem)), placed = try #require(done.year.page(page)?.placed.first)
            #expect(done.fix == .showFace && done.pages.isEmpty)
            #expect(kinds(done.year).isEmpty)
            #expect(placed.focus?.zoom == focus.zoom && placed.slot == year.page(page)?.placed[0].slot)
        }
        let (year, _) = try await printed(left, .middle)
        #expect(kinds(year, known: ["one": photo("one", w: 3000, h: 3000)]).isEmpty, "cropped in Apple Photos since: nobody knows where the face is now")
    }

    @Test func zoomedInTooFarItIsShownWithLessZoom() async throws {
        // 200 high and 267 wide; the faces are 80 wide, and 160 at twice the size.
        let (year, page) = try await printed(faces(0.35, 0.4, 0.3, 0.2), Focus(x: 0.5, y: 0.5, zoom: 2)), problem = try #require(PrintCheck.problems(in: year).first)
        let done = try #require(year.fixing(problem)), zoom = try #require(done.year.page(page)?.placed[0].focus?.zoom)
        #expect(kinds(done.year).isEmpty && zoom > 1.1 && zoom < 1.3)
    }

    @Test func aFaceInTheBleedIsFound() async throws {
        // The place goes 3 mm over the left edge of the paper.
        let slot = Slot(x: -3, y: 40, width: 100, height: 200), (year, page) = try await printed(faces(0.3, 0.3, 0.1, 0.2), Focus(x: 0.47, y: 0.5), slot: slot)
        let seen = try #require(year.page(page)?.placed.first), at = box(faces(0.3, 0.3, 0.1, 0.2), in: slot, 4.0 / 3, try #require(seen.focus))
        #expect(at.x > -3 && at.x < -0.5, "inside its place, but not on the paper")
        #expect(kinds(year) == [.cutFace("one", page: page)])
        let done = try #require(year.fixing(PrintCheck.problems(in: year)[0]))
        #expect(kinds(done.year).isEmpty)
    }

    @Test func facesWithoutRoomAreOnlyForThePersonToSolve() async throws {
        let (year, page) = try await printed(faces(0.1, 0.3, 0.8, 0.2), nil)
        #expect(kinds(year) == [.cutFace("one", page: page)] && year.fixing(PrintCheck.problems(in: year)[0]) == nil)
    }

    @Test func aFaceOnTheCoverIsCheckedToo() async throws {
        var year = try await PrintChecks.book()
        year.cover.setPhoto(photo("back"), on: .back)
        year.cover.see(faces(0.02, 0.3, 0.1, 0.2), on: .back)
        #expect(kinds(year).isEmpty)
        year.cover.back?.focus = Focus(x: 1, y: 0.5)
        #expect(kinds(year) == [.cutCoverFace(.back)])
        let done = try #require(year.fixing(PrintCheck.problems(in: year)[0]))
        #expect(done.fix == .showFace && kinds(done.year).isEmpty && done.year.cover.back?.focus?.x == 0)
    }
}
