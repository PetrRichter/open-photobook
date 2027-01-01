import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BookCore

/// What Apple's analysis says of drawn pictures, held against the limits that were measured on real photos.
@Suite struct WhatTheAnalysisSays {
    private static func drawing(_ draw: (CGContext) -> Void) throws -> CGImage {
        let c = try #require(CGContext(data: nil, width: 600, height: 450, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        draw(c)
        return try #require(c.makeImage())
    }
    private static func colour(_ red: Double, _ green: Double, _ blue: Double) -> CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }

    /// Mountains over a lake, with the sun.
    private static func mountains() throws -> CGImage {
        try drawing { c in
            c.setFillColor(colour(0.55, 0.75, 0.95)); c.fill(CGRect(x: 0, y: 0, width: 600, height: 450))
            c.setFillColor(colour(1, 0.9, 0.5)); c.fillEllipse(in: CGRect(x: 440, y: 330, width: 70, height: 70))
            let peaks: [(x: Double, high: Double, dark: Double)] = [(120, 230, 0.45), (300, 290, 0.35), (480, 210, 0.4)]
            for (x, high, dark) in peaks {
                c.setFillColor(colour(dark, dark + 0.05, dark + 0.15))
                c.move(to: CGPoint(x: x - 190, y: 110)); c.addLine(to: CGPoint(x: x, y: 110 + high)); c.addLine(to: CGPoint(x: x + 190, y: 110)); c.fillPath()
            }
            c.setFillColor(colour(0.1, 0.35, 0.5)); c.fill(CGRect(x: 0, y: 0, width: 600, height: 115))
        }
    }
    /// A board of black and white fields with red pieces on it.
    private static func board() throws -> CGImage {
        try drawing { c in
            for row in 0..<6 { for column in 0..<8 {
                c.setFillColor((row + column).isMultiple(of: 2) ? colour(0.05, 0.05, 0.05) : colour(0.95, 0.95, 0.95)); c.fill(CGRect(x: column * 75, y: row * 75, width: 75, height: 75))
                if (row * 3 + column).isMultiple(of: 5) { c.setFillColor(colour(0.8, 0.1, 0.1)); c.fillEllipse(in: CGRect(x: column * 75 + 12, y: row * 75 + 12, width: 50, height: 50)) }
            } }
        }
    }
    /// The same picture in another file, every pixel as it was. Not a JPEG: its traces are lost in a photo, but in a drawing of a few flat colours they are the only
    /// fine structure there is, and Vision put such a copy 0.31 away (macOS 26 at GitHub). What a JPEG does to a photo only photos can tell; the limits come from them.
    private static func savedAgain(_ image: CGImage) throws -> CGImage {
        let data = NSMutableData(), out = try #require(CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(out, image, nil)
        #expect(CGImageDestinationFinalize(out))
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    @Test func aCopyIsTheSamePictureAndAnotherOneIsNot() async throws {
        let one = try Self.mountains(), a = try await PhotoAnalysis.of(one), copy = try await PhotoAnalysis.of(try Self.savedAgain(one)), other = try await PhotoAnalysis.of(try Self.board())
        let near = try #require(a.distance(to: copy)), far = try #require(a.distance(to: other))
        #expect(near < samePictureLimit, "\(near)")
        #expect(far > sameSceneLimit, "\(far)")
    }

    /// Vision counts from the bottom: a face near the top has a large y there and a small one in the book.
    @Test func aBoxNearTheTopStaysThere() {
        let box = PhotoSubject.fromTop(CGRect(x: 0.1, y: 0.7, width: 0.2, height: 0.25))
        let found: [Double] = [box.minX, box.minY, box.width, box.height], wanted: [Double] = [0.1, 0.05, 0.2, 0.25]
        #expect(zip(found, wanted).allSatisfy { abs($0 - $1) < 1e-9 }, "\(box)")
    }
}
