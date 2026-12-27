import Foundation

/// From where the space is seen. All views use the same camera; `morph`, `rows` and `anchor` only mean something to Flow.
struct Camera: Equatable {
    /// The point of the space in the middle of the window.
    var x = 0.0, y = 0.0
    /// Points on screen per unit of the space.
    var zoom = 1.0
    /// Flow: 0 shows a month's photos in rows, 1 its pages, -1 the year as a wall. From 1 to 2 the pages go straight to the wall.
    var morph = 0.0
    /// Flow: how far the rows (or, above 1, the wall) are moved down, so that what is under the eye stays there on the way.
    var rows = 0.0
    /// Flow: photos near this point, of the rows or the wall, leave first.
    var anchorX = 0.0, anchorY = 0.0

    func toScreen(_ p: CGPoint, _ size: CGSize) -> CGPoint { CGPoint(x: (p.x - x) * zoom + size.width / 2, y: (p.y - y) * zoom + size.height / 2) }
    func toSpace(_ p: CGPoint, _ size: CGSize) -> CGPoint { CGPoint(x: (p.x - size.width / 2) / zoom + x, y: (p.y - size.height / 2) / zoom + y) }
    func toScreen(_ r: CGRect, _ size: CGSize) -> CGRect { CGRect(origin: toScreen(r.origin, size), size: CGSize(width: r.width * zoom, height: r.height * zoom)) }
    func visible(_ size: CGSize) -> CGRect { CGRect(x: x - size.width / 2 / zoom, y: y - size.height / 2 / zoom, width: size.width / zoom, height: size.height / zoom) }

    /// Shows `rect` as large as fits into `area` of the window.
    static func framing(_ rect: CGRect, in area: CGRect, of size: CGSize, atMost largest: Double = .infinity) -> Camera {
        let zoom = min(area.width / rect.width, area.height / rect.height, largest)
        return Camera(x: rect.midX - (area.midX - size.width / 2) / zoom, y: rect.midY - (area.midY - size.height / 2) / zoom, zoom: zoom)
    }

    /// Another zoom, with the point under the pointer staying where it is.
    func zoomed(to new: Double, at point: CGPoint, _ size: CGSize) -> Camera {
        var c = self
        let under = toSpace(point, size)
        c.zoom = new
        c.x = under.x - (point.x - size.width / 2) / new
        c.y = under.y - (point.y - size.height / 2) / new
        return c
    }
}

/// The path along which zooming and moving feels even (van Wijk and Nuij, 2003): out a little, across, and in again.
struct Flight {
    let from, to: Camera, duration: Double
    private let length, start: Double, distance: Double, w0, w1: Double
    private static let rho = 1.15

    init(from: Camera, to: Camera, size: CGSize, duration: Double? = nil) {
        self.from = from; self.to = to
        w0 = size.width / from.zoom; w1 = size.width / to.zoom
        let rho2 = Self.rho * Self.rho
        distance = hypot(to.x - from.x, to.y - from.y)
        if distance < 1e-4 * w0 { start = 0; length = log(w1 / w0) / Self.rho }
        else {
            let b0 = (w1 * w1 - w0 * w0 + rho2 * rho2 * distance * distance) / (2 * w0 * rho2 * distance)
            let b1 = (w1 * w1 - w0 * w0 - rho2 * rho2 * distance * distance) / (2 * w1 * rho2 * distance)
            start = log((b0 * b0 + 1).squareRoot() - b0)
            length = (log((b1 * b1 + 1).squareRoot() - b1) - start) / Self.rho
        }
        self.duration = duration ?? clamp(0.55 + abs(length) * 0.2, 0.6, 1.35)
    }

    /// Quick to leave, long to settle.
    static func velvet(_ u: Double) -> Double { let a = pow(u, 2.2), b = pow(1 - u, 3.4); return a / (a + b) }

    func camera(at time: Double) -> Camera {
        if time >= duration { return to }
        let part = Self.velvet(max(time, 0) / duration), s = length * part
        var c = from
        if distance < 1e-4 * w0 {
            c.x = mix(from.x, to.x, part); c.y = mix(from.y, to.y, part)
            c.zoom = from.zoom / exp(Self.rho * s)
        } else {
            let rho2 = Self.rho * Self.rho
            let u = w0 / (rho2 * distance) * (cosh(start) * tanh(Self.rho * s + start) - sinh(start))
            c.x = from.x + u * (to.x - from.x); c.y = from.y + u * (to.y - from.y)
            c.zoom = from.zoom * cosh(Self.rho * s + start) / cosh(start)
        }
        c.morph = mix(from.morph, to.morph, part)
        c.rows = to.rows; c.anchorX = to.anchorX; c.anchorY = to.anchorY
        return c
    }
}

/// How much of the way is left after `dt` when something closes in on its goal with this time constant.
func approach(_ rate: Double, _ dt: Double) -> Double { 1 - exp(-dt / rate) }

/// One step of a damped spring that pulls towards zero, worked out exactly, so it never blows up at a low frame rate.
struct SpringStep {
    let xx, xv, vx, vv: Double
    init(stiffness w: Double, damping z: Double, dt: Double) {
        let wd = w * (1 - z * z).squareRoot(), e = exp(-z * w * dt), c = cos(wd * dt), s = sin(wd * dt)
        xx = (e * (c + z * w / wd * s)); xv = (e * s / wd)
        vx = (-e * w * w / wd * s); vv = (e * (c - z * w / wd * s))
    }
}
