import BookCore
import CoreGraphics
import IOSurface
import Metal

/// Small pictures of all pages and one of the whole cover: for the strip, for leaves that fly by, and for the background's colours.
@MainActor final class SmallPages {
    /// As wide as a page is drawn.
    static let pixels = 384
    private let library: PhotoLibrary
    private struct Leaf: Equatable { let page: Page, number: PageNumber? }
    private var kept: [UUID: (leaf: Leaf, picture: IOSurface)] = [:]
    /// Back, spine and front side by side.
    private(set) var cover: IOSurface?
    private var coverOf: (cover: Cover, pages: Int)?, coverIsRunning = false
    private var missing: [Leaf] = [], running: Set<UUID> = [], year: YearBook?
    /// Counts what has arrived, so that others notice.
    private(set) var arrivals = 0
    var arrived: () -> Void = {}

    init(library: PhotoLibrary) { self.library = library }

    /// The page as it is now or, until that is drawn, as it was.
    func picture(_ id: UUID?) -> IOSurface? { id.flatMap { kept[$0]?.picture } }

    /// Pages, and the cover, on which a photo could not be loaded, and since when. It may only have been out of reach for a moment.
    private var gaps: [UUID: (leaf: Leaf, since: Date)] = [:], coverGap: Date?
    private func fillGaps() {
        let old = gaps.filter { Date.now.timeIntervalSince($0.value.since) > 30 }, isCover = coverGap.map { Date.now.timeIntervalSince($0) > 30 } ?? false
        if old.isEmpty, !isCover { return }
        for (id, gap) in old { gaps[id] = nil; again(gap.leaf) }
        if isCover { coverGap = nil; coverOf = nil }
        next()
    }
    /// One that has changed since is drawn anyway.
    private func again(_ leaf: Leaf) { if kept[leaf.page.id]?.leaf == leaf, !missing.contains(leaf) { missing.insert(leaf, at: 0) } }
    /// These photos were edited.
    func forget(_ photos: Set<String>) {
        for (leaf, _) in kept.values where leaf.page.placed.contains(where: { photos.contains($0.id) }) { again(leaf) }
        if let cover = coverOf?.cover, [cover.front, cover.back].contains(where: { $0.map { photos.contains($0.photo.id) } ?? false }) { coverOf = nil }
        next()
    }

    /// Draws what is missing, the pages around the open ones first.
    func want(_ year: YearBook, around place: Int) {
        fillGaps()
        guard year != self.year else { return }
        self.year = year
        let numbers = year.pageNumbers, pages = shownPages(year.pages).enumerated().map { Leaf(page: $0.element, number: numbers?[$0.offset]) }, ids = Set(pages.map(\.page.id))
        kept = kept.filter { ids.contains($0.key) }; gaps = gaps.filter { ids.contains($0.key) }
        missing = pages.enumerated().filter { kept[$0.element.page.id]?.leaf != $0.element && !$0.element.page.needsLayout }
            .sorted { abs($0.offset / 2 + 1 - place) > abs($1.offset / 2 + 1 - place) }.map(\.element)
        next()
    }
    private func next() {
        guard let year else { return }
        if !coverIsRunning, coverOf.map({ $0.cover != year.cover || $0.pages != year.pages.count }) ?? true {
            coverIsRunning = true
            let cover = year.cover, count = year.pages.count, library = library
            Task(priority: .userInitiated) {
                let (picture, isWhole) = await Self.sheet(cover, pages: count, library)
                coverIsRunning = false; coverOf = (cover, count); coverGap = isWhole ? nil : Date.now
                if let picture { self.cover = picture; arrivals += 1; arrived() }
                next()
            }
        }
        // A page that changed while it is being drawn waits for its next turn.
        while running.count < 3, let at = missing.lastIndex(where: { !running.contains($0.page.id) }) {
            let leaf = missing.remove(at: at), page = leaf.page
            running.insert(page.id)
            let library = library
            Task(priority: .utility) {
                let (picture, isWhole) = await PagePainter.drawn(page, number: leaf.number, pixels: Self.pixels, from: library)
                running.remove(page.id)
                if isWhole { gaps[page.id] = nil } else { gaps[page.id] = (leaf, Date.now) }
                if let picture { kept[page.id] = (leaf, picture); arrivals += 1; arrived() }
                next()
            }
        }
    }

