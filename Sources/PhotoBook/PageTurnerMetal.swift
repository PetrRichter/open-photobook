import AppKit
import BookCore
import Metal
import QuartzCore
import simd

/// The book as a thing: its cover, its thickness, and leaves of bending paper. With its case it is all of the Book view and lies under the
/// stage's own pages while they show, so that nothing changes when it comes to the top. Without, only the pages that turn show, wherever
/// the stage has its open spread; that is for Live.
@MainActor final class BookTurner: PageTurner {
    let hasCase: Bool
    /// Flow's wall shows only the closed book, without the background: how much of a thing it is, from 0, flat like the stage's cover, to 1.
    private let stands: ((Stage) -> Double)?
    private var tilt = 1.0
    /// The case has been on the screen since it came, so the stage's flat cover can go.
    var isShowing: Bool { isUp && shownFrames > 1 }
    private var shownFrames = 0
    private let metal = CAMetalLayer()
    var layer: CALayer? { metal }

    private(set) var leaves = Leaves(place: 0, last: 0)
    private(set) var small: SmallPages?
    private var textures: PageTextures?
    private static let kit = Task.detached(priority: .userInitiated) { try? TurnerKit() }

    /// Where the open book lies in the window: the middle of its spine, how wide and high a page is, and the front of the cover when it is closed.
    /// `picture` is the size to draw the cover for, when it changes its own all the time.
    struct Shape: Equatable { var middle = CGPoint.zero, side = 0.0, high = 0.0, cover = CGRect.zero, picture: CGSize? }
    private(set) var shape = Shape()
    private var year: YearBook?, spreads: [Spread] = []
    /// Which place the book should lie open at, asked for every frame.
    var wanted: (Stage) -> Int = { _ in 0 }
    var shapeOf: (Stage) -> Shape = { _ in Shape() }
    /// Called every frame, for what else moves in the view; true while something does.
    var alongside: (Double, Stage) -> Bool = { _, _ in false }

    // What changes by itself.
    private var isHere = false, age = 0.0, grown = 0.0, shown = 0.0
    private var leanX = 0.0, leanY = 0.0, leanSpeed = SIMD2<Double>()
    /// How strong the shadow of the case is: none under a cover that lies opened out, which has its own.
    private var ground = 1.0, groundSpeed = 0.0
    private var colours = [SIMD4<Float>](repeating: SIMD4(1, 1, 1, 1), count: 96), washes: [UUID: (made: [ObjectIdentifier?], spots: [SIMD4<Float>])] = [:]
    private var lastPointer: CGPoint?, quietFor = 0.0
    private var drawn: Signature?
    private struct Signature: Equatable { var shape: Shape, size: CGSize, scale: Double, isDark: Bool, year: Int, arrivals: Int, grown: Double, leanX: Double, leanY: Double, ground: Double, position: Double }
    private var yearCount = 0, picturesCount = 0

    init(hasCase: Bool, stands: ((Stage) -> Double)? = nil) {
        self.hasCase = hasCase; self.stands = stands
        metal.pixelFormat = .bgra8Unorm
        metal.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        metal.isOpaque = hasCase && stands == nil; metal.framebufferOnly = true; metal.isHidden = true
        metal.anchorPoint = .zero; metal.zPosition = -1
        metal.contentsGravity = .topLeft
    }

    /// Lies on top of the stage's own pages.
    private(set) var isUp = false { didSet { metal.zPosition = isUp ? 1 : -1 } }
    #if CHECKS
    /// To compare the two: puts the book on top although nothing moves.
    var staysUp = false
    /// Every step waits until its picture is drawn, for whoever steps the stage by itself and takes a picture after each step.
    var waits = false
    /// Milliseconds the graphics chip took for each frame.
    var chipTimes: [Double]?
    /// How many frames drew nothing because macOS had no picture to draw into.
    var late = 0
    #endif

    var isClosed: Bool { leaves.isResting && (leaves.place == 0 || leaves.place == leaves.last + 1) }
    /// Nothing turns, so the stage's own pages can be touched.
    var isFlat: Bool { leaves.isResting && !isUp }

    // MARK: The protocol, for a book without its case

    func turn(to step: Int, on stage: Stage) {
        guard start(stage), let to = place(clamp(leaves.goal + step, 1...max(leaves.last, 1))) else {
            let all = stage.year.spreads, at = all.firstIndex { $0.id == stage.focused.spread } ?? 0
            return stage.open(all[clamp(at + step, 0...all.count - 1)].id)
        }
        leaves.go(to: to)
        stage.open(spreads[to].id)
    }
    func follow(_ progress: Double, step: Int, on stage: Stage) -> Bool {
        guard leaves.isHeld || start(stage) && place(leaves.goal + step) != nil && leaves.lift(forward: step > 0, at: 0.5, hand: .holding) else { return false }
        leaves.move(to: progress)
        stage.wake()
        return true
    }
    func drop(turned: Bool?, on stage: Stage) {
        guard leaves.isHeld else { return }
        leaves.letGo(turned: turned)
        if spreads[leaves.goal].id != stage.focused.spread { stage.open(spreads[leaves.goal].id) }
        stage.wake()
    }
    func stop() {
        leaves.jump(to: leaves.goal)
        if isUp { isEmpty = false }
        isUp = false; metal.isHidden = true; drawn = nil; textures?.forget()
    }
    /// Without the case: nothing is left in the layer from the last turn, so it may show before its first picture is drawn.
    private var isEmpty = true
    private func place(_ place: Int) -> Int? { (1...max(leaves.last, 1)).contains(place) && leaves.last > 0 && (hasCase || leaves.goal > 0) ? place : nil }
    /// False when it cannot draw here: before Metal is ready, without motion, or when the spread is not in sight.
    private func start(_ stage: Stage) -> Bool {
        prepare(stage)
        if hasCase || !leaves.isResting { return textures != nil }
        guard textures != nil, !stage.reduceMotion, let open = stage.focused.spread, let at = stage.year.spreads.firstIndex(where: { $0.id == open }), at > 0 else { return false }
        read(stage)
        leaves.jump(to: at)
        return true
    }

