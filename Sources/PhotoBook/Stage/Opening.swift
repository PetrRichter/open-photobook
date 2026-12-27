import BookCore
import QuartzCore

/// Colour that runs from the middle of the window outwards when a book opens. A photo takes `fade` seconds to get its colour once the wave has reached it.
struct Wave {
    static let hold = 0.3, run = 0.65, fade = 0.45
    /// Seconds before it starts: longer after the intro, whose photos go first.
    let hold: Double
    let middle: CGPoint
    /// How far away the last thing lies: the wave is as long for one photo as for a thousand.
    let reach: Double
    var time = 0.0

    init(hold: Double = Self.hold, from middle: CGPoint, to points: [CGPoint]) {
        self.hold = hold; self.middle = middle
        reach = max(points.map { hypot($0.x - middle.x, $0.y - middle.y) }.max() ?? 0, 1)
    }
    func hasReached(_ p: CGPoint) -> Bool { time >= hold + Self.run * min(hypot(p.x - middle.x, p.y - middle.y) / reach, 1) }
    /// Controls that stick to something would lie over the photos that fly in from the intro, so they come after them.
    var controls: Double { hold > Self.hold ? smooth((time - 0.9) / 0.3) : 1 }
    var isOver: Bool { time >= hold + Self.run + Self.fade }
}

/// Empty grey paper around few photos, or their wave would be none: it runs over the paper too, which lifts a little and is gone.
@MainActor final class Papers {
    let layer = CALayer()
    private var sheets: [(layer: CALayer, place: Place, gone: Double)] = []
    var middles: [CGPoint] { sheets.map(\.place.rect.middle) }

    static func grey(_ isDark: Bool) -> CGColor { isDark ? CGColor(srgbRed: 0.165, green: 0.167, blue: 0.178, alpha: 1) : CGColor(srgbRed: 0.893, green: 0.898, blue: 0.912, alpha: 1) }

    /// Strewn over the window like the photos of a month, but not under the names; none where photos and pages fill the window themselves.
    static func places(in size: CGSize, around things: [CGRect], names: [CGRect]) -> [Place] {
        if things.reduce(0, { $0 + $1.width * $1.height }) > size.width * size.height * 0.5 { return [] }
        let sheets = (0..<Int(size.width * size.height / 15_000)).map { i in
            let isTall = steady("paper \(i)", 9) < 0.3
            return Photo(id: "paper \(i)", width: isTall ? 3 : 4, height: isTall ? 4 : 3, date: .distantPast)
        }
        return CanvasPlacement.strewn(sheets, over: CGRect(origin: .zero, size: size).insetBy(dx: -30, dy: -30), largest: 132, turned: 0.26).filter { place in !names.contains { $0.intersects(place.rect) } }
    }

    func lay(_ places: [Place], _ isDark: Bool) {
        clear()
        sheets = places.map { place in
            let sheet = CALayer()
            sheet.delegate = StageView.Quiet.shared
            sheet.bounds = CGRect(origin: .zero, size: place.rect.size); sheet.position = place.rect.middle; sheet.setAffineTransform(CGAffineTransform(rotationAngle: place.turn))
            sheet.cornerRadius = place.corner; sheet.backgroundColor = Self.grey(isDark); sheet.borderWidth = 1; sheet.borderColor = CGColor(gray: 1, alpha: isDark ? 0.06 : 0.6)
            sheet.shadowPath = CGPath(roundedRect: sheet.bounds, cornerWidth: place.corner, cornerHeight: place.corner, transform: nil)
            sheet.shadowOffset = CGSize(width: 0, height: 2); sheet.shadowRadius = 5; sheet.shadowOpacity = 0.1
            layer.addSublayer(sheet)
            return (sheet, place, 0)
        }
    }
    func clear() { layer.sublayers?.forEach { $0.removeFromSuperlayer() }; sheets = [] }

    func step(_ dt: Double, _ wave: Wave) {
        for i in sheets.indices where sheets[i].gone < 1 && wave.hasReached(sheets[i].place.rect.middle) {
            sheets[i].gone = min(sheets[i].gone + dt / Wave.fade, 1)
            let (sheet, place, gone) = sheets[i], k = 1 + 0.08 * smooth(gone)
            sheet.setAffineTransform(CGAffineTransform(rotationAngle: place.turn).scaledBy(x: k, y: k))
            sheet.opacity = Float(1 - smooth(gone))
        }
    }
}