    /// The printed sheet without its bleed, and whether all photos are on it.
    private nonisolated static func sheet(_ cover: Cover, pages: Int, _ library: PhotoLibrary) async -> (IOSurface?, isWhole: Bool) {
        let size = CoverSheet(pages: pages, cover.format), area = size.trimmed, k = 1100 / area.height, items = cover.items(on: size)
        var photos: [String: CGImage] = [:], isWhole = true
        for case .photo(let placed) in items {
            let whole = placed.slot.covered(byAspect: placed.photo.aspect, focus: placed.shown)
            photos[placed.id] = await PagePainter.photo(placed.id, pixels: Int(max(whole.width, whole.height) * k), from: library)
            if photos[placed.id] == nil { isWhole = false }
        }
        let picture = drawnSurface(Int((area.width * k).rounded()), 1100, opaque: true) { context in
            context.interpolationQuality = .high
            context.scaleBy(x: k * PageText.mmPerPoint, y: k * PageText.mmPerPoint)
            func box(_ s: Slot) -> CGRect { let u = 1 / PageText.mmPerPoint; return CGRect(x: (s.x - area.x) * u, y: (area.height - s.y + area.y - s.height) * u, width: s.width * u, height: s.height * u) }
            for item in items {
                switch item {
                case .paper(let slot): context.setFillColor(.ink(cover.look.paper)); context.fill(box(slot))
                case .line(let slot, let ink): context.setFillColor(.ink(ink ?? cover.look.ink)); context.fill(box(slot))
                case .photo(let placed):
                    guard let image = photos[placed.id] else { continue }
                    context.saveGState(); context.clip(to: box(placed.slot))
                    if image.hasClearParts { context.setFillColor(.white); context.fill(box(placed.slot)) }
                    context.draw(image, in: box(placed.slot.covered(byAspect: Double(image.width) / Double(image.height), focus: placed.shown)))
                    context.restoreGState()
                case .text(let string, let font, let points, let slot, let turned): PageText.draw(string, font: font, size: points, ink: cover.look.ink, in: box(slot), turned: turned, context)
                case .note: break
                }
            }
        }
        return (picture, isWhole)
    }
}