    /// Compiling the shaders takes a moment, so a view calls this early.
    func prepare(_ stage: Stage, sharing known: SmallPages? = nil) {
        stage.view.add(self)
        if small == nil {
            small = known ?? SmallPages(library: stage.model.library)
            if known == nil { small!.arrived = { [weak stage] in stage?.wake() } }
            Task { if let kit = await Self.kit.value { metal.device = kit.device; textures = PageTextures(kit); stage.wake() } }
        }
    }

    // MARK: One frame

    func step(_ dt: Double, on stage: Stage) -> Bool {
        guard let textures else { return false }
        return hasCase ? stepBook(dt, stage, textures) : stepPages(dt, stage, textures)
    }

    private func read(_ stage: Stage) {
        let now = stage.year
        if year == now { return }
        // Where a leaf on its way is going, not where it came from: it would snap back and turn again.
        let open = spreads.indices.contains(leaves.goal) ? spreads[leaves.goal].id : nil, wasBack = !spreads.isEmpty && leaves.goal == leaves.last + 1
        let old = spreads.map(\.id)
        year = now; spreads = now.spreads; yearCount += 1; leaves.tall = now.tall
        if spreads.map(\.id) != old {  // pages came, went or moved: the open ones stay open
            let last = spreads.count - 1
            leaves.jump(to: wasBack ? last + 1 : open.flatMap { id in spreads.firstIndex { $0.id == id } } ?? 0, last: last)
        }
    }

    /// Without the case: over the stage only while something turns, and until the stage's pages lie where the turned ones do.
    private func stepPages(_ dt: Double, _ stage: Stage, _ textures: PageTextures) -> Bool {
        guard !leaves.isResting || isUp else {
            // A picture to draw into is waited for now, not when the page is touched.
            if stage.kind == .live, metal.device != nil, fit(stage) { next.ask(metal) }
            return false
        }
        read(stage)
        shape = shapeOf(stage)
        // Something else may have opened another spread meanwhile.
        if !leaves.isHeld, let open = spreads.firstIndex(where: { $0.id == stage.focused.spread }), open != leaves.goal { if open == 0 { stop(); return false }; leaves.go(to: open) }
        let moves = leaves.step(dt)
        if !leaves.isResting { isUp = true; age = 0 } else { age += dt }
        if leaves.isResting, age > 0.05, !stage.view.movesThings || age > 1.5 {
            isEmpty = clear(textures)
            if !isEmpty, age < 2 { return true }
            isUp = false; metal.isHidden = true; drawn = nil; textures.forget()
            return false
        }
        metal.isHidden = false; metal.opacity = 1; grown = 0
        if moves || isLate || drawn == nil { show(stage, textures) }
        return true
    }

