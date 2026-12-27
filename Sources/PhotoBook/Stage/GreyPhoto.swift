import CoreGraphics
import Foundation

/// Quiet pictures in grey, worked out point by point: photos that have not got their colour yet. Nobody took them, so the app holds no photo of anyone.
enum GreyPhoto: Sendable {
    case hills(Double), lake(Double), sea(Double), light(Double), folds(Double), dunes(Double)

    /// `aspect` is width by height. A few milliseconds each; not for the main thread.
    func drawn(aspect: Double, longest: Int = 640) -> CGImage? {
        let w = aspect > 1 ? longest : Int(Double(longest) * aspect), h = aspect > 1 ? Int(Double(longest) / aspect) : longest
        var points = [UInt8](repeating: 0, count: w * h)
        let tone = tone(aspect)
        points.withUnsafeMutableBufferPointer { all in
            nonisolated(unsafe) let all = all
            DispatchQueue.concurrentPerform(iterations: h) { row in
                for column in 0..<w {
                    // A little grain, as film has it.
                    let grain = (Self.chance(column, row, 77) - 0.5) * 0.022
                    all[row * w + column] = UInt8(clamp(tone(Double(column) / Double(h), Double(row) / Double(h)) + grain, 0, 1) * 255)
                }
            }
        }
        guard let data = CGDataProvider(data: Data(points) as CFData) else { return nil }
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: [], provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    /// How bright a point is; y goes from 0 at the top to 1, x from 0 to `wide`.
    private func tone(_ wide: Double) -> @Sendable (Double, Double) -> Double {
        switch self {
        case .hills(let seed): return { Self.ridges($0, $1, wide, seed) }
        case .lake(let seed): return { x, y in
            // The far ridges once more in still water, darker the nearer it comes.
            let level = 0.57
            if y < level { return Self.ridges(x, y, wide, seed, count: 3) }
            let near = (y - level) / (1 - level), ripple = (Self.cloud(x * 5 + seed, y * 70) - 0.5) * 0.045 * (0.3 + near)
            return Self.ridges(x + ripple, level - (y - level) * 0.95 + ripple, wide, seed, count: 3) * mix(0.90, 0.62, near) + 0.05 * exp(-near / 0.03)
        }
        case .sea(let seed): return { x, y in
            let level = 0.56, sun = wide * 0.62
            if y < level {
                let cloud = Self.cloud(x * 1.6 + seed, y * 6 + seed), far = y / level
                return mix(0.60, 0.90, pow(far, 1.4)) + (cloud - 0.5) * 0.26 * (1 - far * 0.6) + 0.08 * exp(-pow((x - sun) / 0.35, 2)) * far
            }
            let near = (y - level) / (1 - level), depth = 1 / (near + 0.06)
            let wave = Self.cloud(x * depth * 1.1 + seed, depth * 9 + seed * 3), shine = exp(-pow((x - sun) / (0.10 + 0.34 * near), 2))
            return mix(0.66, 0.34, pow(near, 0.7)) + (wave - 0.5) * 0.34 + shine * 0.30 * smooth(wave * 2.2 - 0.55)
        }
        case .light(let seed): return { x, y in
            // A window's light on a wall, softer the farther it falls.
            let u = (x - wide * 0.24 - y * 0.30) / (wide * 0.50), v = (y - 0.14 + x * 0.10) / 0.70, soft = 0.012 + 0.03 * y
            func inside(_ t: Double, _ from: Double, _ to: Double) -> Double { smooth((t - from) / soft / 2 + 0.5) * smooth((to - t) / soft / 2 + 0.5) }
            let pane = (inside(u, 0, 0.47) + inside(u, 0.53, 1)) * (inside(v, 0, 0.30) + inside(v, 0.35, 0.65) + inside(v, 0.70, 1))
            let leaves = smooth(Self.cloud(x * 5 + seed, y * 5 - seed) * 3.2 - 0.9)
            return mix(0.50, 0.36, y) + 0.05 * (Self.cloud(x * 3, y * 3 + seed) - 0.5) + pane * mix(0.42, 0.28, y) * mix(0.45, 1, leaves)
        }
        case .folds(let seed): return { x, y in
            func height(_ x: Double, _ y: Double) -> Double {
                let bend = 0.9 * sin(y * 1.9 + seed) + 0.5 * sin(x * 1.3 - y * 2.6 + seed * 2), t = x * 3.4 + y * 1.5 + bend
                return sin(t) * 0.17 + sin(t * 2.3 + 1.3 * sin(y * 1.4 + seed)) * 0.055 + sin(t * 4.1 + y * 2 + seed) * 0.012
            }
            let e = 0.004, dx = (height(x + e, y) - height(x - e, y)) / (2 * e), dy = (height(x, y + e) - height(x, y - e)) / (2 * e)
            let light = (0.80 - dx * 0.85 - dy * 0.30) / (dx * dx + dy * dy + 1).squareRoot()
            return clamp(0.20 + 0.62 * light, 0.14, 0.95) - 0.06 * y
        }
        case .dunes(let seed): return { x, y in
            func crest(_ k: Double) -> Double { 0.42 + 0.20 * k + 0.13 * sin(x * (2.1 - 0.5 * k) + seed + k * 2.3) + 0.03 * sin(x * 5 + seed * 2 + k) }
            var tone = mix(0.80, 0.93, smooth(y * 2.2))
            for k in [0.0, 0.9, 1.9] {
                let top = crest(k)
                if y < top - 0.003 { continue }
                // The crest runs down towards the eye and parts the lit side from the shaded one.
                let edge = x - wide * (0.62 - 0.18 * k) - (y - top) * (0.9 - 0.5 * k) - 0.05 * sin(y * 9 + seed), lit = smooth(edge / 0.05 + 0.5)
                let ripple = (sin((y * 60 + x * 14) + 5 * Self.cloud(x * 3, y * 3 + seed)) * 0.5) * 0.03 * k
                let body = mix(0.84 - 0.05 * k, 0.50 - 0.10 * k, lit) - 0.16 * smooth((y - top) * 1.6) + ripple
                tone = mix(tone, body, smooth((y - top) / 0.006))
            }
            return tone
        }
        }
    }

    /// Ridge behind ridge, each darker than the one before, with mist lying between them.
    private static func ridges(_ x: Double, _ y: Double, _ wide: Double, _ seed: Double, count: Int = 5) -> Double {
        var tone = mix(0.76, 0.95, smooth(y * 1.9)) + (cloud(x * 1.3 + seed, y * 3.5) - 0.5) * 0.10
        for i in 0..<count {
            let k = Double(i) / 4, own = seed * 7 + Double(i) * 13.7
            let line = 0.36 + k * 0.42, top = line + (cloud(x * (2.4 - k * 0.9) + own, own) - 0.5) * (0.42 - 0.14 * k) + (cloud(x * 11 + own, own) - 0.5) * 0.045
            let inside = smooth((y - top) / (0.010 - 0.006 * k) + 0.5)
            if inside == 0 { continue }
            let body = mix(0.80, 0.24, pow(k, 0.9)), mist = 0.30 * (1 - 0.75 * k) * smooth((y - line + 0.14) / 0.34) + (cloud(x * 2 + own, y * 5) - 0.5) * 0.07
            tone = mix(tone, body + mist, inside)
        }
        return tone
    }

    private static func chance(_ x: Int, _ y: Int, _ salt: Int) -> Double {
        var n = UInt64(bitPattern: Int64(x &* 374_761_393 &+ y &* 668_265_263 &+ salt &* 2_147_483_647))
        n = (n ^ (n >> 13)) &* 1_274_126_177; n ^= n >> 16
        return Double(n & 0xFFFF) / 65535
    }
    /// Smooth chance, coarse and fine together, 0 to 1.
    private static func cloud(_ x: Double, _ y: Double) -> Double {
        var sum = 0.0, part = 0.5, x = x, y = y
        for octave in 0..<5 {
            let i = Int(x.rounded(.down)), j = Int(y.rounded(.down)), u = smooth(x - Double(i)), v = smooth(y - Double(j))
            sum += part * mix(mix(chance(i, j, octave), chance(i + 1, j, octave), u), mix(chance(i, j + 1, octave), chance(i + 1, j + 1, octave), u), v)
            part /= 2; x = x * 2 + 17.3; y = y * 2 + 9.1
        }
        return sum / 0.96875
    }
}
