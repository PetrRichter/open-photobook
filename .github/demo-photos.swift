// Paints a year of pictures for the window checks at GitHub: swiftc -O demo-photos.swift -o demo-photos && ./demo-photos <folder>
// The repository holds no photos and the app never ships made-up ones; these exist only on the machine that runs the checks.
// Layout as check.sh wants it: <year>/<number>-<Month>/<Album>/<photo>.jpeg, a camera roll and one or two trips a month,
// with dates in EXIF, several shapes, and now and then two shots that are nearly the same.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Dice { var state: UInt64; mutating func next() -> Double { state = state &* 6364136223846793005 &+ 1442695040888963407; return Double(state >> 33) / Double(1 << 31) } }

let root = URL(filePath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "demo")
let year = 2025
let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
let trips = [["Skiing"], ["Carnival"], ["Prague"], ["Easter at the Lake", "Zoo"], ["Hike"], ["Copenhagen"], ["Zermatt", "Dubrovnik by the Sea"], ["Camping"],
             ["Vineyards"], ["Autumn Forest"], ["Lanterns"], ["Christmas Market", "First Snow"]]
let shapes: [(Int, Int)] = [(2400, 1800), (2400, 1800), (1800, 2400), (2400, 1600), (1600, 2400), (2400, 1350), (2000, 2000), (3000, 1200)]
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func colour(_ hue: Double, _ saturation: Double, _ light: Double) -> CGColor {
    let c = (1 - abs(2 * light - 1)) * saturation, h = (hue.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
    let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = light - c / 2
    let (r, g, b): (Double, Double, Double) = h < 1 ? (c, x, 0) : h < 2 ? (x, c, 0) : h < 3 ? (0, c, x) : h < 4 ? (0, x, c) : h < 5 ? (x, 0, c) : (c, 0, x)
    return CGColor(colorSpace: space, components: [r + m, g + m, b + m, 1])!
}

/// A sky, a sun, three ridges of hills, water or a meadow, and something standing in front: enough for layouts and crops to have a subject.
func paint(width: Int, height: Int, hue: Double, seed: UInt64, shift: Double) -> CGImage {
    var dice = Dice(state: seed)
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let w = Double(width), h = Double(height)
    let sky = CGGradient(colorsSpace: space, colors: [colour(hue + 0.55, 0.55, 0.45 + 0.2 * dice.next()), colour(hue + 0.08, 0.7, 0.8)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(sky, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: h * 0.35), options: [.drawsAfterEndLocation])
    let sun = CGPoint(x: w * (0.15 + 0.7 * dice.next()) + shift, y: h * (0.6 + 0.25 * dice.next())), size = h * (0.05 + 0.06 * dice.next())
    c.setFillColor(colour(hue + 0.1, 0.9, 0.9)); c.fillEllipse(in: CGRect(x: sun.x - size, y: sun.y - size, width: 2 * size, height: 2 * size))
    for ridge in 0..<3 {
        let base = h * (0.5 - 0.13 * Double(ridge)), a = h * (0.05 + 0.08 * dice.next()), f = 1.5 + 3 * dice.next(), p = 6 * dice.next()
        c.beginPath(); c.move(to: CGPoint(x: 0, y: 0))
        for step in 0...80 { let x = w * Double(step) / 80; c.addLine(to: CGPoint(x: x, y: base + a * sin(f * (x + shift) / w * .pi + p) + a * 0.4 * sin(3.7 * f * x / w + p))) }
        c.addLine(to: CGPoint(x: w, y: 0)); c.closePath()
        c.setFillColor(colour(hue + 0.3 + 0.04 * Double(ridge), 0.35 + 0.1 * Double(ridge), 0.55 - 0.13 * Double(ridge))); c.fillPath()
    }
    let ground = CGGradient(colorsSpace: space, colors: [colour(hue + 0.33, 0.5, 0.3), colour(hue + 0.25, 0.55, 0.45)] as CFArray, locations: [0, 1])!
    c.saveGState(); c.clip(to: CGRect(x: 0, y: 0, width: w, height: h * 0.2)); c.drawLinearGradient(ground, start: .zero, end: CGPoint(x: 0, y: h * 0.2), options: []); c.restoreGState()
    // The subject: a house, a tree or a figure, somewhere off the middle.
    let at = CGPoint(x: w * (0.2 + 0.6 * dice.next()) + shift, y: h * 0.16), big = min(w, h) * (0.12 + 0.12 * dice.next())
    switch Int(dice.next() * 3) {
    case 0:
        c.setFillColor(colour(hue + 0.02, 0.5, 0.75)); c.fill(CGRect(x: at.x - big / 2, y: at.y, width: big, height: big * 0.7))
        c.beginPath(); c.move(to: CGPoint(x: at.x - big * 0.6, y: at.y + big * 0.7)); c.addLine(to: CGPoint(x: at.x, y: at.y + big * 1.2)); c.addLine(to: CGPoint(x: at.x + big * 0.6, y: at.y + big * 0.7)); c.closePath()
        c.setFillColor(colour(hue, 0.7, 0.4)); c.fillPath()
    case 1:
        c.setFillColor(colour(0.08, 0.5, 0.25)); c.fill(CGRect(x: at.x - big * 0.06, y: at.y, width: big * 0.12, height: big * 0.8))
        c.setFillColor(colour(hue + 0.35, 0.6, 0.35)); c.fillEllipse(in: CGRect(x: at.x - big * 0.45, y: at.y + big * 0.5, width: big * 0.9, height: big * 0.9))
    default:
        c.setFillColor(colour(hue + 0.6, 0.6, 0.45)); c.fill(CGRect(x: at.x - big * 0.14, y: at.y, width: big * 0.28, height: big * 0.6))
        c.setFillColor(colour(0.07, 0.45, 0.72)); c.fillEllipse(in: CGRect(x: at.x - big * 0.13, y: at.y + big * 0.6, width: big * 0.26, height: big * 0.26))
    }
    return c.makeImage()!
}

func save(_ image: CGImage, to url: URL, taken: Date) {
    let stamp = DateFormatter(); stamp.dateFormat = "yyyy:MM:dd HH:mm:ss"; stamp.timeZone = TimeZone(identifier: "UTC"); stamp.locale = Locale(identifier: "en_US_POSIX")
    let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: 0.85,
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: stamp.string(from: taken)]] as CFDictionary)
    guard CGImageDestinationFinalize(out) else { fatalError("Could not write \(url.path)") }
}