    private func stepBook(_ dt: Double, _ stage: Stage, _ textures: PageTextures) -> Bool {
        if stands.map({ $0(stage) > 0 }) ?? (stage.kind == .book) != isHere {
            isHere.toggle()
            age = 0; shownFrames = 0
            if isHere {
                year = nil; read(stage)
                leaves.jump(to: wanted(stage))
                grown = 0; leanX = 0; leanY = 0; leanSpeed = .zero; ground = 1; groundSpeed = 0; isUp = false; quietFor = 0
                colours = target()
            } else if stage.isQuiet { stage.isQuiet = false }
        }
        shown = stage.reduceMotion ? (isHere ? 1 : 0) : clamp(shown + (isHere ? dt / 0.45 : -dt / 0.3), 0, 1)
        // Flat, the case and the stage's cover look the same, so they change places at once.
        if stands != nil, isHere || stage.kind == .flow { shown = isHere ? 1 : 0 }
        metal.opacity = Float(smooth(shown)); metal.isHidden = shown == 0
        if !isHere {
            if shown == 0 { textures.forget(); washes = [:]; drawn = nil } else if !isUp, grown > 0 { grown = 0; show(stage, textures) }
            return shown > 0
        }
        age += dt
        read(stage)
        let isAside = follow(shapeOf(stage), dt, stage)
        small?.want(stage.year, around: leaves.place)

        // Where it should lie open: whoever changes the spread under the eye makes the pages turn.
        let goal = wanted(stage)
        var moves = false
        if goal != leaves.goal, !leaves.isHeld {
            if stage.reduceMotion { stage.fade(); leaves.jump(to: goal) } else if grown < 1 { leaves.jump(to: goal) } else { leaves.go(to: goal) }
            moves = true
        }
        let others = alongside(dt, stage)
        if leaves.step(dt) { moves = true }

        // The case grows out from under the pages once they have landed here from another view.
        if let stands { grown = stands(stage); tilt = grown } else if grown < 1, age > 0.12, !stage.view.movesThings || age > 2 { grown = stage.reduceMotion ? 1 : min(grown + dt / 0.35, 1) }

        // Closed, the book leans with the pointer, unless its cover is being worked on.
        let isWorkedOn = stage.drag != nil || stage.focused.photo != nil || stage.focused.page != nil, isStraight = isWorkedOn && leaves.place == 0 || grown == 0
        let eye = lean(stage), wantedX = isStraight ? 0 : eye.x, wantedY = isStraight ? 0 : eye.y
        if stage.reduceMotion { leanX = wantedX; leanY = wantedY } else {
            let s = SpringStep(stiffness: isStraight ? 15 : 7.5, damping: 0.95, dt: dt), x = leanX - wantedX, y = leanY - wantedY, v = leanSpeed
            leanX = wantedX + s.xx * x + s.xv * v.x; leanY = wantedY + s.xx * y + s.xv * v.y
            leanSpeed = SIMD2(s.vx * x + s.vv * v.x, s.vx * y + s.vv * v.y)
            if abs(x) + abs(y) < 0.0002, abs(v.x) + abs(v.y) < 0.002 { leanX = wantedX; leanY = wantedY; leanSpeed = .zero }
        }
        let leans = isClosed && (leanX != wantedX || leanY != wantedY)

        // It goes as back and spine come out from under the front, on the same spring.
        let isOut = stands == nil && isStraight && isClosed && (stage.tools as? Tools)?.isCoverOpen == true, wantedGround = isOut ? 0.0 : 1
        if stage.reduceMotion { ground = wantedGround; groundSpeed = 0 } else if ground != wantedGround || groundSpeed != 0 {
            let s = SpringStep(stiffness: StageView.springs[4].0, damping: StageView.springs[4].1, dt: dt), x = ground - wantedGround, v = groundSpeed
            ground = wantedGround + s.xx * x + s.xv * v; groundSpeed = s.vx * x + s.vv * v
            if abs(ground - wantedGround) < 0.002, abs(groundSpeed) < 0.02 { ground = wantedGround; groundSpeed = 0 }
        }
        let fades = ground != wantedGround

        // Over or under the stage's own pages. They look the same, so it only matters that both are ready.
        let isBent = !leaves.isResting || isClosed && !(isStraight && leanX == 0 && leanY == 0)
        if isBent { isUp = grown > 0 && drawn != nil }
        else if isUp, isWorkedOn || !stage.view.movesThings && isReady(stage) { isUp = false }
        #if CHECKS
        if staysUp { isUp = true }
        #endif

        // The background follows the pages.
        let wash = target()
        var far: Float = 0
        let part = Float(stage.reduceMotion ? 1 : approach(0.16, dt))
        for i in 0..<96 { let d = wash[i] - colours[i]; colours[i] += d * part; far = max(far, abs(d.x), abs(d.y), abs(d.z)) }
        if far < 0.002 { colours = wash }

        let new = Signature(shape: shape, size: stage.window, scale: scale(stage), isDark: isDark(stage), year: yearCount, arrivals: (small?.arrivals ?? 0) + stage.view.arrivals, grown: grown, leanX: leanX, leanY: leanY, ground: ground, position: leaves.position)
        if new != drawn || far >= 0.002 || moves || isLate { drawn = new; show(stage, textures) }
        let waits = rests(dt, stage, isWorkedOn)
        return moves || others || leans || fades || isAside || isLate || far >= 0.002 || grown < 1 && stands == nil || stands != nil && shownFrames < 3 || shown < 1 || isUp && !isBent || waits
    }

    /// When the side bar opens, the case glides aside with the stage's pages, on the same spring. True while it does.
    private func follow(_ new: Shape, _ dt: Double, _ stage: Stage) -> Bool {
        func numbers(_ s: Shape) -> SIMD8<Double> { SIMD8(s.middle.x, s.middle.y, s.side, s.cover.minX, s.cover.minY, s.cover.width, s.cover.height, s.high) }
        if inset != stage.inset {
            if grown > 0, shape.side > 0, !stage.reduceMotion { drift = numbers(shape) - numbers(new) }
            inset = stage.inset
        }
        shape = new
        if drift == .zero { return false }
        let s = SpringStep(stiffness: StageView.springs[4].0, damping: StageView.springs[4].1, dt: dt), away = drift
        drift = s.xx * away + s.xv * driftSpeed; driftSpeed = s.vx * away + s.vv * driftSpeed
        if (0..<8).allSatisfy({ abs(drift[$0]) < 0.1 && abs(driftSpeed[$0]) < 2 }) { drift = .zero; driftSpeed = .zero; return true }
        shape.middle.x += drift[0]; shape.middle.y += drift[1]; shape.side += drift[2]; shape.high += drift[7]
        shape.cover = CGRect(x: new.cover.minX + drift[3], y: new.cover.minY + drift[4], width: new.cover.width + drift[5], height: new.cover.height + drift[6])
        return true
    }
    private var inset = 0.0, drift = SIMD8<Double>(), driftSpeed = SIMD8<Double>()