/// Pages at full size as textures, put together from the very pictures the stage shows, so that nobody can tell which of the two
/// is on top. Only a few are kept; a page whose photos have not arrived shows its small picture.
@MainActor final class PageTextures {
    enum Source: Equatable { case page(Page, PageNumber?), cover(Cover, pages: Int) }
    private final class Entry {
        let source: Source, page: PageSpot, photos: [PhotoSpot], width, height: Int
        var texture: MTLTexture?, made: [ObjectIdentifier] = [], used = 0
        init(_ source: Source, _ page: PageSpot, _ photos: [PhotoSpot], _ width: Int, _ height: Int) { self.source = source; self.page = page; self.photos = photos; self.width = width; self.height = height }
    }
    private var kept: [UUID: Entry] = [:], wrapped: [ObjectIdentifier: (surface: IOSurface, texture: MTLTexture)] = [:], clock = 0
    private var soft: (surface: IOSurface, texture: MTLTexture)?
    private static let most = 8
    let kit: TurnerKit
    /// White paper.
    let blank: MTLTexture
    init(_ kit: TurnerKit) {
        self.kit = kit
        blank = kit.device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1, height: 1, mipmapped: false))!
        blank.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8](repeating: 255, count: 4), bytesPerRow: 4)
    }

    func forget() { kept = [:]; wrapped = [:]; soft = nil }
    /// Once a frame.
    func tick() {
        clock += 1
        if kept.count > Self.most { for id in kept.sorted(by: { $0.value.used < $1.value.used }).prefix(kept.count - Self.most).map(\.key) where kept[id]!.used < clock - 1 { kept[id] = nil } }
    }

    /// A picture somebody else has drawn.
    func wrap(_ surface: IOSurface) -> MTLTexture? {
        let id = ObjectIdentifier(surface)
        if let known = wrapped[id] { return known.texture }
        guard let texture = texture(of: surface) else { return nil }
        if wrapped.count > 24 { wrapped = [:] }
        wrapped[id] = (surface, texture)
        return texture
    }
    /// The cover sheet with smaller versions of itself, or the words on the spine, only a few pixels wide there, break up into specks.
    func sheet(_ surface: IOSurface, _ work: MTLCommandBuffer) -> MTLTexture? {
        if let soft, soft.surface === surface { return soft.texture }
        guard let whole = wrap(surface) else { return nil }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: whole.width, height: whole.height, mipmapped: true)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
        guard let texture = kit.device.makeTexture(descriptor: d), let copy = work.makeBlitCommandEncoder() else { return whole }
        let origin = MTLOrigin(x: 0, y: 0, z: 0), size = MTLSize(width: whole.width, height: whole.height, depth: 1)
        copy.copy(from: whole, sourceSlice: 0, sourceLevel: 0, sourceOrigin: origin, sourceSize: size, to: texture, destinationSlice: 0, destinationLevel: 0, destinationOrigin: origin)
        copy.generateMipmaps(for: texture)
        copy.endEncoding()
        soft = (surface, texture)
        return texture
    }
    private func texture(of surface: IOSurface) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: surface.width, height: surface.height, mipmapped: false)
        d.usage = .shaderRead
        return kit.device.makeTexture(descriptor: d, iosurface: surface, plane: 0)
    }

    /// The page as the stage shows it at this size, or nil while a photo has not even a small picture.
    func full(_ id: UUID, _ source: Source, width: Int, height: Int, scale: Double, stage: Stage, _ work: MTLCommandBuffer, spots: () -> (page: PageSpot, photos: [PhotoSpot])) -> MTLTexture? {
        let entry: Entry
        if let known = kept[id], known.width == width, known.height == height, known.source == source { entry = known } else {
            let new = spots()
            entry = Entry(source, new.page, new.photos, width, height)
            entry.texture = kept[id].flatMap { $0.width == width && $0.height == height ? $0.texture : nil }
            kept[id] = entry
        }
        entry.used = clock
        // The same choice as in `StageView.draw`.
        var pictures: [Pictures.Picture] = []
        for spot in entry.photos {
            let r = spot.place.rect
            func best(_ aspect: Double) -> Pictures.Picture? {
                let across = max(r.width, r.height * aspect) * max(spot.crop.zoom, 1)
                return stage.pictures.best(spot.photo.id, Pictures.size(for: max(across, across / aspect) * scale, aspect: aspect))
            }
            guard let first = best(spot.photo.aspect) else { return nil }
            let real = first.aspect(of: spot.photo)
            pictures.append(real == spot.photo.aspect ? first : best(real) ?? first)
        }
        let page = entry.page, k = page.place.rect.width / page.width
        // The words, then every note where it lies.
        var words: [(IOSurface, CGRect)] = []
        for (text, at) in [PagePainter.texts(of: page)].compactMap({ $0 }).map({ ($0.text, $0.area) }) + page.notes.map({ note in let new = PagePainter.text(of: note); return (new.text, Slot(x: note.middle.x + new.area.x, y: note.middle.y + new.area.y, width: new.area.width, height: new.area.height)) }) {
            if let picture = stage.view.painter.picture(of: text, scale: k * scale) { words.append((picture, CGRect(x: at.x * k, y: at.y * k, width: at.width * k, height: at.height * k))) }
        }
        let made = pictures.map { ObjectIdentifier($0.surface) } + words.map { ObjectIdentifier($0.0) }
        if let texture = entry.texture, made == entry.made { return texture }

        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
        guard let texture = entry.texture ?? kit.device.makeTexture(descriptor: d) else { return nil }
        entry.texture = texture; entry.made = made
        let pass = MTLRenderPassDescriptor(), paper = Self.onScreen(page.paper)
        pass.colorAttachments[0].texture = texture; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: Double(paper.x), green: Double(paper.y), blue: Double(paper.z), alpha: 1)
        guard let draw = work.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        draw.setRenderPipelineState(kit.picture)
        func put(_ surface: IOSurface, _ rect: CGRect, _ part: CGRect, isPhoto: Bool) {
            guard let source = self.texture(of: surface) else { return }
            var p = TurnerKit.Picture(rect: SIMD4(Float(rect.minX * scale), Float(rect.minY * scale), Float(rect.maxX * scale), Float(rect.maxY * scale)),
                                      part: SIMD4(Float(part.minX), Float(part.minY), Float(part.width), Float(part.height)), size: SIMD4(Float(width), Float(height), 1, isPhoto ? 1 : 0))
            draw.setVertexBytes(&p, length: MemoryLayout<TurnerKit.Picture>.stride, index: 1); draw.setFragmentBytes(&p, length: MemoryLayout<TurnerKit.Picture>.stride, index: 1)
            draw.setFragmentTexture(source, index: 0)
            draw.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        for (spot, picture) in zip(entry.photos, pictures) {
            let r = spot.place.rect
            if let edge = spot.edge {
                let o = r.insetBy(dx: -edge.width, dy: -edge.width)
                var p = TurnerKit.Picture(rect: SIMD4(Float(o.minX * scale), Float(o.minY * scale), Float(o.maxX * scale), Float(o.maxY * scale)), part: .zero, size: SIMD4(Float(width), Float(height), 0, 0))
                p.colour = paper
                draw.setVertexBytes(&p, length: MemoryLayout<TurnerKit.Picture>.stride, index: 1); draw.setFragmentBytes(&p, length: MemoryLayout<TurnerKit.Picture>.stride, index: 1)
                draw.setFragmentTexture(blank, index: 0)
                draw.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
            if r.width > 0, r.height > 0 { put(picture.surface, r, Crop(x: spot.crop.x, y: spot.crop.y, zoom: max(spot.crop.zoom, 1)).part(of: picture.aspect(of: spot.photo), in: r.size), isPhoto: true) }
        }
        for (picture, rect) in words { put(picture, rect, CGRect(x: 0, y: 0, width: 1, height: 1), isPhoto: false) }
        draw.endEncoding()
        if let blit = work.makeBlitCommandEncoder() { blit.generateMipmaps(for: texture); blit.endEncoding() }
        return texture
    }

    /// In the screen's colours, as everything the turner draws.
    static func onScreen(_ ink: Look.Ink) -> SIMD4<Float> {
        let c = CGColor.ink(ink).converted(to: CGColorSpace(name: CGColorSpace.displayP3)!, intent: .defaultIntent, options: nil)?.components ?? [1, 1, 1, 1]
        return SIMD4(Float(c[0]), Float(c[1]), Float(c[2]), 1)
    }
}

