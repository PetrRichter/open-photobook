import AppKit
import BookCore
import CoreImage

/// The small signs on a photo in Live's grid. They are parts of the photo's layer, so they move, grow and fade with it.
@MainActor final class Marks {
    private let book = CALayer(), ring = CALayer(), line = CALayer(), badge = CALayer()
    private var shown: String?

    init(on photo: CALayer) {
        for layer in [book, ring, line, badge] { layer.delegate = StageView.Quiet.shared; photo.addSublayer(layer) }
        book.contents = Self.sign("book", 3)
        line.borderColor = CGColor(gray: 1, alpha: 0.9)
    }

    /// Made for a photo 160 points wide, and scaled to the real one.
    func place(book bookOpacity: Double, ring ringOpacity: Double, badge badgeOpacity: Double, page: Int?, in size: CGSize, corner: Double, _ accent: CGColor) {
        let k = size.width / 160, all = CGRect(origin: .zero, size: size)
        book.opacity = Float(clamp(bookOpacity, 0, 1)); badge.opacity = Float(clamp(badgeOpacity, 0, 1))
        ring.opacity = Float(clamp(ringOpacity, 0, 1)); line.opacity = ring.opacity
        if bookOpacity > 0.01 { book.frame = CGRect(x: 7 * k, y: size.height - 33 * k, width: 26 * k, height: 26 * k) }
        if ringOpacity > 0.01 {
            ring.frame = all; ring.borderWidth = 4 * k; ring.borderColor = accent; ring.cornerRadius = corner
            line.frame = all.insetBy(dx: 4 * k, dy: 4 * k); line.borderWidth = 1.5 * k; line.cornerRadius = max(corner - 4 * k, 0)
        }
        if badgeOpacity > 0.01 {
            let name = page.map(String.init) ?? "+"
            if name != shown { shown = name; badge.contents = Self.badge(name) }
            let image = Self.badge(name), h = 28 * k * (0.75 + 0.25 * clamp(badgeOpacity, 0, 1)), w = h * Double(image.width) / Double(image.height)
            badge.frame = CGRect(x: size.width - w - 8 * k, y: size.height - h - 8 * k, width: w, height: h)
        }
    }

    // Drawn once each, three pixels per point.
    private static var kept: [String: CGImage] = [:]
    private static func drawn(_ name: String, _ size: CGSize, _ draw: () -> Void) -> CGImage {
        if let image = kept[name] { return image }
        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 3), pixelsHigh: Int(size.height * 3), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        picture.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        kept[name] = picture.cgImage!
        return picture.cgImage!
    }
    private static func symbol(_ name: String, _ size: Double, _ weight: NSFont.Weight) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [.white])))
    }
    private static func sign(_ name: String, _ blur: Double) -> CGImage {
        drawn("sign " + name, CGSize(width: 26, height: 26)) {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor(white: 0, alpha: 0.6); shadow.shadowBlurRadius = blur * 3; shadow.shadowOffset = CGSize(width: 0, height: -3)
            shadow.set()
            if let image = symbol(name, 14, .semibold) { image.draw(at: CGPoint(x: 13 - image.size.width / 2, y: 13 - image.size.height / 2), from: .zero, operation: .sourceOver, fraction: 1) }
        }
    }
    private static func badge(_ text: String) -> CGImage {
        let words = NSAttributedString(string: text, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold), .foregroundColor: NSColor.white]), width = words.size().width
        return drawn("badge " + text, CGSize(width: max(28, width + 18), height: 28)) {
            let box = CGRect(x: 1, y: 1, width: max(28, width + 18) - 2, height: 26), shape = NSBezierPath(roundedRect: box, xRadius: 13, yRadius: 13)
            NSColor(white: 0.12, alpha: 0.55).setFill(); shape.fill()
            NSColor(white: 1, alpha: 0.4).setStroke(); shape.lineWidth = 0.7; shape.stroke()
            if text == "+", let image = symbol("plus", 12, .bold) { image.draw(at: CGPoint(x: box.midX - image.size.width / 2, y: box.midY - image.size.height / 2), from: .zero, operation: .sourceOver, fraction: 1) }
            else { words.draw(at: CGPoint(x: box.midX - width / 2, y: box.midY - words.size().height / 2)) }
        }
    }
}

/// The colours of a photo, very soft, behind the book. A new photo fades in over the old one.
@MainActor final class Glow {
    private struct Light { let id: String; let layer: CALayer; var opacity = 0.0 }
    private var lights: [Light] = [], wanted: String?, work: Task<Void, Never>?
    private let world: CALayer, library: PhotoLibrary, arrived: () -> Void

    init(in world: CALayer, _ library: PhotoLibrary, arrived: @escaping () -> Void) { self.world = world; self.library = library; self.arrived = arrived }

    /// One frame; true while something still fades.
    func move(to goal: StageScene.Glow?, _ isDark: Bool, _ dt: Double) -> Bool {
        if goal?.photo.id != wanted {
            wanted = goal?.photo.id
            work?.cancel()
            if let id = wanted, lights.last?.id != id {
                work = Task { [library] in
                    // While pages are turned quickly, only the last one counts.
                    try? await Task.sleep(for: .milliseconds(120))
                    if Task.isCancelled { return }
                    guard let picture = await Self.soft(id, library), !Task.isCancelled else { return }
                    let layer = CALayer()
                    layer.delegate = StageView.Quiet.shared; layer.contents = picture; layer.zPosition = -20; layer.opacity = 0
                    world.addSublayer(layer)
                    lights.append(Light(id: id, layer: layer))
                    arrived()
                }
            }
        }
        var moves = false
        for i in lights.indices {
            // The old one stays until the new one covers it.
            let isLast = i == lights.count - 1, full = isDark ? 0.34 : 0.42, to = goal == nil ? 0 : isLast ? full : lights.last!.opacity > full * 0.97 ? 0 : lights[i].opacity
            if abs(to - lights[i].opacity) > 0.01 { lights[i].opacity += (to - lights[i].opacity) * approach(goal == nil ? 0.12 : 0.35, dt); moves = true } else { lights[i].opacity = to }
            if let goal { lights[i].layer.frame = goal.rect }
            lights[i].layer.opacity = Float(lights[i].opacity)
        }
        let newest = lights.last?.layer
        lights.removeAll { light in
            guard light.opacity == 0, goal == nil || light.layer !== newest else { return false }
            light.layer.removeFromSuperlayer()
            return true
        }
        return moves
    }

    private nonisolated static let context = CIContext()
    private nonisolated static func soft(_ id: String, _ library: PhotoLibrary) async -> CGImage? {
        guard let image = await library.quick(id, pixels: 200) else { return nil }
        let w = 160.0, h = 130.0, k = max(w / Double(image.width), h / Double(image.height)), whole = CIImage(cgImage: image).transformed(by: CGAffineTransform(scaleX: k, y: k)), box = CGRect(x: whole.extent.midX - w / 2, y: whole.extent.midY - h / 2, width: w, height: h)
        let soft = whole.clampedToExtent().applyingGaussianBlur(sigma: 13).applyingFilter("CIColorControls", parameters: ["inputSaturation": 1.45, "inputBrightness": 0.03])
        return context.createCGImage(soft, from: box)
    }
}