    /// Whether everything on the open pages has a picture; until then the turner's small ones look better than gaps.
    private func isReady(_ stage: Stage) -> Bool {
        guard spreads.indices.contains(leaves.place) else { return true }
        let spread = spreads[leaves.place], photos = [spread.left, spread.right].compactMap { $0 }.flatMap(\.placed).filter { $0.slot != .none }
        return photos.allSatisfy { stage.pictures.best($0.id, 0) != nil } || stage.pictures.isIdle
    }

    private func lean(_ stage: Stage) -> (x: Double, y: Double) {
        let mirrored = leaves.place > 0 ? -1.0 : 1.0
        guard !stage.reduceMotion, let p = stage.view.pointer, stage.window.width > 0 else { return (0.13, 0.4 * mirrored) }
        let x = clamp((p.x / stage.window.width - 0.5) * 2, -1, 1), y = clamp((p.y / stage.window.height - 0.5) * 2, -1, 1)
        return (0.12 - y * 0.12, 0.3 * mirrored + x * 0.2)
    }

    /// When the pointer has not moved for a while only the book is left. True while that is still to come.
    private func rests(_ dt: Double, _ stage: Stage, _ isWorkedOn: Bool) -> Bool {
        let p = stage.view.pointer
        if p != lastPointer || isWorkedOn || !leaves.isResting || stage.isHeld { lastPointer = p; quietFor = 0; if stage.isQuiet { stage.isQuiet = false } }
        // Whoever reads the controls aloud, goes through them with keys or has the pointer on one needs them to stay.
        let reader = NSWorkspace.shared, focus = stage.view.window?.firstResponder
        let hasFocus = focus != nil && focus !== stage.view && focus !== stage.view.window
        if reader.isVoiceOverEnabled || reader.isSwitchControlEnabled || hasFocus || stage.view.isOnControl {
            quietFor = 0
            if stage.isQuiet { stage.isQuiet = false }
            return false
        }
        // On the controls it only waits for the next click.
        let isBusy = isClosed || stage.guide.isOn || isWorkedOn || grown < 1 || p.map { $0.y < 60 || $0.y > shape.middle.y + shape.high / 2 + 10 } ?? false
        if isBusy || stage.isQuiet { return false }
        quietFor += dt
        if quietFor > 2.8 { stage.isQuiet = true }
        return true
    }

    // MARK: Hands

    /// A point of the window in the space of a leaf, seen at the height at which its held point is.
    func onLeaf(_ p: CGPoint, forward: Bool) -> CGPoint {
        var z = 0.0
        if let leaf = leaves.leaves.last, leaf.hand != nil, let bend = leaf.bend {
            let beyond = bend.x + leaf.corner.y * bend.y - bend.line
            z = bend.radius * (1 - cos(min(beyond / bend.radius, Double.pi)))
        }
        let k = (eye - z) / eye / shape.side
        return CGPoint(x: (p.x - shape.middle.x) * k * (forward ? 1 : -1), y: (p.y - shape.middle.y) * k)
    }
    func lift(forward: Bool, at y: Double, hand: Leaf.Hand) -> Bool { textures != nil && grown == 1 && leaves.lift(forward: forward, at: y, hand: hand) }
    func move(to p: CGPoint) { leaves.move(to: p) }
    func move(to progress: Double) { leaves.move(to: progress) }
    /// Returns the place where the book will lie.
    func letGo(turned: Bool? = nil) -> Int { leaves.letGo(turned: turned); return leaves.goal }

    // MARK: Drawing

    /// The eye is this many page widths away.
    private var eye: Double { 3.6 * max(shape.high / max(shape.side, 1), 1) }
    private func scale(_ stage: Stage) -> Double { Double(stage.view.window?.backingScaleFactor ?? 2) }
    private func isDark(_ stage: Stage) -> Bool { stage.view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }

