import CoreGraphics
import Foundation
import Testing
@testable import BookCore

/// Reads the print files back and asks what a printer's own check would ask. The rules and their sources: docs/research.md, section 5.
@Suite struct Preflight {
    let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")

    /// With made-up sizes where the printer does not publish them.
    static func format(_ product: PrintProduct, pages: Int) -> PrintFormat {
        if product.side != nil { return PrintFormat(product) }
        let wide = product.nominal - 5, high = product.nominalHigh.map { $0 - 5 }, spine = 8 + Double(pages) / 10
        let sizes = TemplateSizes(pages: pages, side: wide, height: high, coverWidth: 2 * wide + 6 + spine, coverHeight: (high ?? wide) + 6, spine: spine, coverBleed: 12)
        #expect(product.takes(sizes))
        return PrintFormat(product, sizes: sizes)
    }
    /// A finished page in real mm.
    func page(_ format: PrintFormat) -> (width: Double, height: Double) {
        let wide = format.product.side ?? format.sizes!.side
        return (wide, format.product.high ?? format.sizes?.height ?? wide)
    }
    func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.1 }

    static func picture(_ w: Int, _ h: Int, _ space: CFString = CGColorSpace.displayP3) -> CGImage {
        let space = CGColorSpace(name: space)!, info = space.model == .rgb ? CGImageAlphaInfo.noneSkipLast : .none
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info.rawValue)!
        c.setFillColor(CGColor(srgbRed: 0.8, green: 0.3, blue: 0.1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage()!
    }

    /// Half as bright as white, for the eye.
    static let grey: CGImage = {
        let space = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, c = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        c.setFillColor(CGColor(colorSpace: space, components: [0.5, 1])!); c.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        return c.makeImage()!
    }()
    /// An HDR picture, as a camera or an iPhone writes it: the left half as bright as white paper (203 nits), the right half a light (1000 nits).
    static func bright(_ space: CFString, paper: Double, light: Double) throws -> CGImage {
        let w = 400, h = 300
        func value(_ part: Double) -> UInt16 { UInt16((part * 65535).rounded()) }
        var pixels = [UInt16](repeating: .max, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { for i in 0..<3 { pixels[(y * w + x) * 4 + i] = value(x < w / 2 ? paper : light) } } }
        let data = pixels.withUnsafeBytes { Data($0) }
        let colours = try #require(CGColorSpace(name: space)), source = try #require(CGDataProvider(data: data as CFData))
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue)
        return try #require(CGImage(width: w, height: h, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: w * 8, space: colours, bitmapInfo: info, provider: source, decode: nil, shouldInterpolate: true, intent: .defaultIntent))
    }

    static let white: CGImage = {
        let c = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        return c.makeImage()!
    }()

    /// Words and a photo with a border, a borderless photo on the right, one on the left, and an empty page.
    func pages(_ format: PrintFormat) async throws -> [Page] {
        var words = Page(title: "By the lake", text: "A long day, and nobody was tired.", photos: [photo("a")])
        words.placed[0].caption = "Lunch"; words.height = format.pageHeight
        words = try await PrintChecks.arranged(words)
        words.put(Note(.plain, "Hello", x: 300, y: 300))  // pushed to the edge, it stays on the page
        func borderless(_ id: String) -> Page {
            var page = Page(photos: [photo(id)])
            page.height = format.pageHeight; page.border = .none; page.look = .night
            page.placed[0].slot = page.photoArea
            return page
        }
        var empty = Page()
        empty.height = format.pageHeight; empty.look = .warm
        return [words, borderless("b"), borderless("c"), empty]
    }
    /// Which sheet of the file a page is on, and the part of it that is the page's, in mm with bleed.
    func place(_ i: Int, _ format: PrintFormat) -> (sheet: Int, x: Double, width: Double) {
        let bleed = format.product.bleed, wide = page(format).width
        if !format.product.hasSpreads { return (i + 1, 0, wide + (format.product.bleedsAtFold ? 2 : 1) * bleed) }
        return (i / 2, i % 2 == 0 ? 0 : bleed + wide, bleed + wide)
    }

    /// Where the finished paper begins on a sheet, from its left edge. CEWE wants no bleed at the fold (its InDesign templates, docs/printers-to-add.md):
    /// the file's first sheet is a right page, which has its fold on the left, the second one a left page.
    func start(_ sheet: Int, _ product: PrintProduct) -> Double { product.hasSpreads || product.bleedsAtFold || sheet % 2 == 1 ? product.bleed : 0 }

    /// What crosses the cut edge goes on to the end of the bleed, and every text begins inside.
    func expectOnlyBleedOutsideTheTrim(_ sheet: PrintedSheet, _ name: String) {
        let trim = sheet.trim
        for box in sheet.pictures.map(\.box) + sheet.fills {
            let edges: [(inside: Double, bleed: Double)] = [
                (Double(box.minX - trim.minX), Double(trim.minX)), (Double(trim.maxX - box.maxX), sheet.width - Double(trim.maxX)),
                (Double(box.minY - trim.minY), Double(trim.minY)), (Double(trim.maxY - box.maxY), sheet.height - Double(trim.maxY))]
            for edge in edges { #expect(edge.inside > -0.1 || near(edge.inside, -edge.bleed), "\(name): \(box) in \(trim)") }
        }
        for text in sheet.texts { #expect(trim.contains(text), "\(name): text at \(text)") }
        #expect(sheet.unread.isEmpty, "\(name): drawn in a way these tests do not follow: \(sheet.unread)")
    }

    // MARK: Pages

    /// A sheet with bleed as Saal's table says it, worked out from its pixels, and as the others' own templates have it (docs/printers-to-add.md): so a wrong number in `Printers.swift` is found too.
    static let published: [String: (Double, Double)] = ["saal-28x28": (546.0, 276.0), "saal-19x19": (382.0, 194.0), "saal-28x19": (566.0, 194.0), "saal-21x28": (426.0, 276.0),
                            "cewe-xl": (293, 296), "cewe-square": (208, 211), "cewe-landscape": (273, 211), "cewe-portrait": (208, 276), "cewe-compact": (193, 154),
                            "cewe-xxl-landscape": (385, 296), "cewe-xxl-portrait": (273, 362),
                            "bookfactory-carre": (211, 211), "bookfactory-maxi": (306, 300), "bookfactory-panorama": (211, 156), "bookfactory-wide": (276, 211), "bookfactory-a4-quer": (303, 216),
                            "bookfactory-jumbo-quer": (406, 300), "bookfactory-standard": (211, 276), "bookfactory-a4-hoch": (216, 303),
                            "whitewall-story-square": (208, 211), "whitewall-gallery-square": (293, 296), "whitewall-exhibition-landscape": (273, 211),
                            "whitewall-portfolio-landscape": (385, 296), "whitewall-exhibition-portrait": (208, 276), "whitewall-portfolio-portrait": (273, 362),
                            // 8.75 and 11.25 in
                            "lulu-square": (222.25, 222.25), "lulu-landscape": (285.75, 222.25), "lulu-portrait": (222.25, 285.75)]

    @Test(arguments: PrintProduct.all) func thePagesHaveThePrintersSizes(product: PrintProduct) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let format = Self.format(product, pages: 4), one = page(format), bleed = product.bleed, sides = product.hasSpreads ? 2.0 : 1
        let across = product.bleedsAtFold ? 2 * bleed : bleed
        try await writePDF(try await pages(format), to: url, format: format) { _, _ in Self.picture(400, 300) }
        let file = try PrintedFile(url)
        #expect(file.sheets.count == (product.hasSpreads ? 2 : 6), "double pages, or single ones with an empty one before and after")
        for (i, sheet) in file.sheets.enumerated() {
            #expect(near(sheet.width, sides * one.width + across) && near(sheet.height, one.height + 2 * bleed), "\(sheet.width) x \(sheet.height)")
            #expect(near(sheet.trim.minX, start(i, product)) && near(sheet.trim.minY, bleed) && near(sheet.trim.width, sides * one.width) && near(sheet.trim.height, one.height), "\(sheet.trim)")
            #expect(near(sheet.bleed.minX, 0) && near(sheet.bleed.minY, 0) && near(sheet.bleed.width, sheet.width) && near(sheet.bleed.height, sheet.height), "\(sheet.bleed)")
            let said = try #require(Self.published[product.id])
            #expect(near(sheet.width, said.0) && near(sheet.height, said.1))
        }
        if !product.hasSpreads { #expect([0, 5].allSatisfy { file.sheets[$0].pictures.isEmpty && file.sheets[$0].texts.isEmpty }) }
    }

    @Test(arguments: PrintProduct.all) func onlyBorderlessPhotosGoIntoTheBleedAndNoneOverTheFold(product: PrintProduct) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let format = Self.format(product, pages: 4), pages = try await pages(format), bleed = product.bleed
        try await writePDF(pages, to: url, format: format) { _, _ in solid(400, 300, red: 1) }
        let file = try PrintedFile(url)
        for (i, sheet) in file.sheets.enumerated() { expectOnlyBleedOutsideTheTrim(sheet, "\(product.id), sheet \(i + 1)") }

        // The photo with a border is where the app shows it.
        let words = place(0, format), first = try #require(file.sheets[words.sheet].pictures.first), slot = pages[0].placed[0].slot, k = format.scale
        #expect(near(first.box.minX, start(words.sheet, product) + slot.x * k) && near(first.box.minY, bleed + slot.y * k), "\(first.box)")
        #expect(near(first.box.width, slot.width * k) && near(first.box.height, slot.height * k), "\(first.box)")
        #expect(!file.sheets[words.sheet].texts.isEmpty)

        for i in [1, 2] {
            let part = place(i, format), sheet = file.sheets[part.sheet], box = try #require(sheet.pictures.last).box
            #expect(near(box.minX, part.x) && near(box.maxX, part.x + part.width) && near(box.minY, 0) && near(box.maxY, sheet.height), "page \(i + 1): \(box)")
            // The same once more as it is seen, for a clip that is there and does not work.
            let ink = try Ink(url, page: part.sheet + 1)
            for x in [part.x + 0.4, part.x + part.width - 0.4] { for y in [0.4, sheet.height - 0.4] { #expect(ink.isRed(x, y), "page \(i + 1) at \(x), \(y)") } }
            if product.hasSpreads { #expect(!ink.isRed(i == 1 ? part.x - 0.4 : part.x + part.width + 0.4, sheet.height - 1), "over the fold") }
        }
        // Beside the page with a border there is nothing but its white paper.
        let ink = try Ink(url, page: words.sheet + 1), height = file.sheets[words.sheet].height
        for x in stride(from: 1, to: words.width - 1, by: 2) { for y in [1, height - 1] { #expect(ink.red(x, y) > 0.98 && !ink.isRed(x, y), "\(x), \(y)") } }
        for y in stride(from: 1, to: height - 1, by: 2) { #expect(ink.red(1, y) > 0.98 && !ink.isRed(1, y), "1, \(y)") }
    }

    // MARK: Photos

    @Test(arguments: PrintProduct.all) func photosAreSharpButNotLargerThanNeeded(product: PrintProduct) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let format = Self.format(product, pages: 4), k = format.scale
        // Just as many pixels as the print check wants before it says nothing.
        let least = Int((151 * 60 * k / 25.4).rounded(.up))
        var page = Page(photos: [photo("whole"), photo("cropped", w: 3000, h: 4000), photo("zoomed"), photo("least", w: least, h: Int((Double(least) * 0.75).rounded()))])
        page.height = format.pageHeight
        for (i, at) in [(10.0, 10.0), (80, 10), (10, 80), (80, 80)].enumerated() { page.placed[i].slot = Slot(x: at.0, y: at.1, width: 60, height: i == 1 ? 60 : 45) }
        page.placed[2].focus = Focus(x: 0.2, y: 0.7, zoom: 2)
        var asInTheCheck = page.placed[3]
        asInTheCheck.photo = photo("least", w: Int(Double(least) / k), h: Int(Double(asInTheCheck.photo.height) / k))
        #expect(!asInTheCheck.isSoft)
        /// Apple Photos may give more than was asked for, but never more than there is.
        func library(_ photo: Photo, _ pixels: Int) -> CGImage {
            let part = min(1, Double(pixels + 400) / Double(max(photo.width, photo.height)))
            return Self.picture(Int((Double(photo.width) * part).rounded()), Int((Double(photo.height) * part).rounded()))
        }
        try await writePDF([page, Page(id: UUID(), like: page)], to: url, format: format) { library($0, $1) }
        let pictures = try PrintedFile(url).sheets[place(0, format).sheet].pictures
        #expect(pictures.count == 4)
        for (picture, id) in zip(pictures, ids(page)) {
            let wanted: ClosedRange<Double> = id == "least" ? 150...153 : 299...302
            #expect(picture.dpi.allSatisfy { wanted.contains($0) }, "\(id): \(picture.dpi) dpi in print")
        }

        let pagesInBook = product.ownPages.lowerBound
        var cover = Cover(year: 2026)
        cover.choose(product); cover.template = Self.format(product, pages: pagesInBook).sizes
        cover.design = .framed; cover.front = .init(photo("front", w: 8000, h: 6000)); cover.back = .init(photo("back"))
        try await writeCover(cover, pages: pagesInBook, to: url) { library($0, $1) }
        let onCover = try PrintedFile(url).sheets[0].pictures
        #expect(onCover.count == 2)
        for picture in onCover { #expect(picture.dpi.allSatisfy { (299...302).contains($0) }, "cover: \(picture.dpi) dpi in print") }
    }

    /// Libraries also hold scans in grey and pictures from layout programs in CMYK.
    @Test(arguments: ["P3", "sRGB", "grey", "CMYK"]) func everyColourIsPrintedAsSRGB(kind: String) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let space = ["P3": CGColorSpace.displayP3, "sRGB": CGColorSpace.sRGB, "grey": CGColorSpace.genericGrayGamma2_2, "CMYK": CGColorSpace.genericCMYK][kind]!
        func expectSRGB(_ sheet: PrintedSheet, _ count: Int) {
            #expect(sheet.pictures.count == count)
            for picture in sheet.pictures { #expect(["sRGB", "DeviceRGB"].contains(picture.space) && !picture.isClear, "\(picture.space)") }
            #expect(!sheet.spaces.isEmpty && sheet.spaces.isSubset(of: ["sRGB", "DeviceRGB"]), "of paper and words: \(sheet.spaces)")
        }
        let format = PrintFormat(.saal28), picture = kind == "grey" ? Self.grey : Self.picture(400, 300, space)
        try await writePDF(try await pages(format), to: url, format: format) { _, _ in picture }
        for (sheet, count) in zip(try PrintedFile(url).sheets, [2, 1]) { expectSRGB(sheet, count) }
        // And it is the colour it was, not the same numbers in another space: the borderless photo on the right page. How CMYK becomes sRGB is macOS's matter.
        let wanted: [String: [Double]] = ["P3": [0.8, 0.3, 0.1], "sRGB": [0.8, 0.3, 0.1], "grey": [0.503, 0.503, 0.503]]
        if let wanted = wanted[kind] {
            let ink = try Ink(url, page: 1)
            #expect(ink.isNear(wanted, 405, 138), "\(kind): \(ink.colour(405, 138))")
        }
        var cover = Cover(year: 2026)
        cover.front = .init(photo("front")); cover.back = .init(photo("back"))
        try await writeCover(cover, pages: 26, to: url) { _, _ in Self.picture(400, 300, space) }
        expectSRGB(try PrintedFile(url).sheets[0], 2)
    }

    /// A logo, a cut-out, many a PNG.
    @Test func whatIsClearInAPictureIsPrintedWhite() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let c = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
        let logo = c.makeImage()!
        var page = Page(photos: [photo("logo")])
        page.look = .night; page.placed[0].slot = Slot(x: 40, y: 40, width: 160, height: 120)
        try await writePDF([page, Page()], to: url) { _, _ in logo }
        let ink = try Ink(url, page: 1)
        #expect(ink.isRed(60, 100) && ink.red(180, 100) > 0.97 && !ink.isRed(180, 100), "its right half is clear")
        #expect(ink.red(20, 100) < 0.2, "the paper stays dark")
        #expect(try PrintedFile(url).sheets[0].pictures.allSatisfy { !$0.isClear })
    }

    // MARK: The file as a whole

    @Test func aFileThatEndsTooSoonIsNotTaken() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        try await writePDF(try await pages(PrintFormat(.saal28)), to: url) { _, _ in Self.picture(400, 300) }
        #expect(isWhole(url, sheets: 2) && !isWhole(url, sheets: 3))
        let data = try Data(contentsOf: url)
        for part in [data.count - 40, data.count / 2, 9, 0] {
            try data.prefix(part).write(to: url)
            #expect(!isWhole(url, sheets: 2), "\(part) of \(data.count) bytes")
        }
        try FileManager.default.removeItem(at: url)
        #expect(!isWhole(url, sheets: 2))
    }

    /// Files are made on the Mac's own disk; the old ones may lie on another one, which macOS cannot swap them with directly.
    @Test func savingAgainOnAnotherDiskReplacesTheFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), image = folder.appending(path: "disk.dmg"), disk = folder.appending(path: "disk")
        try FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func hdiutil(_ words: [String]) throws -> Bool {
            let work = Process()
            work.executableURL = URL(filePath: "/usr/bin/hdiutil"); work.arguments = words
            work.standardOutput = FileHandle.nullDevice; work.standardError = FileHandle.nullDevice
            try work.run(); work.waitUntilExit()
            return work.terminationStatus == 0
        }
        /// macOS now and then calls a new disk image busy.
        func succeeds(_ words: [String]) async throws -> Bool {
            for _ in 0..<5 {
                if try hdiutil(words) { return true }
                try await Task.sleep(for: .seconds(2))
            }
            return false
        }
        let isMade = try await succeeds(["create", "-ov", "-size", "20m", "-fs", "HFS+", "-volname", "Photobook test", image.path])
        try #require(isMade)
        let isMounted = try await succeeds(["attach", image.path, "-nobrowse", "-mountpoint", disk.path])
        try #require(isMounted)
        defer { _ = try? hdiutil(["detach", disk.path, "-force"]) }
        let goal = disk.appending(path: "pages.pdf"), other = disk.appending(path: "cover.pdf")
        for count in [1, 2] {
            try await writePDF((0..<2 * count).map { _ in Page(title: "Lake") }, to: goal) { _, _ in Self.picture(4, 3) }
            #expect(isWhole(goal, sheets: count), "saved \(count) times")
        }
        // Two that belong together: when one of them is not there, both old ones stay.
        try Data("old".utf8).write(to: other)
        let draft = folder.appending(path: "new.pdf")
        try Data("new".utf8).write(to: draft)
        #expect(throws: (any Error).self) { try putInPlace([(draft, goal), (folder.appending(path: "missing.pdf"), other)]) }
        #expect(try isWhole(goal, sheets: 2) && Data(contentsOf: other) == Data("old".utf8))
        #expect(try Set(FileManager.default.contentsOfDirectory(atPath: disk.path).filter { !$0.hasPrefix(".") }) == ["pages.pdf", "cover.pdf"], "nothing is left lying there")
    }

    /// White paper in an HDR photo stays nearly white, and what is brighter than paper does not turn darker or dull.
    @Test(arguments: ["PQ", "HLG"]) func photosWithMoreLightThanPaperArePrintedAsBright(kind: String) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        // ITU-R BT.2100 and BT.2408: how the two standards write 203 and 1000 nits.
        let picture = try kind == "PQ" ? Self.bright(CGColorSpace.itur_2100_PQ, paper: 0.58, light: 0.752) : Self.bright(CGColorSpace.itur_2100_HLG, paper: 0.75, light: 1)
        var page = Page(photos: [photo("a")])
        page.placed[0].slot = Slot(x: 30, y: 40, width: 160, height: 120)
        try await writePDF([page, Page()], to: url) { _, _ in picture }
        let ink = try Ink(url, page: 1), bleed = PrintProduct.saal28.bleed, paper = ink.colour(bleed + 60, bleed + 100), light = ink.colour(bleed + 160, bleed + 100)
        #expect(paper.allSatisfy { (0.7...1).contains($0) }, "\(kind), white paper: \(paper)")
        #expect(zip(paper, light).allSatisfy { $1 > $0 - 0.01 }, "\(kind): paper \(paper), light \(light)")
        #expect(((paper.max() ?? 1) - (paper.min() ?? 0)) < 0.03, "\(kind), without a tint: \(paper)")
    }

    // MARK: Fonts

    /// Letters of the app's three languages.
    static let words = "Příliš žluťoučký kůň – Größe"

    func expectFonts(_ fonts: Set<String>, _ sheet: PrintedSheet, _ name: String) {
        #expect(Set(sheet.fonts.map(\.name)) == fonts, "\(name)")
        for font in sheet.fonts { #expect(font.isEmbedded, "\(name): \(font.name), \(font.kind)") }
    }
    func expectFontsInside(_ look: Look, _ style: TextStyle?) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let title = style?.face?.title ?? look.titleFont, text = style?.face?.text ?? look.textFont
        var page = Page(title: Self.words, text: Self.words, photos: [photo("a")])
        page.look = look; page.titleStyle = style; page.textStyle = style; page.captionStyle = style; page.placed[0].caption = Self.words
        page = try await PrintChecks.arranged(page)
        var notes: Set<String> = []
        for (i, kind) in Note.Kind.allCases.enumerated() {
            let note = Note(kind, Self.words, x: 40, y: 40 + Double(i) * 60, style: style)
            page.put(note); notes.insert(note.lettering(look).font)
        }
        try await writePDF([page, Page()], to: url) { _, _ in Self.picture(400, 300) }
        expectFonts(notes.union([title, text]), try PrintedFile(url).sheets[0], "page")

        var cover = Cover(year: 2026)
        cover.look = look; cover.title = Self.words; cover.subtitle = Self.words; cover.spine = Self.words; cover.text = Self.words
        cover.titleStyle = style; cover.subtitleStyle = style; cover.spineStyle = style; cover.textStyle = style
        try await writeCover(cover, pages: 26, to: url) { _, _ in Self.picture(400, 300) }
        expectFonts([title, text], try PrintedFile(url).sheets[0], "cover")
    }

    @Test(arguments: TextStyle.Face.allCases) func everyChosenFontIsInTheFile(face: TextStyle.Face) async throws { try await expectFontsInside(.white, TextStyle(face: face)) }
    @Test(arguments: Look.allCases) func theFontsOfEveryLookAreInTheFile(look: Look) async throws { try await expectFontsInside(look, nil) }

    // MARK: The version

    /// CEWE's guide says PDF 1.3. CoreGraphics decides the version itself: CGPDFContext.h has no key for it. So this only holds as long as
    /// nothing in the file needs more, and see-through colour is what would (PDF 1.4).
    @Test(arguments: PrintProduct.all) func everyFileIsPDF13WithNothingSeeThrough(product: PrintProduct) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        func expect13(_ name: String) throws {
            let file = try PrintedFile(url)
            #expect(file.header == "%PDF-1.3" && (file.catalogVersion ?? "1.3") == "1.3", "\(name): \(file.header), \(file.catalogVersion ?? "-")")
            for sheet in file.sheets { #expect(sheet.clear.isEmpty && !sheet.pictures.contains(where: \.isClear), "\(name): \(sheet.clear)") }
        }
        let format = Self.format(product, pages: 4)
        var pages = try await pages(format)
        for i in pages.indices {  // on paper, over photos, and one over the other
            for (n, kind) in Note.Kind.allCases.enumerated() { pages[i].put(Note(kind, "Lunch with a view", x: 30, y: 30 + Double(n) * 12, turn: 0.2)) }
        }
        try await writePDF(pages, to: url, format: format) { _, _ in Self.picture(400, 300) }
        try expect13("pages")
        let count = product.ownPages.lowerBound
        var cover = Cover(year: 2026)
        cover.choose(product); cover.template = Self.format(product, pages: count).sizes; cover.front = .init(photo("front"))
        cover.back = .init(photo("back")); cover.subtitle = "Anna & friends"; cover.text = "Twelve months"
        for design in Cover.Design.allCases {
            cover.design = design
            try await writeCover(cover, pages: count, to: url) { _, _ in Self.picture(400, 300) }
            try expect13("cover, \(design)")
        }
    }

    /// An emoji is one key away in every text, and Apple's font draws it as a small picture with see-through edges.
    @Test func anEmojiIsPrintedAndNothingInItIsSeeThrough() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        func expectOpaque(_ name: String) throws {
            let file = try PrintedFile(url)
            #expect(file.header == "%PDF-1.3" && (file.catalogVersion ?? "1.3") == "1.3", "\(name): \(file.header), \(file.catalogVersion ?? "-")")
            for sheet in file.sheets { #expect(sheet.clear.isEmpty && !sheet.pictures.contains(where: \.isClear) && sheet.unread.isEmpty, "\(name): \(sheet.clear), unread: \(sheet.unread)") }
        }
        // One at a time, so that the heart that is missing or see-through has a name. The photos are white: the only red is the heart's.
        for place in ["title", "text", "caption", "note"] {
            var page = Page(photos: [photo("a")])
            switch place {
            case "title": page.title = "We ❤️ it"
            case "text": page.text = "We ❤️ it"
            case "caption": page.placed[0].caption = "We ❤️ it"
            default: page.put(Note(.paper, "We ❤️ it", x: 100, y: 120))  // over the photo
            }
            page = try await PrintChecks.arranged(page)
            try await writePDF([page, Page()], to: url) { _, _ in Self.white }
            try expectOpaque(place)
            #expect(try Ink(url, page: 1).hasRed, "\(place): the heart is there")
        }
        var cover = Cover(year: 2026)
        cover.title = "We ❤️ it"; cover.spine = "2026"
        try await writeCover(cover, pages: 26, to: url) { _, _ in Self.white }
        try expectOpaque("cover")
        #expect(try Ink(url, page: 1).hasRed, "cover: the heart is there")
    }

    /// The emoji of a print file is cut out instead of see-through: at the same place, in the same colours and without a box around it.
    @Test func anEmojiLooksInPrintAsOnTheScreen() throws {
        let w = 1200, h = 400
        func drawn(isPrint: Bool) throws -> [UInt8] {
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            try pixels.withUnsafeMutableBytes { raw in
                let c = try #require(CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                               space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
                c.setFillColor(CGColor(srgbRed: 0.3, green: 0.6, blue: 0.9, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
                c.scaleBy(x: 8, y: 8)
                PageText.draw("We ❤️ it", font: Lettering(Look.white.textFont, align: .center), size: 24, ink: Look.white.ink, in: CGRect(x: 5, y: 5, width: 140, height: 40), isPrint: isPrint, c)
            }
            return pixels
        }
        let screen = try drawn(isPrint: false), print = try drawn(isPrint: true)
        let starts = Array(stride(from: 0, to: screen.count, by: 4))
        func red(_ pixels: [UInt8]) -> Int { starts.filter { pixels[$0] > 204 && pixels[$0 + 1] < 77 }.count }
        func differs(_ at: Int) -> Bool {
            for i in at..<at + 3 where abs(Int(screen[i]) - Int(print[i])) > 64 { return true }
            return false
        }
        let hearts = (red(screen), red(print)), different = starts.filter(differs).count
        #expect(hearts.0 > 1000 && abs(hearts.0 - hearts.1) < hearts.0 / 10, "red pixels: \(hearts)")
        // Only soft edges may differ. The heart is about 190 pixels wide and high: missing, moved or in a box it would be many more.
        #expect(different < 3000, "\(different) pixels differ")
    }

    /// Pixels that are half there or more become full, the rest takes a colour from beside them.
    @Test func aPictureWithSoftEdgesBecomesFullColours() {
        let none: [UInt8] = [0, 0, 0, 0], faint: [UInt8] = [20, 0, 0, 25], half: [UInt8] = [128, 0, 0, 128], blue: [UInt8] = [0, 0, 200, 255]
        var pixels: [UInt8] = [none, none, none, none, faint, half, blue, none].flatMap { $0 }
        let parts = PageText.makeOpaque(&pixels, width: 4)
        #expect(parts.map(\.row) == [1] && parts.map(\.columns) == [1..<3])
        let row: [UInt8] = [255, 0, 0, 255, 255, 0, 0, 255, 0, 0, 200, 255, 0, 0, 200, 255]
        #expect(pixels == row + row)
        var empty = [UInt8](repeating: 0, count: 16)
        #expect(PageText.makeOpaque(&empty, width: 2).isEmpty)
    }

    /// Its shapes are as many as on the screen, but each in a full colour.
    @Test(arguments: [Note.Kind.paper, .bubble]) func theShadowOfANoteIsMadeOfFullColours(kind: Note.Kind) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var page = Page()
        page.put(Note(kind, "Lunch with a view", x: 300, y: 300, turn: 0.2))
        try await writePDF([page, Page()], to: url) { _, _ in Self.picture(4, 3) }
        let file = try PrintedFile(url), sheet = file.sheets[0]
        expectOnlyBleedOutsideTheTrim(sheet, "\(kind)")
        #expect(sheet.clear.isEmpty && file.header == "%PDF-1.3", "\(file.header): \(sheet.clear)")
        #expect(sheet.fills.count > 14, "the shadow is there: \(sheet.fills.count) shapes")
    }

    // MARK: Cover

    @Test(arguments: PrintProduct.all) func theCoverIsBackSpineAndFrontWithBleed(product: PrintProduct) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let range = product.ownPages
        for count in [range.lowerBound, range.lowerBound + 32, range.lowerBound + 72, range.upperBound] {
            let format = Self.format(product, pages: count), name = "\(product.id), \(count) pages"
            var cover = Cover(year: 2026)
            cover.choose(product); cover.template = format.sizes; cover.look = .warm
            cover.front = .init(photo("front")); cover.back = .init(photo("back")); cover.subtitle = "Anna & friends"; cover.text = "Twelve months"
            try await writeCover(cover, pages: count, to: url) { _, _ in Self.picture(400, 300) }
            let file = try PrintedFile(url), sheet = try #require(file.sheets.first)
            #expect(file.sheets.count == 1)

            // The printer's own numbers, not `CoverSheet`'s.
            let size: (width: Double, height: Double, spine: Double, bleedX: Double, bleedY: Double)
            if let sizes = format.sizes {
                size = (sizes.coverWidth + 2 * sizes.coverBleed, sizes.coverHeight + 2 * sizes.coverBleed, sizes.spine, sizes.coverBleed, sizes.coverBleed)
            } else {
                let table = try #require(product.covers), row = try #require(table.rows.last { $0[0] <= count + product.emptyPages })
                size = (Double(row[1]) * table.mm, Double(table.height) * table.mm, Double(row[2]) * table.mm, Double(table.bleedX) * table.mm, Double(table.bleedY) * table.mm)
            }
            #expect(near(sheet.width, size.width) && near(sheet.height, size.height), "\(name): \(sheet.width) x \(sheet.height)")
            #expect(near(sheet.trim.minX, size.bleedX) && near(sheet.width - sheet.trim.maxX, size.bleedX), "\(name): \(sheet.trim)")
            #expect(near(sheet.trim.minY, size.bleedY) && near(sheet.height - sheet.trim.maxY, size.bleedY), "\(name): \(sheet.trim)")

            // The photo fills the front with its bleed, so its left edge is where the spine ends.
            let front = try #require(sheet.pictures.first).box, back = try #require(sheet.pictures.last).box, wide = page(format).width
            #expect(sheet.pictures.count == 2 && near(front.maxX, sheet.width) && near(front.minY, 0) && near(front.maxY, sheet.height), "\(name): \(front)")
            let spine = 2 * Double(front.minX) - sheet.width, side = Double(sheet.trim.maxX - front.minX)
            #expect(near(spine, size.spine), "\(name): spine \(spine)")
            #expect(near(2 * size.bleedX + 2 * side + spine, sheet.width), "\(name): back, spine and front")
            #expect((0...8).contains(side - wide), "\(name): a side is a little wider than a page, \(side)")
            #expect(back.minX > sheet.trim.minX && Double(back.maxX) < Double(front.minX) - spine, "\(name): \(back)")
            #expect(sheet.texts.contains { abs(Double($0.x) - sheet.width / 2) < size.spine / 2 }, "\(name): the words on the spine")
            expectOnlyBleedOutsideTheTrim(sheet, name)
        }
    }
}

// MARK: Reading a PDF

/// A PDF as it was written, for asking what is in it.
struct PrintedFile {
    /// The first 8 letters, "%PDF-1.3", and what the catalog says instead, if it does.
    let header: String, catalogVersion: String?
    let sheets: [PrintedSheet]
    init(_ url: URL) throws {
        header = String(decoding: try Data(contentsOf: url).prefix(8), as: UTF8.self)
        let file = try #require(CGPDFDocument(url as CFURL))
        catalogVersion = file.catalog.flatMap { PDFRead.name($0, "Version") }
        var sheets: [PrintedSheet] = []
        for i in 0..<file.numberOfPages { sheets.append(PrintedSheet(try #require(file.page(at: i + 1)))) }
        self.sheets = sheets
    }
}

/// One sheet: its boxes, and everything drawn on it in order. All places are in real mm from its top left.
final class PrintedSheet {
    struct Picture {
        /// What shows of it.
        let box: CGRect
        /// Where all of it was put, also what is clipped off.
        let whole: CGRect
        /// Across and down, at the printed size.
        let dpi: [Double]
        let space: String
        /// With a mask, so that something behind it shows.
        let isClear: Bool
    }
    struct Font: Hashable { let name, kind: String, isEmbedded: Bool }

    private(set) var pictures: [Picture] = []
    /// What shows of each filled or stroked shape.
    private(set) var fills: [CGRect] = []
    /// Where a run of letters begins.
    private(set) var texts: [CGPoint] = []
    private(set) var fonts: Set<Font> = []
    /// Colour spaces of everything but photos.
    private(set) var spaces: Set<String> = []
    /// Everything see-through.
    private(set) var clear: [String] = []
    /// Ways to draw that are not followed here.
    private(set) var unread: [String] = []

    private struct State { var matrix = CGAffineTransform.identity, clip: CGRect, font: Font? = nil }
    private let media: CGRect, trimBox: CGRect, bleedBox: CGRect
    private var state: State, saved: [State] = [], path: [CGPoint] = [], isClipping = false
    private var line = CGAffineTransform.identity, leading: CGFloat = 0

    var width: Double { Double(mm(media).width) }
    var height: Double { Double(mm(media).height) }
    var trim: CGRect { mm(trimBox) }
    var bleed: CGRect { mm(bleedBox) }

    init(_ page: CGPDFPage) {
        media = page.getBoxRect(.mediaBox); trimBox = page.getBoxRect(.trimBox); bleedBox = page.getBoxRect(.bleedBox)
        state = State(clip: media)
        scan(page)
    }

    private func mm(_ box: CGRect) -> CGRect {
        let k: CGFloat = 25.4 / 72
        return CGRect(x: (box.minX - media.minX) * k, y: (media.maxY - box.maxY) * k, width: box.width * k, height: box.height * k)
    }
    private func around(_ points: [CGPoint]) -> CGRect { points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) } }

    // One step each. The numbers lie on a stack, the last one on top.

    private func numbers(_ scanner: CGPDFScannerRef, _ count: Int) -> [CGFloat] {
        var all = [CGFloat](repeating: 0, count: count)
        for i in all.indices.reversed() {
            var number: CGPDFReal = 0
            if CGPDFScannerPopNumber(scanner, &number) { all[i] = number }
        }
        return all
    }
    private func matrix(_ scanner: CGPDFScannerRef) -> CGAffineTransform {
        let n = numbers(scanner, 6)
        return CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5])
    }
    private func name(_ scanner: CGPDFScannerRef) -> String? {
        var name: UnsafePointer<CChar>?
        return CGPDFScannerPopName(scanner, &name) ? name.map { String(cString: $0) } : nil
    }
    private func resource(_ kind: String, _ name: String, _ scanner: CGPDFScannerRef) -> CGPDFObjectRef? {
        CGPDFContentStreamGetResource(CGPDFScannerGetContentStream(scanner), kind, name)
    }

    private func concatenate(_ new: CGAffineTransform) { state.matrix = new.concatenating(state.matrix) }
    private func restore() { if let last = saved.popLast() { state = last } }
    private func add(_ scanner: CGPDFScannerRef, points: Int) {
        let n = numbers(scanner, points * 2)
        for i in 0..<points { path.append(CGPoint(x: n[2 * i], y: n[2 * i + 1]).applying(state.matrix)) }
    }
    private func addRect(_ scanner: CGPDFScannerRef) {
        let n = numbers(scanner, 4)
        for (x, y) in [(n[0], n[1]), (n[0] + n[2], n[1]), (n[0], n[1] + n[3]), (n[0] + n[2], n[1] + n[3])] { path.append(CGPoint(x: x, y: y).applying(state.matrix)) }
    }
    /// The end of a path. All clips of the app are straight rectangles, so the box around one is the clip; only an emoji is cut out along its edge, and its box is enough here.
    private func finish(painted: Bool) {
        let box = around(path), seen = box.intersection(state.clip)
        if painted, !seen.isNull { fills.append(mm(seen)) }
        if isClipping { state.clip = seen }
        path = []; isClipping = false
    }

    private func drawObject(_ scanner: CGPDFScannerRef) {
        guard let name = name(scanner), let object = resource("XObject", name, scanner), let stream = PDFRead.stream(object), let info = CGPDFStreamGetDictionary(stream),
              PDFRead.name(info, "Subtype") == "Image" else { return unread.append("an object that is no picture") }
        let m = state.matrix, whole = CGRect(x: 0, y: 0, width: 1, height: 1).applying(m), box = whole.intersection(state.clip)
        if box.isNull { return }
        let across = PDFRead.number(info, "Width") ?? 0, down = PDFRead.number(info, "Height") ?? 0
        pictures.append(Picture(box: mm(box), whole: mm(whole), dpi: [across * 72 / Double(hypot(m.a, m.b)), down * 72 / Double(hypot(m.c, m.d))],
                                space: PDFRead.object(info, "ColorSpace").map(PDFRead.space) ?? "none",
                                isClear: PDFRead.object(info, "SMask") != nil || PDFRead.object(info, "Mask") != nil))
    }
    private func setLook(_ scanner: CGPDFScannerRef) {
        guard let name = name(scanner), let object = resource("ExtGState", name, scanner), let info = PDFRead.dictionary(object) else { return unread.append("gs") }
        for key in ["ca", "CA"] { if let alpha = PDFRead.number(info, key), alpha < 1 { clear.append("\(key) \(alpha)") } }
        if let mask = PDFRead.object(info, "SMask"), PDFRead.dictionary(mask) != nil { clear.append("a soft mask") }
        if let blend = PDFRead.name(info, "BM"), blend != "Normal", blend != "Compatible" { clear.append(blend) }
    }
    private func setSpace(_ scanner: CGPDFScannerRef) {
        guard let name = name(scanner) else { return unread.append("cs") }
        spaces.insert(resource("ColorSpace", name, scanner).map(PDFRead.space) ?? name)
    }
    private func setFont(_ scanner: CGPDFScannerRef) {
        _ = numbers(scanner, 1)
        guard let name = name(scanner), let object = resource("Font", name, scanner), let font = PDFRead.dictionary(object) else { return unread.append("Tf") }
        // A font of pictures, which each letter draws anew: what is in them is as see-through as on the page itself.
        if PDFRead.name(font, "Subtype") == "Type3", let own = PDFRead.object(font, "Resources").flatMap(PDFRead.dictionary) { lookInside(own) }
        // A font of many letters has its real one inside.
        let real = PDFRead.object(font, "DescendantFonts").flatMap(PDFRead.first).flatMap(PDFRead.dictionary) ?? font
        let about = PDFRead.object(real, "FontDescriptor").flatMap(PDFRead.dictionary)
        let isEmbedded = ["FontFile", "FontFile2", "FontFile3"].contains { key in about.flatMap { PDFRead.object($0, key) }.flatMap(PDFRead.stream) != nil }
        // "ABCDEF+Didot" holds only the letters that are used.
        let base = PDFRead.name(font, "BaseFont") ?? "?"
        state.font = Font(name: base.split(separator: "+").last.map(String.init) ?? base, kind: PDFRead.name(font, "Subtype") ?? "?", isEmbedded: isEmbedded)
    }
    private func lookInside(_ resources: CGPDFDictionaryRef) {
        for object in PDFRead.all(resources, "XObject") {
            guard let info = PDFRead.stream(object).flatMap({ CGPDFStreamGetDictionary($0) }) else { continue }
            if PDFRead.object(info, "SMask") != nil || PDFRead.object(info, "Mask") != nil { clear.append("a picture in a letter") }
        }
        for object in PDFRead.all(resources, "ExtGState") {
            guard let info = PDFRead.dictionary(object) else { continue }
            for key in ["ca", "CA"] { if let alpha = PDFRead.number(info, key), alpha < 1 { clear.append("\(key) \(alpha) in a letter") } }
            if let mask = PDFRead.object(info, "SMask"), PDFRead.dictionary(mask) != nil { clear.append("a soft mask in a letter") }
        }
    }
    private func nextLine(_ x: CGFloat, _ y: CGFloat) { line = CGAffineTransform(translationX: x, y: y).concatenating(line) }
    private func write() {
        let at = mm(CGRect(origin: CGPoint.zero.applying(line).applying(state.matrix), size: .zero))
        texts.append(at.origin)
        if let font = state.font { fonts.insert(font) } else { unread.append("letters without a font") }
    }

    private static func me(_ info: UnsafeMutableRawPointer?) -> PrintedSheet { Unmanaged<PrintedSheet>.fromOpaque(info!).takeUnretainedValue() }

    private func scan(_ page: CGPDFPage) {
        let made: CGPDFOperatorTableRef? = CGPDFOperatorTableCreate()
        guard let table = made else { return unread.append("everything") }
        func on(_ name: String, _ step: @escaping CGPDFOperatorCallback) { CGPDFOperatorTableSetCallback(table, name, step) }
        on("q") { _, i in let me = PrintedSheet.me(i); me.saved.append(me.state) }
        on("Q") { _, i in PrintedSheet.me(i).restore() }
        on("cm") { s, i in let me = PrintedSheet.me(i); me.concatenate(me.matrix(s)) }
        on("gs") { s, i in PrintedSheet.me(i).setLook(s) }

        for name in ["m", "l"] { on(name) { s, i in PrintedSheet.me(i).add(s, points: 1) } }
        for name in ["v", "y"] { on(name) { s, i in PrintedSheet.me(i).add(s, points: 2) } }
        on("c") { s, i in PrintedSheet.me(i).add(s, points: 3) }
        on("re") { s, i in PrintedSheet.me(i).addRect(s) }
        for name in ["W", "W*"] { on(name) { _, i in PrintedSheet.me(i).isClipping = true } }
        on("n") { _, i in PrintedSheet.me(i).finish(painted: false) }
        for name in ["f", "F", "f*", "S", "s", "B", "B*", "b", "b*"] { on(name) { _, i in PrintedSheet.me(i).finish(painted: true) } }

        for name in ["cs", "CS"] { on(name) { s, i in PrintedSheet.me(i).setSpace(s) } }
        for name in ["rg", "RG"] { on(name) { _, i in PrintedSheet.me(i).spaces.insert("DeviceRGB") } }
        for name in ["k", "K"] { on(name) { _, i in PrintedSheet.me(i).spaces.insert("DeviceCMYK") } }
        for name in ["g", "G"] { on(name) { _, i in PrintedSheet.me(i).spaces.insert("DeviceGray") } }

        on("BT") { _, i in PrintedSheet.me(i).line = .identity }
        on("Tm") { s, i in let me = PrintedSheet.me(i); me.line = me.matrix(s) }
        on("TL") { s, i in let me = PrintedSheet.me(i); me.leading = me.numbers(s, 1)[0] }
        on("Td") { s, i in let me = PrintedSheet.me(i), n = me.numbers(s, 2); me.nextLine(n[0], n[1]) }
        on("TD") { s, i in let me = PrintedSheet.me(i), n = me.numbers(s, 2); me.leading = -n[1]; me.nextLine(n[0], n[1]) }
        on("T*") { _, i in let me = PrintedSheet.me(i); me.nextLine(0, -me.leading) }
        on("Tf") { s, i in PrintedSheet.me(i).setFont(s) }
        for name in ["Tj", "TJ"] { on(name) { _, i in PrintedSheet.me(i).write() } }

        on("Do") { s, i in PrintedSheet.me(i).drawObject(s) }
        on("sh") { _, i in PrintedSheet.me(i).unread.append("sh") }
        on("EI") { _, i in PrintedSheet.me(i).unread.append("EI") }
        on("'") { _, i in PrintedSheet.me(i).unread.append("'") }
        on("\"") { _, i in PrintedSheet.me(i).unread.append("\"") }

        let content = CGPDFContentStreamCreateWithPage(page), scanner = CGPDFScannerCreate(content, table, Unmanaged.passUnretained(self).toOpaque())
        if !CGPDFScannerScan(scanner) { unread.append("the rest of the sheet") }
        CGPDFScannerRelease(scanner); CGPDFContentStreamRelease(content); CGPDFOperatorTableRelease(table)
    }
}

