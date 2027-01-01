// Paints a year of pictures for the window checks at GitHub: swiftc -O demo-photos.swift -o demo-photos && ./demo-photos <folder>
// The repository holds no photos and the app never ships made-up ones; these exist only on the machine that runs the checks.
// Layout as check.sh wants it: <year>/<number>-<Month>/<Album>/<photo>.jpeg, a camera roll and one to three trips a month, with dates in EXIF,
// several shapes, and now and then two shots that are nearly the same. What the checks count on is said at `july` and `shapes`.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Dice { var state: UInt64; mutating func next() -> Double { state = state &* 6364136223846793005 &+ 1442695040888963407; return Double(state >> 33) / Double(1 << 31) } }

let root = URL(filePath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "demo")
let year = 2025
let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
/// Upright, lying, square and very wide. The lying ones have enough pixels to be sharp on the cover of the largest book the checks print.
let shapes: [(Int, Int)] = [(2800, 2100), (2800, 2100), (2100, 2800), (3000, 2000), (2000, 3000), (3500, 1970), (2400, 2400), (4000, 1600)]
let space = CGColorSpace(name: CGColorSpace.sRGB)!

/// The day of a photo, and whether it is the shot before it again, a moment later and a step to the side.
typealias Shot = (day: Int, isTwin: Bool)
/// So many photos spread over some days, every ninth of them a twin.
func shots(_ photos: Int, from first: Int, days: Int) -> [Shot] { (0..<photos).map { (first + $0 * days / photos, $0 % 9 == 8) } }
/// The same number every day; on some days the last one twice.
func shots(_ number: Int, on days: [Int], twins: Set<Int>) -> [Shot] { days.flatMap { day in (0..<number).map { _ in (day, false) } + (twins.contains(day) ? [(day, true)] : []) } }

/// The month most checks work with, about as large as one of a real summer: some 100 photos and some 14 pages (twins are left out).
/// - The days of 1 to 24 July with photos are 14, one of them the 18th; so the camera roll has none on another day (Trips).
/// - Three trips; the two with the longest names are the largest, each with a chapter too large to be seen whole beside the cover (Trips).
/// - Six photos a day make pages of six; four a day make pages of four, side by side on one spread (Tools, PART=Layouts).
/// - Five pages before Dubrovnik and the opening one put its title on a left page (Tools, PART=Texts).
/// - Seven spreads or more, for all that is carried, turned and scrolled to (Stage, Hands, Canvas, Live, Book, Shapes).
let july: [(name: String, shots: [Shot])] = [
    ("Camera Roll", shots(1, on: [3, 4, 5, 6, 7, 12, 13, 14, 15, 16, 17, 18, 19, 22, 25, 26, 27, 28, 29, 30, 31], twins: [5, 14, 18, 27])),
    ("Zermatt", shots(6, on: [3, 4, 5, 6, 7], twins: [4, 6])),
    ("Dubrovnik by the Sea", shots(4, on: [12, 13, 14, 15, 16, 17, 18, 19], twins: [13, 15, 17, 19])),
    ("Lake", shots(6, on: [22], twins: [22])),
]
let trips = [["Skiing"], ["Carnival"], ["Prague"], ["Easter at the Lake", "Zoo"], ["Hike"], ["Copenhagen"], [], ["Camping"], ["Vineyards"], ["Autumn Forest"], ["Lanterns"], ["Christmas Market", "First Snow"]]
func albums(_ month: Int) -> [(name: String, shots: [Shot])] {
    month == 6 ? july : [("Camera Roll", shots(26, from: 1, days: 27))] + trips[month].enumerated().map { ($1, shots(9 + 2 * $0, from: 8 + 9 * $0, days: 3 + $0)) }
}

func colour(_ hue: Double, _ saturation: Double, _ light: Double) -> CGColor {
    let c = (1 - abs(2 * light - 1)) * saturation, h = (hue.truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1) * 6
    let x = c * (1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)), m = light - c / 2
    let (r, g, b): (Double, Double, Double) = h < 1 ? (c, x, 0) : h < 2 ? (x, c, 0) : h < 3 ? (0, c, x) : h < 4 ? (0, x, c) : h < 5 ? (x, 0, c) : (c, 0, x)
    return CGColor(colorSpace: space, components: [r + m, g + m, b + m, 1])!
}