    private let next = NextPicture()
    private var isLate = false
    /// Makes the layer as large as the window; false when there is none.
    private func fit(_ stage: Stage) -> Bool {
        let size = stage.window, scale = scale(stage), pixels = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        guard pixels.width > 0, pixels.height > 0 else { return false }
        metal.bounds = CGRect(origin: .zero, size: size); metal.position = .zero; metal.contentsScale = scale
        if metal.drawableSize != pixels { metal.drawableSize = pixels }
        return true
    }
    /// Draws nothing into the layer; false when macOS has no picture for it yet.
    private func clear(_ textures: PageTextures) -> Bool {
        guard let drawable = next.take(), let work = textures.kit.queue.makeCommandBuffer() else { next.ask(metal); return false }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        work.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        work.present(drawable); work.commit()
        return true
    }
    private func show(_ stage: Stage, _ textures: PageTextures) {
        let old = metal.drawableSize
        guard fit(stage) else { return }
        let size = stage.window, scale = scale(stage), pixels = metal.drawableSize, isResized = old != pixels
        // With a picture of an earlier turn in it, the first new one has to be there before the layer shows.
        var isFirst = !hasCase && drawn == nil && !isEmpty
        #if CHECKS
        isFirst = isFirst || waits
        #endif
        let known = next.take(), picture = isResized || isFirst ? metal.nextDrawable() : known
        defer { next.ask(metal) }
        isLate = picture?.texture.width != Int(pixels.width) || picture?.texture.height != Int(pixels.height)
        guard !isLate, let drawable = picture, let work = textures.kit.queue.makeCommandBuffer() else {
            #if CHECKS
            late += 1
            #endif
            return
        }
        draw(into: drawable.texture, stage, textures, work)
        #if CHECKS
        if chipTimes != nil { work.addCompletedHandler { work in
            let ms = (work.gpuEndTime - work.gpuStartTime) * 1000
            DispatchQueue.main.async { MainActor.assumeIsolated { self.chipTimes?.append(ms) } }
        } }
        #endif
        work.present(drawable); work.commit(); shownFrames += 1
        if isFirst { work.waitUntilCompleted() }
        if drawn == nil { drawn = Signature(shape: shape, size: size, scale: scale, isDark: false, year: 0, arrivals: 0, grown: 0, leanX: 0, leanY: 0, ground: 1, position: 0) }
    }

    private var soft: MTLTexture?, depth: MTLTexture?
    private func draw(into target: MTLTexture, _ stage: Stage, _ textures: PageTextures, _ work: MTLCommandBuffer) {
        let kit = textures.kit
        textures.tick()
        if soft?.width != target.width || soft?.height != target.height {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: target.width, height: target.height, mipmapped: false)
            d.textureType = .type2DMultisample; d.sampleCount = 4; d.usage = .renderTarget
            d.storageMode = kit.device.supportsFamily(.apple1) ? .memoryless : .private  // the chips of Intel Macs know no other
            soft = kit.device.makeTexture(descriptor: d)
            d.pixelFormat = .depth32Float
            depth = kit.device.makeTexture(descriptor: d)
        }
        // Pages are put together first, in work of their own before the picture.
        let sheets = leaves.leaves.filter { !$0.isBoard }, hasPages = !spreads.isEmpty && leaves.last > 0 && grown > 0 || !hasCase
        let left = max(leaves.leaves.reduce(leaves.place) { min($0, $1.low) }, 1), right = min(leaves.leaves.reduce(leaves.place) { max($0, $1.high) }, leaves.last)
        func paper(_ place: Int, _ side: PageSpot.Side, isSmall: Bool = false) -> MTLTexture? { hasPages ? texture(place, side, isSmall: isSmall, stage, textures, work) : nil }
        let leftPage = paper(left, .left), rightPage = paper(right, .right)
        let sides = sheets.map { leaf in
            let front = paper(leaf.low, .right, isSmall: leaf.isSmall), back = paper(leaf.high, .left, isSmall: leaf.isSmall)
            return leaf.isForward ? (front, back) : (back, front)
        }
        let isFrontOpen = leaves.front >= .pi, isBackOpen = leaves.back >= .pi
        let flips = !isBackOpen, angle = flips ? leaves.back : leaves.front, open = angle / .pi
        let front = hasCase && grown > 0 && !flips && open < 1 ? coverTexture(stage, textures, work) : nil, sheet = small?.cover.flatMap { textures.sheet($0, work) }

        let pass = MTLRenderPassDescriptor()
        let colour = pass.colorAttachments[0]!
        colour.texture = soft; colour.resolveTexture = target; colour.loadAction = .clear; colour.storeAction = .multisampleResolve
        colour.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.depthAttachment.texture = depth; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.clearDepth = 1; pass.depthAttachment.storeAction = .dontCare
        guard let e = work.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { e.endEncoding() }

        let S = Float(shape.side), H = Float(shape.high), size = stage.window, isDark = isDark(stage)
        let mm = S / Float(PageSize.trim), sheetSize = year?.sheet ?? CoverSheet(pages: 0)
        let board = 2.6 * mm, thick = max(Float(sheetSize.spine) - 5.2, 6) * mm
        let coverSize = SIMD2(Float(sheetSize.trimmedFront.width), Float(sheetSize.trimmedFront.height)) * mm
        let mirror: Float = flips ? -1 : 1, far = Float(eye) * S

