import AppKit
import BookCore

/// Photos without their colour yet, lying loose on the right of the window while there is no book to show. When the book opens they become
/// the person's own: `StageView.open` takes them over where they lie.
@MainActor final class Scatter {
    struct Tile {
        let picture: GreyPhoto, aspect: Double
        /// Middle, across the free part of the window and down it; the longer side as a part of it.
        let x, y, long, turn: Double
        /// The bigger, the nearer to the eye.
        var near: Double { long / 0.52 }
    }
    /// From the back to the front.
    nonisolated static let tiles = [
        Tile(picture: .lake(9), aspect: 0.75, x: 0.10, y: 0.47, long: 0.20, turn: 0.07),
        Tile(picture: .sea(6), aspect: 1.0, x: 0.47, y: 0.08, long: 0.23, turn: -0.05),
        Tile(picture: .folds(9), aspect: 1.33, x: 0.17, y: 0.95, long: 0.25, turn: -0.06),
        Tile(picture: .dunes(6), aspect: 1.33, x: 0.21, y: 0.16, long: 0.28, turn: 0.05),
        Tile(picture: .lake(5), aspect: 1.33, x: 1.02, y: 0.93, long: 0.33, turn: -0.07),
        Tile(picture: .dunes(1), aspect: 1.5, x: 1.03, y: 0.40, long: 0.35, turn: 0.06),
        Tile(picture: .light(3), aspect: 0.8, x: 0.82, y: 0.15, long: 0.36, turn: 0.05),
        Tile(picture: .dunes(4), aspect: 0.75, x: 0.56, y: 0.84, long: 0.38, turn: -0.04),
        Tile(picture: .sea(2), aspect: 1.5, x: 0.25, y: 0.71, long: 0.42, turn: 0.035),
        Tile(picture: .lake(12), aspect: 0.75, x: 0.83, y: 0.65, long: 0.47, turn: 0.045),
        Tile(picture: .hills(1), aspect: 1.5, x: 0.43, y: 0.41, long: 0.52, turn: -0.03),
    ]
    /// How much of the left the words take.
    nonisolated static var words: Double { 500 * Reading.saved }

    /// Where the tiles lie in a window. What a narrow one has no room for runs off its right edge.
    nonisolated static func places(in size: CGSize) -> [Place] {
        let left = max(size.width * 0.47, words + 40), wide = max(size.width - left, size.height * 0.62), k = min(wide, size.height)
        return tiles.map { tile in
            let w = k * tile.long * min(tile.aspect, 1), h = k * tile.long / max(tile.aspect, 1)
            let x = max(left + tile.x * wide, left + w / 2)
            return Place(rect: CGRect(x: x - w / 2, y: tile.y * size.height - h / 2, width: w, height: h), turn: tile.turn, corner: 4, lift: 0.35 + 0.65 * tile.near)
        }
    }
    /// A photo for each tile, from all over the book and of a similar shape if there is one; the biggest tiles come first when there are too few.
    nonisolated static func partners(for aspects: [Double]) -> [Int: Int] {
        let count = min(tiles.count, aspects.count)
        return Dictionary(uniqueKeysWithValues: (0..<count).map { i in
            let tile = tiles.count - 1 - i, part = i * aspects.count / count..<(i + 1) * aspects.count / count
            let alike = part.filter { abs(log(aspects[$0] / tiles[tile].aspect)) < 0.3 }, all = alike.isEmpty ? Array(part) : alike
            return (tile, all[i * 7 % all.count])
        })
    }

    let layer = CALayer()
    private(set) var pictures: [CGImage] = []
    private var sheets: [(shadow: CALayer, photo: CALayer)] = []
    private var time = 0.0, look = CGPoint.zero

    /// The pictures take a moment to work out, so this comes back with the tiles still away.
    func lay(_ done: @escaping @MainActor () -> Void) {
        Task {
            pictures = await Task.detached(priority: .userInitiated) { Self.tiles.compactMap { $0.picture.drawn(aspect: $0.aspect, longest: Int(300 + 1000 * $0.long)) } }.value
            guard pictures.count == Self.tiles.count else { return }
            sheets = pictures.map { picture in
                let shadow = CALayer(), photo = CALayer()
                for sheet in [shadow, photo] { sheet.delegate = StageView.Quiet.shared; sheet.opacity = 0; layer.addSublayer(sheet) }
                photo.contents = picture; photo.cornerRadius = 4; photo.masksToBounds = true; photo.allowsEdgeAntialiasing = true
                return (shadow, photo)
            }
            done()
        }
    }

    /// Where they are right now: they glide in one after the other, then drift a little, the near ones more.
    func places(in size: CGSize, isStill: Bool) -> [Place] {
        zip(Self.places(in: size), Self.tiles).enumerated().map { i, pair in
            var (place, tile) = pair
            if isStill { return place }
            let away = pow(1 - clamp((time - Double(i) * 0.07) / 1.1, 0, 1), 3), phase = Double(i) * 1.7
            let x = sin(time * 0.31 + phase) * 7 - look.x * 16 + away * 130, y = cos(time * 0.24 + phase) * 9 - look.y * 12 + away * 50
            place.rect = place.rect.offsetBy(dx: x * tile.near, dy: y * tile.near)
            place.turn += sin(time * 0.19 + phase) * 0.008 + away * 0.10
            place.opacity = 1 - away
            return place
        }
    }

    /// True while something moves. `pointer` counts from the middle of the window, -0.5 to 0.5.
    func step(_ dt: Double, in size: CGSize, pointer: CGPoint, isDark: Bool, isStill: Bool) -> Bool {
        layer.frame = CGRect(origin: .zero, size: size); layer.backgroundColor = StageView.ground(isDark)
        if sheets.isEmpty { return false }
        time += dt
        let k = approach(0.35, dt)
        look.x += (pointer.x - look.x) * k; look.y += (pointer.y - look.y) * k
        for (sheet, place) in zip(sheets, places(in: size, isStill: isStill)) {
            sheet.photo.bounds = CGRect(origin: .zero, size: place.rect.size); sheet.photo.position = place.rect.middle
            sheet.photo.setAffineTransform(CGAffineTransform(rotationAngle: place.turn)); sheet.photo.opacity = Float(place.opacity)
            StageView.cast(sheet.shadow, under: place.rect, turn: place.turn, lift: place.lift, opacity: place.opacity, isDark)
        }
        return !isStill
    }
}