/// CoreGraphics' C functions for what is inside a PDF, one answer each.
private enum PDFRead {
    static func object(_ d: CGPDFDictionaryRef, _ key: String) -> CGPDFObjectRef? { var v: CGPDFObjectRef?; return CGPDFDictionaryGetObject(d, key, &v) ? v : nil }
    static func number(_ d: CGPDFDictionaryRef, _ key: String) -> Double? { var v: CGPDFReal = 0; return CGPDFDictionaryGetNumber(d, key, &v) ? Double(v) : nil }
    static func name(_ d: CGPDFDictionaryRef, _ key: String) -> String? { object(d, key).flatMap(name) }

    static func name(_ o: CGPDFObjectRef) -> String? { var v: UnsafePointer<CChar>?; return CGPDFObjectGetValue(o, .name, &v) ? v.map { String(cString: $0) } : nil }
    static func dictionary(_ o: CGPDFObjectRef) -> CGPDFDictionaryRef? { var v: CGPDFDictionaryRef?; return CGPDFObjectGetValue(o, .dictionary, &v) ? v : nil }
    static func stream(_ o: CGPDFObjectRef) -> CGPDFStreamRef? { var v: CGPDFStreamRef?; return CGPDFObjectGetValue(o, .stream, &v) ? v : nil }
    static func array(_ o: CGPDFObjectRef) -> CGPDFArrayRef? { var v: CGPDFArrayRef?; return CGPDFObjectGetValue(o, .array, &v) ? v : nil }
    static func at(_ i: Int, _ a: CGPDFArrayRef) -> CGPDFObjectRef? { var v: CGPDFObjectRef?; return CGPDFArrayGetObject(a, i, &v) ? v : nil }
    /// Everything in a dictionary that lies in this one.
    static func all(_ d: CGPDFDictionaryRef, _ key: String) -> [CGPDFObjectRef] {
        guard let inner = object(d, key).flatMap(dictionary) else { return [] }
        var found: [CGPDFObjectRef] = []
        CGPDFDictionaryApplyBlock(inner, { _, value, _ in
            let object: CGPDFObjectRef? = value
            if let object { found.append(object) }
            return true
        }, nil)
        return found
    }
    static func first(_ o: CGPDFObjectRef) -> CGPDFObjectRef? { array(o).flatMap { at(0, $0) } }