        var world = TurnerKit.World()
        world.view = SIMD4(Float(size.width / 2), Float(size.height / 2), Float(shape.middle.x - size.width / 2), Float(shape.middle.y - size.height / 2))
        world.more = SIMD4(far, S, isDark ? 1 : 0, H)
        if hasCase, open < 1 {
            let shut = 1 - open, kx = mix(Double(shape.cover.width) / Double(coverSize.x), 1, open), ky = mix(Double(shape.cover.height) / Double(coverSize.y), 1, open)
            // A little further away while the cover stands up, or it would fill the window.
            let to = SIMD3(Float((shape.cover.midX - shape.middle.x) * shut), Float((shape.cover.midY - shape.middle.y) * shut), -0.5 * S * Float(sin(angle)))
            world.matrix = moved(to) * turned(x: Float(leanX * tilt * shut)) * turned(y: Float(leanY * tilt * shut)) * scaled(SIMD3(Float(kx), Float(ky), Float(ky))) * moved(SIMD3(-coverSize.x / 2 * mirror * Float(shut), 0, -board * Float(shut)))
        }
        e.setVertexBytes(&world, length: MemoryLayout<TurnerKit.World>.stride, index: 1); e.setFragmentBytes(&world, length: MemoryLayout<TurnerKit.World>.stride, index: 1)
        e.setDepthStencilState(kit.flat)
        if hasCase {
            if stands == nil {
                e.setRenderPipelineState(kit.backdrop)
                e.setFragmentBytes(colours, length: 96 * 16, index: 2)
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            if grown == 0 { return }
            drawCase()
        }

        // The open pages, and the leaves on their way.
        e.setRenderPipelineState(kit.page); e.setDepthStencilState(kit.solid)
        e.setVertexBuffer(kit.grid, offset: 0, index: 0)
        var shades = TurnerKit.Shades()
        let bends = sheets.map { leaf in leaf.bend.map { SIMD4(Float($0.x), Float($0.y), Float($0.line) * S, Float($0.radius) * S) } ?? SIMD4<Float>(1, 0, 0, 0) }
        shades.count.x = Float(min(sheets.count, 8))
        withUnsafeMutableBytes(of: &shades) { raw in
            let all = raw.bindMemory(to: SIMD4<Float>.self)
            for i in 0..<min(sheets.count, 8) { all[1 + i] = bends[i]; all[9 + i].x = sheets[i].isForward ? 1 : -1 }
        }
        e.setFragmentBytes(&shades, length: MemoryLayout<TurnerKit.Shades>.stride, index: 3)
        func lay(_ first: MTLTexture?, _ second: MTLTexture?, _ paper: TurnerKit.Paper) {
            let index = second == nil ? kit.flatIndex : kit.gridIndex
            guard let first else { return }
            var paper = paper
            e.setVertexBytes(&paper, length: MemoryLayout<TurnerKit.Paper>.stride, index: 2); e.setFragmentBytes(&paper, length: MemoryLayout<TurnerKit.Paper>.stride, index: 2)
            e.setFragmentTexture(first, index: 0); e.setFragmentTexture(second ?? first, index: 1)
            e.drawIndexedPrimitives(type: .triangle, indexCount: index.length / 2, indexType: .uint16, indexBuffer: index, indexBufferOffset: 0)
        }
        // Under a cover that is almost shut it is dark.
        let light = 1 - 0.55 * Float(pow(1 - open, 1.3))
        /// `isRight` is a page whose spine is at its left edge; the board's own pages come along with it.
        func flat(_ texture: MTLTexture?, isRight: Bool, matrix: simd_float4x4 = matrix_identity_float4x4, side: Float? = nil, light: Float) {
            lay(texture, nil, TurnerKit.Paper(matrix: matrix, info: SIMD4(side ?? (isRight ? 1 : -1), 1, 0, 0), look: SIMD4(light, isRight ? 0 : 1, 0, 0)))
        }
        if hasPages {
            let isShut = open == 0
            if isBackOpen, !isShut { flat(rightPage, isRight: true, light: flips ? 1 : light) }
            if isFrontOpen, !isShut { flat(leftPage, isRight: false, light: flips ? light : 1) }
            if open > 0, open < 1 {
                // The page on the inside of the board.
                let to = Float(angle), bright = clamp(Double((-0.42 * mirror * sin(to) - 0.82 * cos(to)) / 0.82), 0, 1)
                flat(flips ? rightPage : leftPage, isRight: flips, matrix: scaled(SIMD3(mirror, 1, 1)) * moved(SIMD3(0, 0, -pile(thick, other: true, flips) * Float(open))) * turned(y: -to) * moved(SIMD3(0, 0, -0.4)), side: 1, light: Float(0.45 + 0.55 * bright))
            }
            for (i, leaf) in sheets.enumerated() {
                let n = Float(sheets.count), j = Float(i)
                lay(sides[i].0, sides[i].1, TurnerKit.Paper(bend: bends[i], info: SIMD4(leaf.isForward ? 1 : -1, 0, n - j, j + 1), look: SIMD4(1, leaf.isForward ? 0 : 1, 0, 0)))
            }
        }

        /// How thick the pile of pages is on one side.
        func pile(_ thick: Float, other: Bool, _ flips: Bool) -> Float {
            let share = leaves.last > 1 ? Float(clamp((leaves.position - 1) / Double(leaves.last - 1), 0, 1)) : flips ? 1 : 0
            // Never nothing: page and board in one plane would fight for who is seen.
            return max(thick * (other != flips ? share : 1 - share), 0.6)
        }

        func drawCase() {
            let g = Float(smooth(grown)), o = Float(open), here = pile(thick, other: false, flips), there = pile(thick, other: true, flips)
            let flip = scaled(SIMD3(mirror, 1, 1))
            /// The piles spread a little when the book lies open, so that their edges show beside the page, more where there are more pages.
            func fan(_ pile: Float) -> Float { o * (g * pile * 0.24 + S * pile / far) }
            func rim(_ pile: Float) -> (x: Float, y: Float) {
                (S + (coverSize.x - S) * g + fan(pile) + o * S * board / far, H / 2 + (coverSize.y - H) / 2 * g + o * H / 2 * (pile + board) / far)
            }
            let base = rim(here), other = rim(there)

            // On the ground below.
            e.setRenderPipelineState(kit.shadow)
            let strength = g * Float(clamp(ground, 0, 1))
            let outer = base.x, inner = open < 1 ? min(cos(Float(angle)) * coverSize.x, -board) : -other.x
            for (soft, dark, down, z) in [(S * 0.15, Float(isDark ? 0.6 : 0.3), S * 0.075, -thick * 2.4), (S * 0.03, isDark ? 0.45 : 0.3, S * 0.012, -thick - board * 2)] {
                var s = TurnerKit.Shadow(box: SIMD4(mirror > 0 ? inner : -outer, -base.y + down, mirror > 0 ? outer : -inner, base.y + down), info: SIMD4(soft, dark * strength, z, 0))
                e.setVertexBytes(&s, length: MemoryLayout<TurnerKit.Shadow>.stride, index: 2); e.setFragmentBytes(&s, length: MemoryLayout<TurnerKit.Shadow>.stride, index: 2)
                e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }

            e.setRenderPipelineState(kit.box); e.setDepthStencilState(kit.solid)
            e.setVertexBuffer(kit.cube, offset: 0, index: 0)
            let cloth = clothColour()
            func box(_ low: SIMD3<Float>, _ high: SIMD3<Float>, _ kind: Float, matrix: simd_float4x4 = matrix_identity_float4x4, colour: SIMD4<Float>, spreadX: Float = 0, spreadY: Float = 0, sheets: Float = 1, picture: SIMD4<Float> = SIMD4(0, 1, 0, 0), _ texture: MTLTexture? = nil) {
                var b = TurnerKit.Box(matrix: flip * matrix, low: SIMD4(low, spreadY), high: SIMD4(high, 0), colour: colour, info: SIMD4(kind, spreadX, 0, sheets), picture: picture)
                b.colour.w = texture == nil ? 0 : 1
                e.setVertexBytes(&b, length: MemoryLayout<TurnerKit.Box>.stride, index: 2); e.setFragmentBytes(&b, length: MemoryLayout<TurnerKit.Box>.stride, index: 2)
                if let texture { e.setFragmentTexture(texture, index: 0) } else { e.setFragmentTexture(sheet ?? textures.blank, index: 0) }
                e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 36)
            }
            // The pages, the board they lie on, the board that opens, and the spine between the two.
            let paper = SIMD4<Float>(0.972, 0.97, 0.965, 1)
            if here > 0.5 { box(SIMD3(0, -H / 2, -here), SIMD3(S, H / 2, -0.35), 2, colour: paper, spreadX: fan(here), spreadY: o * H / 2 * here / far, sheets: max(here / (0.42 * mm), 1)) }
            if there > 0.5, open >= 1 { box(SIMD3(0, -H / 2, -there), SIMD3(S, H / 2, -0.35), 2, matrix: scaled(SIMD3(-1, 1, 1)), colour: paper, spreadX: fan(there), spreadY: H / 2 * there / far, sheets: max(there / (0.42 * mm), 1)) }
            let trimmed = Float(sheetSize.trimmed.width), backPart = Float(sheetSize.trimmedBack.width) / trimmed, spinePart = Float(sheetSize.spine) / trimmed
            box(SIMD3(0, -base.y, -here - board), SIMD3(base.x, base.y, -here), 0, colour: cloth, picture: flips ? SIMD4(backPart + spinePart, 1, 0, 0) : SIMD4(backPart, 0, 0, 0), sheet)
            let turn = moved(SIMD3(0, 0, -there * o)) * turned(y: -Float(angle))
            let groove = Float(sheetSize.fold) / Float(sheetSize.trimmedFront.width) * 0.55
            // Seen straight on, the closed cover looks just like the stage's flat one; as soon as it moves it is a thing in the light.
            let light = Float(max(smooth(hypot(leanX, leanY) * tilt * 12), smooth(open * 8)))
            if !flips, let front { box(SIMD3(0, -other.y, 0), SIMD3(mix(coverSize.x, other.x, o), other.y, board), 1, matrix: turn, colour: cloth, picture: SIMD4(0, 1, groove, light), front) }
            else { box(SIMD3(0, -other.y, 0), SIMD3(mix(coverSize.x, other.x, o), other.y, board), 1, matrix: turn, colour: cloth, picture: flips ? SIMD4(backPart, 0, groove, light) : SIMD4(backPart + spinePart, 1, groove, light), sheet) }
            if open < 0.4 {
                let top = mix(board, -here, Float(open / 0.4))
                box(SIMD3(-board, -base.y, -here - board), SIMD3(0, base.y, top), 3, colour: cloth, picture: flips ? SIMD4(backPart + spinePart, backPart, 0, 0) : SIMD4(backPart, backPart + spinePart, 0, 0), sheet)
            }
        }
    }

    private func texture(_ place: Int, _ side: PageSpot.Side, isSmall: Bool, _ stage: Stage, _ textures: PageTextures, _ work: MTLCommandBuffer) -> MTLTexture? {
        guard spreads.indices.contains(place), let page = (side == .left ? spreads[place].left : spreads[place].right).map(spreads[place].shown), let month = spreads[place].month else { return textures.blank }
        let picture = small?.picture(page.id), scale = scale(stage), pixels = Int((shape.side * scale).rounded()), high = Int((shape.high * scale).rounded())
        if isSmall, let picture { return textures.wrap(picture) }
        let number = year?.pageNumbers?[spreads[place], isLeft: side == .left]
        let full = textures.full(page.id, .page(page, number), width: pixels, height: high, scale: scale, stage: stage, work) {
            var names = PhotoNames()
            return page.spots(at: CGRect(x: 0, y: 0, width: shape.side, height: shape.high), side: side, month: month, spread: spreads[place].id, number: number, isHalf: true, names: &names)
        }
        return full ?? picture.flatMap(textures.wrap) ?? textures.blank
    }
    private func coverTexture(_ stage: Stage, _ textures: PageTextures, _ work: MTLCommandBuffer) -> MTLTexture? {
        guard let year, let id = spreads.first?.id else { return nil }
        let scale = scale(stage), r = CGRect(origin: .zero, size: shape.picture ?? shape.cover.size)
        return textures.full(id, .cover(year.cover, pages: year.pages.count), width: Int((r.width * scale).rounded()), height: Int((r.height * scale).rounded()), scale: scale, stage: stage, work) {
            year.coverSpots(at: CGRect(origin: .zero, size: r.size), isFitted: stands == nil)
        }
    }

    // MARK: Colours

    /// Of the place the book lies open at; between two while pages turn.
    private func target() -> [SIMD4<Float>] {
        let p = clamp(leaves.position, 0, Double(leaves.last + 1)), low = Int(p), part = Float(p - Double(low))
        let a = colours(of: low)
        if part < 0.001 { return a }
        return zip(a, colours(of: low + 1)).map { $0 + ($1 - $0) * part }
    }
    private func colours(of place: Int) -> [SIMD4<Float>] {
        guard let first = spreads.first else { return colours }
        let isCover = place <= 0 || place >= spreads.count, spread = isCover ? first : spreads[place]
        let left = isCover ? small?.cover : small?.picture(spread.left?.id), right = isCover ? left : small?.picture(spread.right?.id)
        let made = [left, right].map { $0.map { ObjectIdentifier($0) } }
        if let known = washes[spread.id], known.made == made { return known.spots }
        let paper = PageTextures.onScreen(isCover ? year?.cover.look.paper ?? Look.white.paper : spread.left?.appearance.paper ?? Look.white.paper)
        let spots = wash(left, right, paper: paper, part: isCover ? CGRect(x: 0.53, y: 0, width: 0.47, height: 1) : CGRect(x: 0, y: 0, width: 1, height: 1))
        washes[spread.id] = (made, spots)
        return spots
    }
    /// The cover's paper goes around the edges of the boards: its colours, a little darker.
    private func clothColour() -> SIMD4<Float> {
        let all = colours(of: 0).reduce(SIMD4<Float>(), +) / 96, grey = (all.x + all.y + all.z) / 3
        let vivid = simd_clamp(SIMD4(repeating: grey) + (all - SIMD4(repeating: grey)) * 1.6, SIMD4(repeating: 0), SIMD4(repeating: 1))
        return vivid * 0.72 + SIMD4(0.11, 0.14, 0.19, 1) * 0.28
    }
}