/// The colours of two pages boiled down to twelve by eight spots.
func wash(_ left: IOSurface?, _ right: IOSurface?, paper: SIMD4<Float>, part: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> [SIMD4<Float>] {
    var spots = [SIMD4<Float>](repeating: paper, count: 96)
    let isOne = left === right
    for (side, surface) in [left, right].enumerated() {
        guard let surface else { continue }
        surface.lock(options: .readOnly, seed: nil)
        defer { surface.unlock(options: .readOnly, seed: nil) }
        let bytes = surface.baseAddress.assumingMemoryBound(to: UInt8.self), row = surface.bytesPerRow, columns = isOne ? 12 : 6
        for y in 0..<8 { for x in 0..<columns {
            var sum = SIMD4<Float>()
            for j in 0..<8 { for i in 0..<8 {
                let u = part.minX + part.width * (Double(x) + (Double(i) + 0.5) / 8) / Double(columns), v = part.minY + part.height * (Double(y) + (Double(j) + 0.5) / 8) / 8
                let p = bytes + min(Int(v * Double(surface.height)), surface.height - 1) * row + min(Int(u * Double(surface.width)), surface.width - 1) * 4
                sum += SIMD4(Float(p[2]), Float(p[1]), Float(p[0]), 255)
            } }
            spots[y * 12 + (isOne ? 0 : side * 6) + x] = sum / (64 * 255)
        } }
        if isOne { break }
    }
    for _ in 0..<2 {  // soft enough that no single photo can be made out
        let before = spots
        for y in 0..<8 { for x in 0..<12 {
            var sum = SIMD4<Float>(), count: Float = 0
            for j in max(y - 1, 0)...min(y + 1, 7) { for i in max(x - 1, 0)...min(x + 1, 11) { sum += before[j * 12 + i]; count += 1 } }
            spots[y * 12 + x] = sum / count
        } }
    }
    return spots
}
