import AppKit
import CoreText
import Foundation
import PDFKit
import Testing
@testable import BookCore

@Suite struct TextStyles {
    private func page(_ photos: Int = 3, title: String = "Über den Pass", text: String = "", template: Int? = 0) -> Page {
        var page = Page(title: title, text: text, photos: (0..<photos).map { photo("\($0)") })
        page.template = template.map { LayoutTemplate.all(for: photos)[$0].id }
        page.fitAtOnce()
        return page
    }
    private func texts(_ page: Page) -> [(string: String, font: Lettering, size: Double, slot: Slot)] {
        page.words.compactMap { if case .text(let string, let font, let size, let slot, _) = $0 { (string, font, size, slot) } else { nil } }
    }

    @Test(arguments: TextStyle.Face.allCases) func everyFontIsOnTheMacWithTheLettersOfAllLanguages(face: TextStyle.Face) {
        for name in [face.title, face.text] {
            let font = Fonts.named(name, 12), letters = Array("ěščřžýáíéúůťďňŘŽßäöü–·…„“’àâçèêëîïôœùûÿÀÉÈÊÇŒ«»ìòÈñÑóÁÍÓÚ¿¡".utf16)
            #expect(CTFontCopyPostScriptName(font) as String == name)
            var glyphs = [CGGlyph](repeating: 0, count: letters.count)
            #expect(CTFontGetGlyphsForCharacters(font, letters, &glyphs, letters.count))
        }
    }

    @Test func aStyleChangesOnlyWhatItNames() {
        var page = page()
        let plain = texts(page)[0]
        page.titleStyle = TextStyle(align: .center)
        #expect(texts(page)[0].font == Lettering(plain.font.font, align: .center) && texts(page)[0].size == plain.size)
        page.titleStyle = TextStyle(face: .didot, size: 60, colour: .gold); page.fitAtOnce()
        let new = texts(page)[0]
        #expect(new.font.font == TextStyle.Face.didot.title && new.size == 60 && new.font.ink == TextStyle.Colour.gold.ink && new.slot.height > plain.slot.height)
        #expect(!page.needsLayout && page.photoArea.y >= new.slot.y + new.slot.height, "the photos make room")
    }

    @Test func aTitleStandsAboveUnderOrOnThePhotos() {
        var page = page(text: "We were tired and happy.")
        let above = page
        page.titlePlace = .below; page.fitAtOnce()
        #expect(page.placed.allSatisfy { $0.slot.y + $0.slot.height < page.titleArea.y } && page.titleArea.y + page.titleArea.height < page.textArea.y + 0.001 && page.placed[0].slot.y < above.placed[0].slot.y)
        #expect(page.textArea.y + page.textArea.height <= PageSize.trim - PageSize.margin + 0.001)
        page.titlePlace = .over; page.fitAtOnce()
        let photos = page.photoArea
        #expect(page.titleArea.y > photos.y && page.titleArea.y + page.titleArea.height < photos.y + photos.height && texts(page)[0].font.ink == TextStyle.Colour.white.ink)
        page.placed = []
        #expect(page.titleArea.y == PageSize.margin && texts(page)[0].font.ink == nil, "without photos there is nothing to stand on")
    }