/// Asking macOS for the next picture to draw into can block for several frames, so it is asked in the background, one ahead.
private final class NextPicture: @unchecked Sendable {
    private let queue = DispatchQueue(label: "turner.pictures", qos: .userInteractive), lock = NSCondition()
    private var picture: CAMetalDrawable?, isAsked = false

    func ask(_ metal: CAMetalLayer) {
        let isNew = lock.withLock { defer { isAsked = isAsked || picture == nil }; return picture == nil && !isAsked }
        nonisolated(unsafe) let metal = metal
        if isNew { queue.async { [self] in
            let new = metal.nextDrawable()
            lock.withLock { picture = new; isAsked = false; lock.signal() }
        } }
    }
    /// A picture often comes back just as the next frame begins, so a moment's wait is worth it. More would be felt.
    func take() -> CAMetalDrawable? {
        lock.withLock {
            if picture == nil, isAsked { _ = lock.wait(until: Date(timeIntervalSinceNow: 0.003)) }
            defer { picture = nil }
            return picture
        }
    }
}

private func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
private func moved(_ by: SIMD3<Float>) -> simd_float4x4 { var m = matrix_identity_float4x4; m.columns.3 = SIMD4(by, 1); return m }
private func scaled(_ by: SIMD3<Float>) -> simd_float4x4 { simd_float4x4(diagonal: SIMD4(by, 1)) }
private func turned(x a: Float) -> simd_float4x4 { simd_float4x4(columns: (SIMD4(1, 0, 0, 0), SIMD4(0, cos(a), sin(a), 0), SIMD4(0, -sin(a), cos(a), 0), SIMD4(0, 0, 0, 1))) }
private func turned(y a: Float) -> simd_float4x4 { simd_float4x4(columns: (SIMD4(cos(a), 0, -sin(a), 0), SIMD4(0, 1, 0, 0), SIMD4(sin(a), 0, cos(a), 0), SIMD4(0, 0, 0, 1))) }
