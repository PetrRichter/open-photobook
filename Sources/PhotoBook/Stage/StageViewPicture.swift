import AppKit
import BookCore
import SwiftUI

/// The stage looks at itself, for the checks and their pictures.
extension StageView {
    #if CHECKS
    /// Where a control that sticks to something is in the window, while it can be seen.
    func frame(ofPin id: String) -> CGRect? { pins.first { $0.pin.id == id && !$0.host.isHidden }?.host.frame }
    /// Photos that are still grey paper, and those that are not.
    var standing: (Int, Int) { let seen = photos.filter(\.isVisible), grey = seen.filter { $0.tile != nil }.count; return (grey, seen.count - grey) }
    /// Photos on their way out of the intro, and how much wider than at home they are shown.
    var comingOver: [Double] { photos.filter { $0.before != nil }.map { $0.shown[2] / $0.goal[2] } }
    var hasPapers: Bool { !papers.middles.isEmpty }
    var hasScatter: Bool { scatter?.pictures.isEmpty == false }
    /// For a picture of only the controls.
    var isEmptied: Bool { get { surface.isHidden } set { surface.isHidden = newValue } }
    /// The stage as the screen shows it, drawn by Core Animation itself into a texture. For that the layers leave the window for a moment.
    func picture() -> CGImage? {
        let scale = window?.backingScaleFactor ?? 2, w = Int(bounds.width * scale), h = Int(bounds.height * scale)
        let format = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        format.usage = [.renderTarget, .shaderRead]; format.storageMode = .shared
        guard let device = MTLCreateSystemDefaultDevice(), let texture = device.makeTexture(descriptor: format), let queue = device.makeCommandQueue() else { return nil }
        let space = CGColorSpace(name: CGColorSpace.displayP3)!, outer = CALayer(), root = CALayer()
        outer.frame = CGRect(x: 0, y: 0, width: w, height: h)
        root.anchorPoint = .zero; root.bounds = CGRect(origin: .zero, size: bounds.size)
        // The renderer counts from the bottom, the stage from the top.
        root.position = CGPoint(x: 0, y: h); root.setAffineTransform(CGAffineTransform(scaleX: scale, y: -scale))
        root.isGeometryFlipped = true
        root.backgroundColor = surface.layer!.backgroundColor
        outer.addSublayer(root)
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererColorSpace: space, kCARendererMetalCommandQueue: queue])
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let layers = [papers.layer] + turners.compactMap(\.layer) + [world] + (scatter.map { [$0.layer] } ?? [])
        layers.forEach(root.addSublayer)
        renderer.layer = outer; renderer.bounds = outer.frame
        CATransaction.commit(); CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil); renderer.addUpdate(renderer.bounds); renderer.render(); renderer.endFrame()
        // The renderer's work is in the queue; an empty buffer behind it tells when it is done.
        let last = queue.makeCommandBuffer(); last?.commit(); last?.waitUntilCompleted()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        renderer.layer = nil; layers.forEach(surface.layer!.addSublayer)
        CATransaction.commit(); CATransaction.flush()
        var bytes = [UInt8](repeating: 0, count: w * h * 4)
        texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return bytes.withUnsafeMutableBytes { CGContext(data: $0.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage() }
    }
    #endif
}
