import Foundation
import Testing
@testable import BookCore

// Files as the app saved them in December 2026, with every optional field filled in. Never change them to make a test pass: people have such files.
// When a field is added, add another file with it, from the day it is first saved.

private let month = """
{"aside":[{"date":773053200,"height":3000,"id":"tray","width":4000}],"month":1,"pages":[\
{"arrangement":{"area":{"height":298.71356526429344,"width":200,"x":35,"y":35},"captions":["Lunch","","Futura-Medium 9.0"],"count":2,"template":"full c(1.0:x,1.0:x)"},"border":"wide","captionStyle":{"align":"left","colour":"grey","face":"futura","size":9},"height":372.2330097087379,"id":"7C1E5B01-0B8E-4B54-9E7E-3C1D2A4F6B01","look":"warm",\
"notes":[{"id":"7C1E5B11-0B8E-4B54-9E7E-3C1D2A4F6B11","kind":"plain","text":"Plain","turn":0,"width":80,"x":20,"y":30},{"id":"7C1E5B12-0B8E-4B54-9E7E-3C1D2A4F6B12","kind":"paper","style":{"align":"left","colour":"red","face":"script","size":18},"text":"Paper","turn":0.2,"width":56,"x":40,"y":60},{"id":"7C1E5B13-0B8E-4B54-9E7E-3C1D2A4F6B13","kind":"bubble","text":"Bubble","tip":{"x":90,"y":240},"turn":-0.1,"width":46,"x":100,"y":200}],\
"placed":[{"caption":"Lunch","captionHeight":5.291666666666666,"focus":{"x":0.25,"y":0.5,"zoom":1.5},"photo":{"date":773053200,"height":3000,"id":"a","width":4000},"slot":{"height":329.92189859762675,"width":136,"x":-3,"y":-3},"subject":{"hasFaces":true,"height":0.4,"width":0.3,"x":0.1,"y":0.2}},{"photo":{"date":773053200,"height":4000,"id":"b","width":3000},"slot":{"height":336.71356526429344,"width":136,"x":137,"y":-3},"subject":{"hasFaces":false,"height":0.2,"width":0.2,"x":0.4,"y":0.4}}],\
"style":"month","template":"full c(1.0:x,1.0:x)","text":"A long day.","textStyle":{"align":"right","colour":"navy","face":"georgia","size":11},"title":"July 2024","titlePlace":"below","titleStyle":{"align":"center","colour":"gold","face":"didot","size":30}},\
{"border":"thin","height":372.2330097087379,"id":"7C1E5B02-0B8E-4B54-9E7E-3C1D2A4F6B02","look":"night","placed":[],"style":"normal","text":"","title":"Over","titlePlace":"above"},\
{"across":"wide","arrangement":{"area":{"height":378.2330097087379,"width":276,"x":-3,"y":-3},"count":1,"template":"full x"},"border":"none","height":372.2330097087379,"id":"7C1E5B03-0B8E-4B54-9E7E-3C1D2A4F6B03","placed":[{"photo":{"date":773053200,"height":2000,"id":"wide","width":6000},"slot":{"height":378.2330097087379,"width":276,"x":-3,"y":-3}}],"style":"normal","template":"full x","text":"","title":"","titlePlace":"over"},\
{"border":"thin","height":372.2330097087379,"id":"7C1E5B04-0B8E-4B54-9E7E-3C1D2A4F6B04","look":"sky","placed":[],"style":"normal","text":"","title":""}],"year":12345}
"""
private let cover = """
{"back":{"photo":{"date":773053200,"height":4000,"id":"b","width":3000}},"design":"framed","front":{"focus":{"x":0.25,"y":0.75,"zoom":2},"photo":{"date":773053200,"height":3000,"id":"a","width":4000},"subject":{"hasFaces":true,"height":0.4,"width":0.3,"x":0.1,"y":0.2}},\
"look":"forest","pageNumbers":true,"product":"cewe-portrait","spine":"Trip","spineStyle":{"size":20},"subtitle":"Anna & friends","subtitleStyle":{"face":"avenir"},\
"template":{"coverBleed":12,"coverHeight":292,"coverWidth":430,"height":284,"pages":32,"side":206,"spine":14},"text":"Twelve days","textStyle":{"align":"right","colour":"black"},"title":"Trip","titleStyle":{"align":"center","colour":"white","face":"bodoni","size":40},"year":12345}
"""
private let name = """
{"chapters":[{"album":"lake","from":741484800,"name":"The lake","to":741744000},{"name":"Everything"}],"name":"Trip","number":12345}
"""
private let version = """
{"date":742000000,"isAutomatic":false,"name":"Good","pages":4}
"""
private let automaticVersion = """
{"date":742100000,"isAutomatic":true,"pages":4}
"""
/// Made after the app knew the height of CEWE's Large books.
private let laterCover = """
{"design":"full","knowsHeight":true,"look":"white","product":"cewe-portrait","spine":"2025","subtitle":"","text":"","title":"2025","year":2025}
"""
/// Saved after photos in the tray kept their caption and their visible part.
private let laterMonth = """
{"aside":[{"date":773053200,"height":3000,"id":"tray","width":4000}],"kept":{"tray":{"caption":"Lunch","focus":{"x":0.25,"y":0.5,"zoom":1.5}}},"month":2,"pages":[],"year":2025}
"""

