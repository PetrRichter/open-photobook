import BookCore
import Foundation
import IOSurface
import QuartzCore

/// Photos ready for the screen. A picture is an IOSurface, so handing it to a layer copies nothing on the main thread.
/// Pictures come in a few sizes; the largest one there is shows until the wanted one has arrived.
@MainActor final class Pictures {
    nonisolated static let sizes = [64, 200, 400, 800, 1600, 4096, 8192]
    /// The smallest pictures are never thrown away: 1500 photos take 20 MB. The others share this much, half a gigabyte on a Mac with eight.
    private static let room = min(900_000_000, Int(ProcessInfo.processInfo.physicalMemory / 16))

    struct Picture {
        let surface: IOSurface, pixels: Int
        /// The shape to show it in: the photo's, unless this is a newer picture that was cropped or turned.
        func aspect(of photo: Photo) -> Double { photo.aspect(in: surface.width, surface.height) }
    }
    struct Wish { let photo: Photo, size: Int, distance: Double }

    let library: PhotoLibrary
    private var kept: [String: [Int: (picture: Picture, used: Int)]] = [:]
    private var clock = 0, total = 0
    private var wishes: [Wish] = []
    private var running: [String: Task<Void, Never>] = [:], failed: [String: Int] = [:]
    /// Pictures from this Mac and pictures that may come from iCloud wait in different lines, so slow ones never hold up the small ones.
    private var quickLane = 0, slowLane = 0
    var arrived: (Photo) -> Void = { _ in }
    /// One could not be loaded.
    var missed: () -> Void = {}
    private let pressure = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)

    init(library: PhotoLibrary) {
        self.library = library
        pressure.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.makeRoom(downTo: Self.room / 3) } }
        pressure.resume()
    }
    deinit { pressure.cancel() }

    /// The longer side of a photo that is shown this large. Only of a very long one, a panorama or a page scrolled through, the largest size is taken: its
    /// shorter side would be too small. For the others it would only cost memory.
    static func size(for pixels: Double, aspect: Double) -> Int {
        let largest = max(aspect, 1 / aspect) > 2.5 ? sizes.count - 1 : sizes.count - 2
        return min(sizes.firstIndex { Double($0) >= pixels * 0.92 } ?? largest, largest)
    }

    /// The best picture so far for this size: that size or, while it is missing, the nearest one, larger ones first.
    func best(_ id: String, _ size: Int) -> Picture? {
        if let old = stale[id] { if has(id, size) { stale[id] = nil } else { return old } }
        guard let all = kept[id] else { return nil }
        clock += 1
        for i in Array(size..<Self.sizes.count) + (0..<size).reversed() {
            if let found = all[i] { kept[id]![i]!.used = clock; return found.picture }
        }
        return nil
    }
    /// What these photos looked like before they were edited shows only until the new pictures are there.
    func forget(_ ids: Set<String>) {
        for id in ids {
            turns[id, default: 0] += 1
            running[id]?.cancel()
            failed[id] = nil
            guard let all = kept[id] else { continue }
            stale[id] = all.max { $0.key < $1.key }?.value.picture
            total -= all.values.reduce(0) { $0 + $1.picture.bytes }
            kept[id] = nil
        }
    }
    private var stale: [String: Picture] = [:]
    /// How often a photo was edited: what was asked for before that and comes later is out of date.
    private var turns: [String: Int] = [:]
    /// There in this size or the next one; a much larger one would flicker when it is shown small.
    func has(_ id: String, _ size: Int) -> Bool { kept[id].map { $0[size] != nil || $0[size + 1] != nil } ?? false }

    /// What is visible now and not there in the right size. Replaces all earlier wishes: what has left the window is not loaded any more.
    func wish(_ new: [Wish]) {
        // Something small for everybody first, then the right size from the middle outwards.
        if Date.now.timeIntervalSince(lastTry) > 30 { failed = [:]; onlyInCloud = []; lastTry = .now }
        wishes = new.sorted { a, b in
            let x = kept[a.photo.id] != nil, y = kept[b.photo.id] != nil
            return x != y ? !x : a.distance < b.distance
        }
        // A photo that takes its time in iCloud must not hold up others after it has left the window.
        let wanted = Set(new.map(\.photo.id))
        for (id, load) in running where !wanted.contains(id) { load.cancel() }
        next()
    }
    var isIdle: Bool { wishes.allSatisfy { has($0.photo.id, $0.size) || failed[$0.photo.id, default: 0] > 2 } && running.isEmpty }

    private func next() {
        for wish in wishes {
            if quickLane >= 6 && slowLane >= 8 { return }
            let id = wish.photo.id
            if running[id] != nil || has(id, wish.size) || failed[id, default: 0] > 2 { continue }
            let first = kept[id] == nil && !onlyInCloud.contains(id), size = first ? min(wish.size, 1) : wish.size
            if first ? quickLane >= 6 : slowLane >= 8 { continue }
            if first { quickLane += 1 } else { slowLane += 1 }
            let turn = turns[id]
            running[id] = Task {
                let (picture, isFine) = await Self.load(id, size, quick: first, library)
                if first { quickLane -= 1 } else { slowLane -= 1 }
                running[id] = nil
                if turn != turns[id] { return next() }
                if let picture {
                    keep(picture, isFine ? size : 0, of: id)
                    if !first || isFine && size == wish.size { stale[id] = nil }
                    arrived(wish.photo)
                } else if !Task.isCancelled {  // one that was scrolled past says nothing about where the photo is
                    if first { onlyInCloud.insert(id) } else { failed[id, default: 0] += 1; missed() }
                }
                next()
            }
        }
    }
    /// Photos of which this Mac has nothing at all: they go to the line that asks iCloud.
    private var onlyInCloud: Set<String> = []
    private var lastTry = Date.now

    private nonisolated static func load(_ id: String, _ size: Int, quick: Bool, _ library: PhotoLibrary) async -> (Picture?, Bool) {
        let pixels = sizes[size]
        let image: CGImage?
        if quick { image = await library.quick(id, pixels: pixels) } else { image = try? await library.image(id, pixels: pixels) }
        guard let image, let picture = Picture(image, atMost: pixels) else { return (nil, false) }
        // The best answer counts as this size even when the photo itself is smaller; a quick one only when it is large enough.
        return (picture, !quick || Double(max(image.width, image.height)) >= Double(pixels) * 0.7)
    }

    private func keep(_ picture: Picture, _ size: Int, of id: String) {
        clock += 1
        if let old = kept[id]?[size] { total -= old.picture.bytes }
        kept[id, default: [:]][size] = (picture, clock)
        total += picture.bytes
        if total > Self.room { makeRoom(downTo: Self.room * 3 / 4) }
    }
    /// Throws out what was not shown for the longest time.
    private func makeRoom(downTo goal: Int) {
        guard total > goal else { return }
        let old = kept.flatMap { id, all in all.filter { $0.key > 0 && ($0.key > 1 || all[0] != nil) }.map { (id, $0.key, $0.value.used, $0.value.picture.bytes) } }.sorted { $0.2 < $1.2 }
        for (id, size, _, bytes) in old {
            if total < goal { break }
            kept[id]![size] = nil; total -= bytes
        }
        // Someone went through a whole library: then even the last pictures of what was seen long ago go.
        if total < goal { return }
        for (id, all) in kept.sorted(by: { $0.value.values.map(\.used).max() ?? 0 < $1.value.values.map(\.used).max() ?? 0 }) {
            if total < goal { break }
            kept[id] = nil; total -= all.values.reduce(0) { $0 + $1.picture.bytes }
        }
    }
}