/// A sky, a sun and one of six places. Only the colours changing would not do: Apple's analysis takes pictures of one scene for the same picture,
/// and the app then leaves all but one of them out.
func paint(width: Int, height: Int, hue: Double, seed: UInt64, place: Int, shift: Double) -> CGImage {
    var dice = Dice(state: seed)
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let w = Double(width), h = Double(height), s = min(w, h)
    func disc(_ x: Double, _ y: Double, _ r: Double, _ colour: CGColor) { c.setFillColor(colour); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
    func box(_ x: Double, _ y: Double, _ wide: Double, _ high: Double, _ colour: CGColor) { c.setFillColor(colour); c.fill(CGRect(x: x, y: y, width: wide, height: high)) }
    func shape(_ points: [CGPoint], _ colour: CGColor) {
        c.beginPath(); c.move(to: points[0]); for p in points.dropFirst() { c.addLine(to: p) }; c.closePath()
        c.setFillColor(colour); c.fillPath()
    }
    func fade(from low: Double, to high: Double, _ a: CGColor, _ b: CGColor) {
        let both = CGGradient(colorsSpace: space, colors: [a, b] as CFArray, locations: [0, 1])!
        c.saveGState(); c.clip(to: CGRect(x: 0, y: low, width: w, height: high - low))
        c.drawLinearGradient(both, start: CGPoint(x: 0, y: low), end: CGPoint(x: 0, y: high), options: []); c.restoreGState()
    }
    /// Hills from edge to edge.
    func ridge(_ base: Double, _ a: Double, _ colour: CGColor) {
        let f = 1.5 + 3 * dice.next(), p = 6 * dice.next()
        shape([CGPoint(x: 0, y: 0)] + (0...80).map { step in let x = w * Double(step) / 80; return CGPoint(x: x, y: base + a * sin(f * (x + shift) / w * .pi + p) + a * 0.4 * sin(3.7 * f * x / w + p)) } + [CGPoint(x: w, y: 0)], colour)
    }
    func house(_ x: Double, _ y: Double, _ big: Double) {
        box(x - big / 2, y, big, big * 0.7, colour(hue + 0.02, 0.5, 0.75)); box(x - big * 0.1, y, big * 0.2, big * 0.35, colour(hue, 0.4, 0.3))
        shape([CGPoint(x: x - big * 0.6, y: y + big * 0.7), CGPoint(x: x, y: y + big * 1.2), CGPoint(x: x + big * 0.6, y: y + big * 0.7)], colour(hue, 0.7, 0.4))
    }
    func tree(_ x: Double, _ y: Double, _ big: Double) { box(x - big * 0.06, y, big * 0.12, big * 0.8, colour(0.08, 0.5, 0.25)); disc(x, y + big * 0.95, big * 0.45, colour(hue + 0.35, 0.6, 0.35)) }
    func somebody(_ x: Double, _ y: Double, _ big: Double) { box(x - big * 0.14, y, big * 0.28, big * 0.6, colour(hue + 0.6, 0.6, 0.45)); disc(x, y + big * 0.73, big * 0.13, colour(0.07, 0.45, 0.72)) }

    fade(from: 0, to: h, colour(hue + 0.08, 0.7, 0.8), colour(hue + 0.55, 0.55, 0.45 + 0.2 * dice.next()))
    disc(w * (0.15 + 0.7 * dice.next()) + shift, h * (0.62 + 0.25 * dice.next()), s * (0.05 + 0.06 * dice.next()), colour(hue + 0.1, 0.9, 0.9))
    // The subject stands somewhere off the middle.
    let x = w * (0.2 + 0.6 * dice.next()) + shift, big = s * (0.14 + 0.14 * dice.next())
    switch place {
    case 0:  // hills
        for i in 0..<3 { ridge(h * (0.5 - 0.13 * Double(i)), h * (0.05 + 0.08 * dice.next()), colour(hue + 0.3 + 0.04 * Double(i), 0.35 + 0.1 * Double(i), 0.55 - 0.13 * Double(i))) }
        fade(from: 0, to: h * 0.2, colour(hue + 0.33, 0.5, 0.3), colour(hue + 0.25, 0.55, 0.45)); house(x, h * 0.16, big)
    case 1:  // the sea, with boats and a beach
        let shore = h * (0.36 + 0.1 * dice.next())
        fade(from: 0, to: shore, colour(hue + 0.5, 0.55, 0.65), colour(hue + 0.56, 0.6, 0.35))
        for _ in 0..<40 { box(w * dice.next(), shore * (0.35 + 0.6 * dice.next()), w * 0.06 * dice.next(), h * 0.004, colour(hue + 0.5, 0.5, 0.85)) }
        for i in 0..<2 + Int(3 * dice.next()) {
            let at = i == 0 ? x : w * dice.next() + shift, y = shore * (0.6 + 0.3 * dice.next()), size = big * (i == 0 ? 1.2 : 0.5)
            shape([CGPoint(x: at - size * 0.5, y: y), CGPoint(x: at + size * 0.5, y: y), CGPoint(x: at + size * 0.35, y: y - size * 0.2), CGPoint(x: at - size * 0.35, y: y - size * 0.2)], colour(hue, 0.6, 0.35))
            shape([CGPoint(x: at, y: y + size * 0.05), CGPoint(x: at, y: y + size * 1.2), CGPoint(x: at + size * 0.5, y: y + size * 0.05)], colour(hue + 0.1, 0.3, 0.95))
        }
        ridge(h * 0.1, h * 0.02, colour(0.11, 0.5, 0.75)); somebody(w - x, h * 0.05, big)
    case 2:  // a town
        var at = -w * 0.05 * dice.next() + shift, i = 0.0
        while at < w {
            let wide = s * (0.12 + 0.14 * dice.next()), high = h * (0.25 + 0.4 * dice.next())
            box(at, 0, wide, high, colour(hue + 0.05 * i, 0.4, 0.4 + 0.25 * dice.next()))
            let pane = wide / 7
            for row in 1..<max(Int(high / pane / 2.2), 2) { for column in 0..<3 { box(at + pane * (1 + 2 * Double(column)), high - Double(row) * pane * 2.2, pane, pane * 1.3, colour(0.14, 0.7, dice.next() > 0.4 ? 0.8 : 0.3)) } }
            at += wide; i += 1
        }
        box(0, 0, w, h * 0.09, colour(hue + 0.6, 0.1, 0.35)); somebody(x, h * 0.03, big)
    case 3:  // mountains with snow
        for i in 0..<5 {
            let peak = CGPoint(x: w * (Double(i) + 0.2 + 0.6 * dice.next()) / 5 + shift, y: h * (0.5 + 0.35 * dice.next())), half = s * (0.3 + 0.25 * dice.next()), part = 0.3
            shape([CGPoint(x: peak.x - half, y: 0), peak, CGPoint(x: peak.x + half, y: 0)], colour(hue + 0.6, 0.2, 0.35 + 0.07 * Double(i)))
            shape([CGPoint(x: peak.x - half * part, y: peak.y * (1 - part)), peak, CGPoint(x: peak.x + half * part, y: peak.y * (1 - part)), CGPoint(x: peak.x + half * 0.1, y: peak.y * (1 - part * 0.6)), CGPoint(x: peak.x - half * 0.1, y: peak.y * (1 - part * 1.1))], colour(hue + 0.6, 0.2, 0.96))
        }
        ridge(h * 0.12, h * 0.03, colour(hue + 0.3, 0.3, 0.4)); tree(x, h * 0.08, big)
    case 4:  // a wood
        fade(from: 0, to: h * 0.75, colour(hue + 0.3, 0.45, 0.3), colour(hue + 0.25, 0.5, 0.6))
        for i in 0..<16 {
            let near = Double(i) / 16, at = w * dice.next() + shift, wide = s * (0.015 + 0.05 * near)
            box(at, h * (0.25 - 0.22 * near), wide, h, colour(0.07, 0.35, 0.5 - 0.33 * near)); disc(at + wide / 2, h * (0.8 + 0.15 * dice.next()), s * (0.08 + 0.1 * near), colour(hue + 0.3 + 0.1 * dice.next(), 0.6, 0.45 - 0.2 * near))
        }
        somebody(x, h * 0.05, big)
    default:  // a table from above
        box(0, 0, w, h, colour(hue + 0.05, 0.35, 0.8))
        for i in 0..<Int(w / s * 8) where i % 2 == 0 { box(Double(i) * s / 8 + shift, 0, s / 8, h, colour(hue, 0.55, 0.62)) }
        for i in 0..<4 + Int(4 * dice.next()) {
            let at = CGPoint(x: i == 0 ? x : w * dice.next() + shift, y: h * (0.15 + 0.7 * dice.next())), r = s * (0.1 + 0.08 * dice.next())
            disc(at.x, at.y, r, colour(0, 0, 0.96)); disc(at.x, at.y, r * 0.75, colour(0, 0, 0.88))
            for _ in 0..<3 { disc(at.x + r * 0.6 * (dice.next() - 0.5), at.y + r * 0.6 * (dice.next() - 0.5), r * 0.28, colour(dice.next(), 0.7, 0.5)) }
        }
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
var dice = Dice(state: 20250101), jobs: [() -> Void] = []
for (m, name) in months.enumerated() {
    for (a, album) in albums(m).enumerated() {
        let folder = root.appending(path: "\(year)/\(m + 1)-\(name)/\(album.name)"), hue = Double(m) / 12 + 0.21 * Double(a)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var day = 0, taken = Date.distantPast, size = shapes[0]
        for (i, shot) in album.shots.enumerated() {
            // Every 75 minutes one from nine o'clock on. Each album has minutes of its own: pictures taken at the same time would count as one scene.
            if !shot.isTwin { size = shapes[Int(dice.next() * Double(shapes.count))] }
            if shot.isTwin { taken += 40 } else if shot.day == day { taken += 75 * 60 } else { taken = calendar.date(from: DateComponents(year: year, month: m + 1, day: shot.day, hour: 9, minute: 17 * a))! }
            if !shot.isTwin { day = shot.day }
            let (w, h) = size, n = shot.isTwin ? i - 1 : i, date = taken, isTwin = shot.isTwin
            let url = folder.appending(path: String(format: "%02d-%02d-%03d.jpeg", m + 1, a, i))
            jobs.append { save(paint(width: w, height: h, hue: hue + 0.03 * Double(n), seed: UInt64(m * 10_000 + a * 1_000 + n), place: (n + 2 * a + m) % 6, shift: isTwin ? Double(w) * 0.01 : 0), to: url, taken: date) }
        }
    }
}
DispatchQueue.concurrentPerform(iterations: jobs.count) { i in autoreleasepool { jobs[i]() } }
print("\(jobs.count) pictures in \(root.path), \(july.map { "\($0.name) \($0.shots.count)" }.joined(separator: ", ")) in July")