/// Made after a cover said whether somebody chose its printer.
private let chosenCover = """
{"design":"full","isChosen":true,"look":"white","spine":"2025","subtitle":"","text":"","title":"2025","year":2025}
"""

/// Saved after somebody could wish for a number of pages, and the app left photos in the tray by itself.
private let wishedMonth = """
{"aside":[{"date":773053200,"height":3000,"id":"tray","width":4000},{"date":773053200,"height":3000,"id":"bill","width":4000}],"byHand":["b"],"leftOut":{"useful":["bill"],"weaker":["tray"]},\
"length":12,"month":3,"pages":[],"year":2025}
"""
private let wishedCover = """
{"design":"full","length":120,"look":"white","spine":"2025","subtitle":"","text":"","title":"2025","year":2025}
"""

/// Saved after the title could stand at the top, in the middle or at the bottom of a cover.
private let placedCover = """
{"design":"over","look":"white","place":"bottom","spine":"2025","subtitle":"","text":"","title":"2025","titleStyle":{"face":"brush"},"year":2025}
"""

/// What a book on somebody's disk holds must be read by every later version of the app, and written again as it was.
@Suite struct FrozenFiles {
    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private var store: BookStore { BookStore(folder: folder) { try FileManager.default.removeItem(at: $0) } }

