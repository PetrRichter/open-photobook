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

    /// The page comes first: where a larger place would leave much more paper empty the favourite keeps its own, and so is now and then the smallest.
    @Test func favouritesGainWhereThePageStaysAsGood() async throws {
        var pages = 0, smallest = 0, gain = 0.0
        for product in GalleryPage.products { for mix in Self.mixes { for count in 3...8 {
            let made = try #require(GalleryPage(product, mix, .favourite, count: count)), favourite = count - 1
            let page = try await made.laidOut(by: TreeLayouter()), plain = try await made.page.laidOut(by: TreeLayouter())
            pages += 1; gain += log2(page.sizes[favourite] / plain.sizes[favourite])
            if page.isSmallest(favourite) { smallest += 1 }
            #expect(page.sizes[favourite] > plain.sizes[favourite] * 0.999 && page.covered > plain.covered * 0.899, "\(product.shape) \(mix.name) \(count)")
        } } }
        #expect(smallest * 20 < pages, "\(smallest) of \(pages)")
        #expect(gain / Double(pages) > 0.5, "half as large again, or \(exp2(gain / Double(pages)))")
    }

    /// Pages looked at: beside a wide photo below the other two, the upright one could be twice as large, on a page only half full.
    @Test func aFavouriteDoesNotEmptyThePage() async throws {
        for product in [PrintProduct.saal28, .saal21x28] { for name in ["one panorama", "one 16:9"] {
            let made = try #require(GalleryPage(product, Self.mixes.first { $0.name == name }!, .favourite, count: 3))
            #expect(try await made.laidOut(by: TreeLayouter()).sizes == made.page.laidOut(by: TreeLayouter()).sizes, "\(product.shape) \(name)")
        } }
    }

    /// One must not pay for the other.
    @Test func noneOfSeveralFavouritesIsSmallerForIt() async throws {
        for product in GalleryPage.products { for mix in Self.mixes { for count in 5...7 {
            let page = try #require(GalleryPage(product, mix, .plain, count: count)).page, plain = try await page.laidOut(by: TreeLayouter())
            for favourites in [[0, count - 1], [1, 2], [0, 2, 3]] {
                let marked = try await page.laidOut(by: TreeLayouter(), favourites: Set(favourites.map { page.placed[$0].id }))
                #expect(favourites.allSatisfy { marked.sizes[$0] > plain.sizes[$0] * 0.999 } && marked.covered > plain.covered * 0.899 && marked.shortestSide > 15, "\(product.shape) \(mix.name) \(count) \(favourites)")
            }
        } } }
    }

    @Test func theSamePagesEveryTime() async throws {
        #expect(Set(GalleryPage.products.map(\.shape)).count == 3 && GalleryPage.products.map(\.shape.rawValue) == GalleryPage.products.map(\.shape.rawValue).sorted())
        let made = (0..<2).map { _ in GalleryPage(.saal28x19, Self.mixes[6], .words, count: 6)!.page.placed }
        #expect(made[0] == made[1])
        #expect(GalleryPage.real([]).isEmpty && GalleryPage(.saal28, Self.mixes[0], .favourite, count: 1) == nil)
    }
}
#endif
