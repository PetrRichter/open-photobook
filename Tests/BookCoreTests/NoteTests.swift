import AppKit
import Foundation
import PDFKit
import Testing
@testable import BookCore

@Suite struct Notes {
    private func page(_ photos: Int = 3) -> Page {
        var page = Page(title: "Lake", photos: (0..<photos).map { photo("\($0)") })
        page.template = photos == 0 ? nil : LayoutTemplate.all(for: photos)[0].id
        page.fitAtOnce()
        return page
    }
    private func corners(_ note: Note.Drawn) -> [Note.Point] { [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)].map { note.onPage(x: $0.0 * note.box.width / 2, y: $0.1 * note.box.height / 2) } }

    @Test func oldBooksStayAsTheyAreAndNewOnesComeBack() throws {
        // A page as it was saved before there were notes.
        let old = #"{"arrangement":{"area":{"height":250,"width":250,"x":10,"y":10},"count":0},"border":"thin","id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","placed":[],"style":"normal","text":"","title":"Lake"}"#
        let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
        var page = try JSONDecoder().decode(Page.self, from: Data(old.utf8))
        #expect(page.notes == nil)
        #expect(String(decoding: try encoder.encode(page), as: UTF8.self) == old)
        page.put(Note(.bubble, "Cheese!", x: 40, y: 50, turn: 0.2, tip: .init(x: 90, y: 120), style: TextStyle(size: 20, colour: .red)))
        page.put(Note(.plain, "Lunch", x: 100, y: 200))
        #expect(try JSONDecoder().decode(Page.self, from: encoder.encode(page)) == page && page.notes?.count == 2)
    }

    @Test func aNoteWithoutWordsIsNone() {
        var page = page()
        let before = page, note = Note(.paper, "One")
        page.put(note); page.put(Note(.plain, " \n"))
        #expect(page.notes == [note])
        var gone = note; gone.text = ""; page.put(gone)
        #expect(page == before)
    }

    @Test func itStaysWhenPhotosChangeAndMovesNoPhoto() {
        var year = YearBook(cover: Cover(year: 2025)), month = MonthBook(year: 2025, month: 7), page = page()
        let before = page
        page.put(Note(.paper, "Lunch with a view", x: 30, y: 30))
        #expect(!page.needsLayout && page.placed == before.placed && page.photoArea == before.photoArea)
        month.pages = [page]; year.months = [month]
        year.drop(photo("0"), on: .loose(7)); year.drop(photo("new"), on: .add(page.id))
        #expect(year.page(page.id)?.notes == page.notes)
    }

    @Test(arguments: Note.Kind.allCases) func itNeverLeavesTheSafePartOfThePage(kind: Note.Kind) {
        let page = page(), area = page.noteArea
        for (x, y) in [(-500.0, -500.0), (900, 900), (100, 400), (-20, 100)] { for turn in stride(from: -3.0, through: 3, by: 0.37) { for width in [5.0, 60, 400] { for size in [8.0, 72] { for text in ["Hello", String(repeating: "So much to say. ", count: 90)] {
            let note = page.drawn(Note(kind, text, x: x, y: y, width: width, turn: turn, tip: .init(x: x, y: y), style: TextStyle(size: size)))
            let all = corners(note) + (note.tip.map { [$0] } ?? [])
            #expect(all.allSatisfy { $0.x >= area.x - 0.001 && $0.y >= area.y - 0.001 && $0.x <= area.x + area.width + 0.001 && $0.y <= area.y + area.height + 0.001 }, "\(x) \(y) \(turn) \(width)")
            #expect(note.slot.width >= 9.99 && note.slot.height > 0)
            #expect(note.isCut || note.slot.height > 2)
        } } } } }
    }
    @Test func aPointOfTheNoteIsFoundAgainOnThePage() {
        let note = page().drawn(Note(.paper, "Hello", x: 100, y: 80, turn: 0.7)), p = note.onPage(x: 12, y: -4), back = note.inside(p)
        #expect(abs(back.x - 12) < 1e-9 && abs(back.y + 4) < 1e-9)
    }
    @Test func aBubblePointsBelowItselfOrAboveAtTheFootOfThePage() {
        let page = page(), high = page.drawn(Note(.bubble, "Hi", x: 100, y: 40)), low = page.drawn(Note(.bubble, "Hi", x: 100, y: 400))
        #expect(high.tip!.y > high.box.y + high.box.height && low.tip!.y < low.box.y)
        #expect(page.drawn(Note(.paper, "Hi", x: 100, y: 40, tip: .init(x: 1, y: 1))).tip == nil)
    }

    @Test func aNewNoteLiesWhereThereIsRoom() {
        var page = Page(photos: [photo("a")])
        page.set([Slot(x: 10, y: 10, width: 250, height: 150)], in: page.photoArea)
        let at = page.room(width: 70, height: 30)
        #expect(at.y >= 160)
        page.put(Note(.paper, "First", x: at.x + 6, y: at.y + 6))
        let first = page.drawn(page.notes![0]).around, next = page.room(width: 70, height: 30)
        #expect(next.x + 70 <= first.x || next.x >= first.x + first.width || next.y + 30 <= first.y || next.y >= first.y + first.height, "not on the first one")
    }

    @Test func aNoteIsNotAnEmptyPageAndCanBeTooLongOrTooSmall() throws {
        var year = YearBook(cover: Cover(year: 2025)), month = MonthBook(year: 2025, month: 7), page = Page()
        let id = UUID()
        month.pages = [page, Page(), Page(), Page()]
        page.put(Note(id: id, .plain, "Only words here", x: 30, y: 30)); month.pages[0] = page; year.months = [month]
        func kinds() -> [PrintProblem.Kind] { PrintCheck.problems(in: year).map(\.kind) }
        #expect(!kinds().contains(.emptyPage(page.id)))
        page[styleOfNote: id] = TextStyle(size: 4); year.put(page)
        #expect(kinds().contains { if case .smallText = $0 { true } else { false } })
        page[styleOfNote: id] = nil
        page.put(Note(id: id, .paper, String(repeating: "Much too much to say about it. ", count: 90), x: 30, y: 30)); year.put(page)
        let problem = try #require(PrintCheck.problems(in: year).first { $0.kind == .noteIsCut(id, page: page.id) })
        let fixed = try #require(year.fixing(problem)), after = try #require(fixed.year.page(page.id)?.note(id))
        #expect(problem.isMustFix && fixed.fix == .shorten && after.text.hasSuffix("…") && after.text.count > 100)
        #expect(!PrintCheck.problems(in: fixed.year).contains { $0.kind == problem.kind })
    }

    @Test func notesAreAnExtraLikeCaptions() {
        var year = YearBook(cover: Cover(year: 2025)), month = MonthBook(year: 2025, month: 7), page = page()
        month.pages = [page]; year.months = [month]
        #expect(!Extras(isUnlocked: false).allowsCaptions(in: year))
        page.put(Note(.plain, "There already")); year.put(page)
        #expect(Extras(isUnlocked: false).allowsCaptions(in: year))
    }

    /// Red photos, and on them a turned note and a bubble: read back from the file as a printer would.
    @Test func thePrintFileHasThePaperItsShadowTheTipAndTheWords() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var page = Page(photos: [photo("a")]); page.border = .none
        page.set([Slot(x: -3, y: -3, width: 276, height: 276)], in: page.photoArea)
        page.put(Note(.paper, "Lunch with a view", x: 40, y: 40, width: 80, turn: 0.35))
        page.put(Note(.bubble, "Cheese!", x: 150, y: 170, tip: .init(x: 100, y: 240)))
        try await writePDF([page, Page()], to: url) { _, _ in solid(40, 40, red: 1) }
        let file = try #require(PDFDocument(url: url)?.page(at: 0))
        #expect(file.string?.contains("Lunch with a view") == true && file.string?.contains("Cheese!") == true)
        let k = 4.0, w = Int(546 * k), h = Int(276 * k), context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        context.scaleBy(x: k * PageText.mmPerPoint, y: k * PageText.mmPerPoint); file.draw(with: .mediaBox, to: context)
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        func colour(_ p: Note.Point) -> [Int] { let at = Int((p.y + 3) * k) * w * 4 + Int((p.x + 3) * k) * 4; return (0..<3).map { Int(bytes[at + $0]) } }
        let paper = page.drawn(page.notes![0]), bubble = page.drawn(page.notes![1]), corner = (x: paper.box.width / 2, y: paper.box.height / 2)
        #expect(colour(paper.onPage(x: corner.x - 2, y: corner.y - 2))[2] > 180, "paper right to its turned corner")
        let under = colour(paper.onPage(x: 0, y: corner.y + 1)); #expect((170...225).contains(under[0]) && under[2] < 20, "its shadow is in the photo, however few pixels that has: \(under)")
        let far = colour(paper.onPage(x: 0, y: corner.y + 8)); #expect(far[0] > 245 && far[2] < 20, "and no more farther down")
        let tip = bubble.tip!, from = bubble.middle, near = Note.Point(x: tip.x + (from.x - tip.x) * 0.12, y: tip.y + (from.y - tip.y) * 0.12)
        #expect((-6...6).contains { colour(.init(x: near.x + Double($0) * 0.5, y: near.y)).allSatisfy { $0 > 240 } }, "the tip reaches who is speaking")
        if let out = ProcessInfo.processInfo.environment["NOTES_PICTURE"] { try? NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])?.write(to: URL(filePath: out)) }
    }

    /// On every paper: what is printed in full colours looks as the screen's faint shapes do.
    @Test(arguments: Look.allCases) func onPaperTheShadowIsPrintedAsTheScreenShowsIt(look: Look) {
        var page = Page(); page.look = look
        page.put(Note(.paper, "Lunch with a view", x: 40, y: 40, width: 80, turn: 0.35))
        let note = page.drawn(page.notes![0]), side = 1080, k = Double(side) / PageSize.trim
        func drawn(forPrint: Bool, _ notes: [Note.Drawn]) -> (Note.Point) -> [Int] {
            let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            context.setFillColor(CGColor(srgbRed: look.paper.red, green: look.paper.green, blue: look.paper.blue, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            context.scaleBy(x: k * PageText.mmPerPoint, y: k * PageText.mmPerPoint)
            if forPrint { Note.Drawn.shade(notes, on: look.paper, origin: .none, height: PageSize.trim, context) }
            for (i, note) in notes.enumerated() { note.draw(origin: .none, height: PageSize.trim, under: forPrint ? Array(notes[(i + 1)...]) : nil, context) }
            return { p in
                let bytes = context.data!.assumingMemoryBound(to: UInt8.self), at = (Int(p.y * k) * side + Int(p.x * k)) * 4
                return (0..<3).map { Int(bytes[at + $0]) }
            }
        }
        let screen = drawn(forPrint: false, [note]), print = drawn(forPrint: true, [note]), paper = [look.paper.red, look.paper.green, look.paper.blue].map { Int(($0 * 255).rounded()) }
        func isNear(_ a: [Int], _ b: [Int], _ most: Int) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) <= most } }
        for down in [0.8, 1.5, 2.5, 3.5, 6] {
            let at = note.onPage(x: 10, y: note.box.height / 2 + down)
            #expect(isNear(print(at), screen(at), 10), "\(down) mm under the note: \(print(at)), on the screen \(screen(at))")
        }
        let under = note.onPage(x: 10, y: note.box.height / 2 + 1), far = note.onPage(x: 10, y: note.box.height / 2 + 6)
        #expect(Double(print(under)[0]) < Double(paper[0]) * 0.9 && isNear(print(far), paper, 1), "a shadow, and no more farther down")

        // A second note beside it: where its faint edge reaches into the first one's shadow, that stays as dark as it was.
        let next = note.onPage(x: 0, y: note.box.height + 3.5)
        var other = note; other.slot.x += next.x - note.middle.x; other.slot.y += next.y - note.middle.y
        let both = drawn(forPrint: true, [note, other])
        for down in [0.8, 1.5, 2.5] { let at = note.onPage(x: 10, y: note.box.height / 2 + down); #expect(zip(both(at), print(at)).allSatisfy { $0 <= $1 + 1 }, "\(down) mm") }

        // And one that lies on the first: its shadow falls on that one's paper. Beside the words, a little above the edge of the upper one.
        let half = note.onPage(x: 0, y: note.box.height / 2)
        var upper = note; upper.slot.x += half.x - note.middle.x; upper.slot.y += half.y - note.middle.y
        let at = note.onPage(x: 3 - note.box.width / 2, y: -1), seen = drawn(forPrint: false, [note, upper])(at), printed = drawn(forPrint: true, [note, upper])(at)
        #expect(isNear(printed, seen, 10) && printed[0] < 245 && print(at)[0] > 250, "\(printed), on the screen \(seen)")
    }

    /// Where a photo ends under a note, its shadow goes on: one half is in the photo's pixels, the other mixed with the paper.
    @Test func theShadowGoesOnFromThePhotoToThePaper() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var page = Page(photos: [photo("white")])
        page.placed[0].slot = Slot(x: 20, y: 20, width: 100, height: 75)
        page.put(Note(.bubble, "Cheese!", x: 95, y: 50, width: 50, tip: .init(x: 120, y: 62)))
        try await writePDF([page, Page()], to: url) { _, _ in Preflight.white }
        let ink = try Ink(url, page: 1), note = page.drawn(page.notes![0]), y = 3 + note.box.y + note.box.height + 1.2
        let tip = note.tip.map(note.inside), wide: Double = note.box.width / 2 + 1, high: Double = note.box.height / 2 + 1
        let isOutOfTheWay: Bool = tip.map { abs($0.x) < wide && abs($0.y) < high } ?? false
        #expect(isOutOfTheWay, "no tip in the way")
        let onPhoto = ink.red(3 + 112, y), onPaper = ink.red(3 + 128, y)
        #expect(onPhoto < 0.9 && abs(onPhoto - onPaper) < 0.03, "\(onPhoto) on the photo, \(onPaper) on the paper")
    }
}