var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
var dice = Dice(state: 20250101), count = 0
for (m, name) in months.enumerated() {
    let month = root.appending(path: "\(year)/\(m + 1)-\(name)")
    let albums = [("Camera Roll", 26, 1, 27)] + trips[m].enumerated().map { ($1, 9 + 2 * $0, 8 + 9 * $0, 3 + $0) }  // name, photos, first day, days
    for (a, (album, photos, first, days)) in albums.enumerated() {
        let folder = month.appending(path: album)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let hue = Double(m) / 12 + 0.21 * Double(a)
        for i in 0..<photos {
            let (w, h) = shapes[Int(dice.next() * Double(shapes.count))], seed = UInt64(m * 10_000 + a * 1_000 + i), twin = i % 9 == 8
            let day = first + i * days / photos, taken = calendar.date(from: DateComponents(year: year, month: m + 1, day: day, hour: 9 + i % 9, minute: (i * 7) % 60))!
            // Every ninth is the shot before it again, a moment later and a step to the side.
            let image = twin ? paint(width: w, height: h, hue: hue + 0.03 * Double(i - 1), seed: seed - 1, shift: Double(w) * 0.01) : paint(width: w, height: h, hue: hue + 0.03 * Double(i), seed: seed, shift: 0)
            save(image, to: folder.appending(path: String(format: "%02d-%02d-%03d.jpeg", m + 1, a, i)), taken: taken)
            count += 1
        }
    }
}
print("\(count) pictures in \(root.path)")