extension Pictures.Picture {
    var bytes: Int { surface.allocationSize }

    /// Decodes and scales the photo here, off the main thread, so that the screen only has to show it.
    init?(_ image: CGImage, atMost pixels: Int) {
        let scale = min(1, Double(pixels) / Double(max(image.width, image.height)))
        let w = max(1, Int((Double(image.width) * scale).rounded())), h = max(1, Int((Double(image.height) * scale).rounded()))
        let whole = CGRect(x: 0, y: 0, width: w, height: h)
        guard let surface = drawnSurface(w, h, opaque: true, { context in
            // As in the print file: what is clear in a picture becomes white, or it would be black here.
            if image.hasClearParts { context.setFillColor(.white); context.fill(whole) }
            context.interpolationQuality = .high; context.draw(image, in: whole)
        }) else { return nil }
        self.init(surface: surface, pixels: max(w, h))
    }
}

extension CGImage {
    /// Something behind it may show: a logo, a cut-out, many a PNG.
    var hasClearParts: Bool { switch alphaInfo { case .none, .noneSkipFirst, .noneSkipLast: false; default: true } }
}

private let screenColours = CGColorSpace(name: CGColorSpace.displayP3)!

/// Draws into memory that the window server can use as it is.
func drawnSurface(_ width: Int, _ height: Int, opaque: Bool, _ draw: (CGContext) -> Void) -> IOSurface? {
    guard let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: 0x42475241 /* BGRA */]) else { return nil }
    if let colours = screenColours.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, colours) }
    surface.lock(options: [], seed: nil)
    defer { surface.unlock(options: [], seed: nil) }
    let alpha: CGImageAlphaInfo = opaque ? .noneSkipFirst : .premultipliedFirst
    guard let context = CGContext(data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow,
                                  space: screenColours, bitmapInfo: alpha.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
    if !opaque { context.clear(CGRect(x: 0, y: 0, width: width, height: height)) }
    draw(context)
    return surface
}