    @Test(arguments: [nil, 0, 2, 5]) func aCaptionStandsUnderItsPhoto(template: Int?) {
        var page = page(template: template)
        let before = page
        page.placed[1].caption = "Karl at the summit"; page.fitAtOnce()
        let area = page.captionArea(1)!, slot = page.placed[1].slot
        #expect(area.y >= slot.y + slot.height && area.height > 2 && area.x >= 0 && area.x + area.width <= PageSize.trim && area.y + area.height <= PageSize.trim - 5)
        #expect(slot.height < before.placed[1].slot.height && texts(page).last!.string == "Karl at the summit")
        #expect(page.needsLayout == (template == nil), "an automatic page is worked out anew")
        page.placed[1].caption = nil; page.fitAtOnce()
        #expect(page.captionArea(1) == nil && page.words == before.words)
        if template != nil { #expect(page == before) }
    }
    @Test func aCaptionOverAnotherPhotoHasPaperBehindIt() {
        var page = page(template: nil)
        page.template = LayoutTemplate.all(for: 3).first { $0.id.hasPrefix("p(") }!.id
        page.placed[0].caption = "Under the others"; page.fitAtOnce()
        #expect(page.words.contains { if case .paper = $0 { true } else { false } })
    }
    @Test func anAutomaticPageLeavesRoomForCaptions() async throws {
        var page = Page(photos: (0..<4).map { photo("\($0)") })
        page.placed[2].caption = String(repeating: "A long caption ", count: 6)
        page = try await page.laidOut(by: RowLayouter())
        #expect(!page.needsLayout && !page.captionIsCut(2) && page.captionArea(2) != nil)
        var other = page; other.placed[2].caption = "Short"
        #expect(other.needsLayout)
    }
    @Test func aCaptionGoesWhereItsPhotoGoes() {
        var year = YearBook(cover: Cover(year: 2025)), month = MonthBook(year: 2025, month: 7), other = Page(photos: [photo("x")])
        var first = page(2)
        first.placed[0].caption = "Mine"; first.fitAtOnce(); other.fitAtOnce()
        month.pages = [first, other]; year.months = [month]
        year.drop(photo("0"), on: .swap("x"))
        #expect(year.page(other.id)?.placed[0].caption == "Mine" && year.page(first.id)?.placed.allSatisfy { $0.caption == nil } == true)
        year.drop(photo("0"), on: .add(first.id))
        #expect(year.page(first.id)?.placed.first { $0.id == "0" }?.caption == "Mine")
        year.drop(photo("new"), on: .replace("0"))
        #expect(year.page(first.id)?.placed.allSatisfy { $0.caption == nil } == true, "it was about the other photo")
    }

    @Test func oldBooksStayAsTheyAre() throws {
        let page = page(), data = try JSONEncoder().encode(page), file = String(decoding: data, as: UTF8.self)
        for word in ["Style", "titlePlace", "caption"] { #expect(!file.contains(word)) }
        #expect(try JSONDecoder().decode(Page.self, from: data) == page)
        var new = page; new.titleStyle = TextStyle(face: .script, size: 30, align: .right, colour: .red); new.placed[0].caption = "One"; new.fitAtOnce()
        #expect(try JSONDecoder().decode(Page.self, from: JSONEncoder().encode(new)) == new)
    }
    @Test func theCoverHasStylesToo() throws {
        var cover = Cover(year: 2025); cover.subtitle = "A year outside"
        let sheet = CoverSheet(pages: 26, cover.format), old = cover.items(on: sheet)
        cover.titleStyle = TextStyle(face: .bodoni, align: .center, colour: .navy); cover.subtitleStyle = TextStyle(size: 10)
        let new = cover.items(on: sheet)
        guard case .text(_, let font, _, _, _) = new[1], case .text(_, _, let small, _, _) = new[2] else { Issue.record("title and subtitle are there"); return }
        #expect(font == Lettering(TextStyle.Face.bodoni.title, align: .center, ink: TextStyle.Colour.navy.ink) && small == 10 && new.count == old.count)
    }
    @Test func aCaptionThatIsTooLongIsAProblemAndCanBeShortened() throws {
        var year = YearBook(cover: Cover(year: 2025)), month = MonthBook(year: 2025, month: 7), page = page()
        page.placed[0].caption = String(repeating: "Too much to say about this photo. ", count: 60); page.fitAtOnce()
        month.pages = [page]; year.months = [month]
        let problem = try #require(PrintCheck.problems(in: year).first { if case .captionIsCut = $0.kind { true } else { false } })
        let fixed = try #require(year.fixing(problem))
        #expect(problem.isMustFix && fixed.year.page(page.id)?.captionIsCut(0) == false && fixed.year.page(page.id)?.placed[0].caption?.hasSuffix("…") == true)
    }

    @Test func centredLettersStandInTheMiddle() {
        let slot = Slot(x: 10, y: 10, width: 100, height: 20)
        let flow = TextFlow("HAH", font: Lettering("Didot", align: .center), size: 24, in: slot), box = flow.marks(0..<3)[0]
        #expect(abs(box.x + box.width / 2 - 60) < 0.5)
        #expect(abs(TextFlow("", font: Lettering("Didot", align: .center), size: 24, in: slot).caret(at: 0).x - 60) < 0.01)
        #expect(abs(TextFlow("", font: Lettering("Didot", align: .right), size: 24, in: slot).caret(at: 0).x - 110) < 0.01)
    }
    @Test func captionsAreAnExtra() {
        var year = YearBook(cover: Cover(year: 2025)), month = MonthBook(year: 2025, month: 7), page = page()
        month.pages = [page]; year.months = [month]
        #expect(!Extras(isUnlocked: false).allowsCaptions(in: year) && Extras(isUnlocked: true).allowsCaptions(in: year))
        page.placed[0].caption = "There already"; year.put(page)
        #expect(Extras(isUnlocked: false).allowsCaptions(in: year))
    }

    @Test func thePrintFileHasTheCaptionsInTheirFontAndColour() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var page = page(title: "Lake")
        page.placed[0].caption = "Lunch with a view"; page.captionStyle = TextStyle(face: .typewriter, size: 18, colour: .red)
        page.titleStyle = TextStyle(face: .didot, size: 60, colour: .gold); page.fitAtOnce()
        try await writePDF([page], to: url) { _, _ in
            CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
        }
        let text = try #require(PDFDocument(url: url)?.page(at: 0)?.attributedString)
        #expect(text.string.contains("Lunch with a view") && text.string.contains("Lake"))
        var fonts: Set<String> = []
        text.enumerateAttribute(.font, in: NSRange(location: 0, length: text.length)) { font, _, _ in if let font = font as? NSFont { fonts.insert(font.familyName ?? "") } }
        #expect(fonts.contains("American Typewriter") && fonts.contains("Didot"), "\(fonts)")
    }
}
