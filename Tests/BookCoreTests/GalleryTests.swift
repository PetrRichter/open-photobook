import Foundation
import Testing
@testable import BookCore

#if DEBUG || CHECKS
/// What always holds for the pages that `./check.sh Gallery` draws, here with the shapes of phone photos in place of real ones.
@Suite struct LayoutGallery {
    static let mixes = GalleryPage.mixes + GalleryPage.real(AutomaticLayout.shapes.map { (Int($0 * 3000), 3000) })

    /// 10 to 12 photos take most of the time in a test, so they are tried only where they have the least room. The check draws them all.
    @Test(arguments: GalleryPage.counts) func automaticPagesAreWellMade(count: Int) async throws {
        for product in GalleryPage.products where count < 10 || product.shape == .landscape {
            for mix in Self.mixes { for kind in GalleryPage.Kind.allCases where count < 10 || kind == .words {
                guard let made = GalleryPage(product, mix, kind, count: count) else { continue }
                let page = try await made.laidOut(by: TreeLayouter()), what: Comment = "\(product.shape) \(mix.name) \(kind) \(count)"
                #expect(page.placed.map(\.photo) == made.page.placed.map(\.photo) && !page.needsLayout, what)
                #expect(page.tall == PrintFormat(product).pageHeight ?? PageSize.trim, what)
                #expect(page.isInsidePaper && !page.hasOverlaps, what)
                #expect(!page.hasTinyPhotos, "\(what): \(page.unevenness), \(page.shortestSide) mm")
                if let favourite = made.favourite, made.isAlike { #expect(!page.isSmallest(favourite), what) }
            } }
        }
    }

    /// Among photos of other shapes a favourite can still end up the smallest, but seldom, and as a rule it gains.
    @Test func favouritesAreSeldomTheSmallest() async throws {
        var pages = 0, smallest = 0, gain = 0.0
        for product in GalleryPage.products { for mix in Self.mixes { for count in 3...8 {
            let made = try #require(GalleryPage(product, mix, .favourite, count: count)), favourite = count - 1
            let page = try await made.laidOut(by: TreeLayouter()), plain = try await made.page.laidOut(by: TreeLayouter())
            pages += 1; gain += log2(page.sizes[favourite] / plain.sizes[favourite])
            if page.isSmallest(favourite) { smallest += 1 }
        } } }
        #expect(smallest * 10 < pages, "\(smallest) of \(pages)")
        #expect(gain / Double(pages) > 0.1, "\(gain / Double(pages))")
    }

    @Test func theSamePagesEveryTime() async throws {
        #expect(Set(GalleryPage.products.map(\.shape)).count == 3 && GalleryPage.products.map(\.shape.rawValue) == GalleryPage.products.map(\.shape.rawValue).sorted())
        let made = (0..<2).map { _ in GalleryPage(.saal28x19, Self.mixes[6], .words, count: 6)!.page.placed }
        #expect(made[0] == made[1])
        #expect(GalleryPage.real([]).isEmpty && GalleryPage(.saal28, Self.mixes[0], .favourite, count: 1) == nil)
    }
}
#endif