    /// "sRGB" for its own profile, otherwise what it is.
    static func space(_ o: CGPDFObjectRef) -> String {
        if let name = name(o) { return name }
        guard let parts = array(o), let kind = at(0, parts).flatMap({ name($0) }) else { return "unknown" }
        guard kind == "ICCBased", let profile = at(1, parts).flatMap(stream) else { return kind }
        var format = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(profile, &format) else { return "a profile that cannot be read" }
        guard let red = red([UInt8](data as Data)) else { return "a profile without red" }
        // Where sRGB's red is in every sRGB profile; Display P3 has 0.515, 0.241, -0.001.
        return zip(red, [0.436, 0.2225, 0.0139]).allSatisfy { abs($0 - $1) < 0.004 } ? "sRGB" : "a profile with red at \(red)"
    }
    /// The tag rXYZ of an ICC profile: after 128 bytes comes the number of tags, then for each its name, where it is and how long.
    private static func red(_ profile: [UInt8]) -> [Double]? {
        func word(_ at: Int) -> UInt32? { at >= 0 && at + 4 <= profile.count ? profile[at..<at + 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) } : nil }
        guard let count = word(128), count < 200 else { return nil }
        for i in 0..<Int(count) where word(132 + 12 * i) == 0x7258_595A {
            guard let start = word(136 + 12 * i).map({ Int($0) }), let x = word(start + 8), let y = word(start + 12), let z = word(start + 16) else { return nil }
            return [x, y, z].map { Double(Int32(bitPattern: $0)) / 65536 }
        }
        return nil
    }
}