    private func write(_ files: [String: String]) throws {
        for (path, text) in files {
            let url = folder.appending(path: path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
    }
    /// Without the order of the fields, which means nothing.
    private func sorted(_ data: Data) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: try JSONSerialization.jsonObject(with: data), options: .sortedKeys), as: UTF8.self)
    }
    private func expectSame(_ path: String, _ text: String) throws {
        let now = try sorted(Data(contentsOf: folder.appending(path: path))), then = try sorted(Data(text.utf8))
        #expect(now == then, "\(path)")
    }

    @Test func aBookWithEverythingOpensAndIsSavedAsItWas() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let files = ["Book 12345/12345-01.json": month, "Book 12345/12345 cover.json": cover, "Book 12345/book.json": name]
        try write(files)
        let books = store.ownBooks(), own = try #require(books.books.first)
        #expect(books.unreadable.isEmpty && own.name == "Trip" && own.chapters.count == 2 && own.chapters[0].album == "lake" && own.chapters[0].from != nil && own.chapters[0].to != nil)
        let book = store.load(year: 12345, own: own)
        #expect(book.unreadable.isEmpty && book.months.count == 1)
        for path in files.keys { try FileManager.default.removeItem(at: folder.appending(path: path)) }
        var parts: Set<YearPart> = [.cover, .name, .month(1)]
        try store.save(book, &parts)
        #expect(parts.isEmpty)
        for (path, text) in files { try expectSame(path, text) }
    }

    @Test func everythingOnThePagesIsThere() throws {
        let book = try JSONDecoder().decode(MonthBook.self, from: Data(month.utf8))
        try #require(book.pages.count == 4 && book.pages[0].placed.count == 2)
        let page = book.pages[0], photo = page.placed[0]
        #expect(book.aside.map(\.id) == ["tray"] && page.id == UUID(uuidString: "7C1E5B01-0B8E-4B54-9E7E-3C1D2A4F6B01"))
        #expect(page.style == .month && page.title == "July 2024" && page.text == "A long day." && page.look == .warm && page.border == .wide && page.titlePlace == .below)
        #expect(page.template == "full c(1.0:x,1.0:x)" && page.height != nil && page.arrangement?.captions?.first == "Lunch")
        #expect(page.titleStyle == TextStyle(face: .didot, size: 30, align: .center, colour: .gold))
        #expect(page.textStyle == TextStyle(face: .georgia, size: 11, align: .right, colour: .navy))
        #expect(page.captionStyle == TextStyle(face: .futura, size: 9, align: .left, colour: .grey))
        #expect(photo.caption == "Lunch" && photo.captionHeight != nil && photo.focus == Focus(x: 0.25, y: 0.5, zoom: 1.5))
        #expect(photo.subject == PhotoSubject(x: 0.1, y: 0.2, width: 0.3, height: 0.4, hasFaces: true) && page.placed[1].subject?.hasFaces == false)
        let notes = try #require(page.notes)
        try #require(notes.count == 3)
        #expect(notes.map(\.kind) == [.plain, .paper, .bubble] && notes.map(\.text) == ["Plain", "Paper", "Bubble"])
        #expect(notes[1].turn == 0.2 && notes[1].style == TextStyle(face: .script, size: 18, align: .left, colour: .red) && notes[2].tip == Note.Point(x: 90, y: 240))
        #expect(book.pages[2].across == "wide" && shownPages(book.pages)[2].isAcross && book.pages[3].look == .sky)
    }

    @Test func whatThePhotosInTheTrayHadIsThere() throws {
        let data = Data(laterMonth.utf8), book = try JSONDecoder().decode(MonthBook.self, from: data)
        #expect(book.kept?["tray"]?.caption == "Lunch" && book.kept?["tray"]?.focus == Focus(x: 0.25, y: 0.5, zoom: 1.5))
        #expect(try sorted(JSONEncoder().encode(book)) == sorted(data))
    }

    @Test func theNumberOfPagesAndWhatTheAppLeftOutAreThere() throws {
        let month = try JSONDecoder().decode(MonthBook.self, from: Data(wishedMonth.utf8)), cover = try JSONDecoder().decode(Cover.self, from: Data(wishedCover.utf8))
        #expect(month.length == 12 && month.byHand == ["b"] && month.leftOut?.useful == ["bill"] && month.leftOut?.weaker == ["tray"] && cover.length == 120)
        #expect(try sorted(JSONEncoder().encode(month)) == sorted(Data(wishedMonth.utf8)))
        #expect(try sorted(JSONEncoder().encode(cover)) == sorted(Data(wishedCover.utf8)))
    }

    @Test func thePlaceOfTheTitleIsThere() throws {
        let cover = try JSONDecoder().decode(Cover.self, from: Data(placedCover.utf8))
        #expect(cover.design == .over && cover.place == .bottom && cover.titleStyle?.face == .brush)
        #expect(try sorted(JSONEncoder().encode(cover)) == sorted(Data(placedCover.utf8)))
    }

    @Test func everythingOnTheCoverIsThere() throws {
        let cover = try JSONDecoder().decode(Cover.self, from: Data(cover.utf8))
        #expect(cover.design == .framed && cover.look == .forest && cover.title == "Trip" && cover.subtitle == "Anna & friends" && cover.spine == "Trip" && cover.text == "Twelve days")
        #expect(cover.titleStyle == TextStyle(face: .bodoni, size: 40, align: .center, colour: .white) && cover.subtitleStyle == TextStyle(face: .avenir))
        #expect(cover.spineStyle == TextStyle(size: 20) && cover.textStyle == TextStyle(align: .right, colour: .black))
        #expect(cover.front?.photo.id == "a" && cover.front?.focus == Focus(x: 0.25, y: 0.75, zoom: 2) && cover.front?.subject?.hasFaces == true && cover.back?.photo.id == "b")
        #expect(cover.format.product == .cewePortrait && cover.template?.height == 284 && cover.format.sizes == cover.template && cover.pageNumbers == true)
        let data = Data(laterCover.utf8), later = try JSONDecoder().decode(Cover.self, from: data)
        #expect(later.knowsHeight == true && later.format == PrintFormat(.cewePortrait))
        #expect(try sorted(JSONEncoder().encode(later)) == sorted(data))
        #expect(cover.isChosen == nil && !cover.leavesPrinterOpen && later.isChosen == nil && !later.leavesPrinterOpen, "a book from before was made for CEWE")
        let chosen = try JSONDecoder().decode(Cover.self, from: Data(chosenCover.utf8))
        #expect(chosen.isChosen == true && !chosen.leavesPrinterOpen && chosen.format == PrintFormat(.saal28))
        #expect(try sorted(JSONEncoder().encode(chosen)) == sorted(Data(chosenCover.utf8)))
    }

    @Test func aVersionIsListedAndGoneBackTo() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let good = "Versions/2024-07-07T00.00.00Z/"
        try write(["2025 cover.json": laterCover, "Versions/2025/2024-07-07T00.00.00Z/version.json": version, "Versions/2025/2024-07-08T00.00.00Z/version.json": automaticVersion])
        for (path, text) in ["12345-01.json": month, "12345 cover.json": cover, "book.json": name] {
            try write(["Book 12345/\(good)Book 12345/\(path)": text, "Book 12345/\(path)": path == "book.json" ? name.replacing("Trip", with: "Alps") : text])
        }
        try write(["Book 12345/\(good)version.json": version])

        let versions = store.versions(of: 2025)
        #expect(versions.map(\.name) == [nil, "Good"] && versions.map(\.isAutomatic) == [true, false] && versions.map(\.pages) == [4, 4])
        for (one, text) in zip(versions, [automaticVersion, version]) { #expect(try sorted(JSONEncoder().encode(one)) == sorted(Data(text.utf8))) }

        let mine = try #require(store.versions(of: 12345).first), own = try #require(store.ownBooks().books.first)
        #expect(own.name == "Alps" && mine.name == "Good")
        try store.goBack(to: mine, of: store.load(year: 12345, own: own))
        for (path, text) in ["12345-01.json": month, "12345 cover.json": cover, "book.json": name] { try expectSame("Book 12345/\(path)", text) }
    }

    /// These words stand in saved books. One that is renamed or taken away makes a month unreadable, or loses its layout.
    @Test func everyWordInSavedBooksIsStillKnown() {
        func expectAll<Word: RawRepresentable>(_ type: Word.Type, _ words: String) where Word.RawValue == String {
            for word in words.split(separator: " ") { #expect(Word(rawValue: String(word)) != nil, "\(type): \(word)") }
        }
        expectAll(Look.self, "white warm sky forest night")
        expectAll(TextStyle.Face.self, "avenir helvetica futura condensed baskerville georgia didot bodoni clarendon typewriter handwriting script brush")
        expectAll(TextStyle.Align.self, "left center right")
        expectAll(TextStyle.Colour.self, "white black grey gold red green navy")
        expectAll(Note.Kind.self, "plain paper bubble")
        expectAll(Page.Style.self, "month normal")
        expectAll(Page.Border.self, "none thin wide")
        expectAll(Page.TitlePlace.self, "above below over")
        expectAll(Cover.Design.self, "full framed over band above photo")
        expectAll(Cover.Place.self, "top middle bottom")
    }
    @Test func everyLayoutInSavedBooksIsStillThere() {
        let lines = frozenLayouts.split(separator: "\n")
        #expect(lines.count == 456)
        for line in lines {
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            #expect(LayoutTemplate.all(for: Int(parts[0]) ?? 0).contains { $0.id == parts[1] }, "\(line)")
        }
    }
    @Test func everyPrinterInSavedBooksIsStillThere() {
        let ids = [
            "saal-28x28", "saal-19x19", "saal-28x19", "saal-21x28", "cewe-xl", "cewe-square",
            "cewe-landscape", "cewe-portrait", "cewe-compact", "cewe-xxl-landscape", "cewe-xxl-portrait", "bookfactory-carre",
            "bookfactory-maxi", "bookfactory-panorama", "bookfactory-wide", "bookfactory-a4-quer", "bookfactory-jumbo-quer", "bookfactory-standard",
            "bookfactory-a4-hoch", "whitewall-story-square", "whitewall-gallery-square", "whitewall-exhibition-landscape", "whitewall-portfolio-landscape", "whitewall-exhibition-portrait",
            "whitewall-portfolio-portrait", "lulu-square", "lulu-landscape", "lulu-portrait"]
        for id in ids { #expect(PrintProduct.all.contains { $0.id == id }, "\(id)") }
    }
}
