#if CHECKS
import AppKit
import BookCore
import QuartzCore

/// Drives the real window without a person: `./check.sh <Name>` runs `checks[Name]`, which prints `what: true|false` lines and saves
/// pictures of the window. Only in the check build.
@MainActor final class CheckRun {
    let model: BookModel, stage: Stage
    let folder: URL
    private(set) var failed = 0

    /// Packages 3 to 8 have their file ready, so nobody needs to edit this list.
    static let checks: [String: (CheckRun) async -> Void] = [
        "Stage": stageCheck, "Hands": handsCheck, "Canvas": canvasCheck, "Flow": flowCheck, "Live": liveCheck, "Book": bookCheck, "Tools": toolsCheck, "Print": printCheck, "Trips": tripsCheck, "Pictures": picturesCheck, "Overlaps": overlapsCheck, "Intro": introCheck, "Shop": shopCheck, "Notes": notesCheck, "Shapes": shapesCheck, "Suggest": suggestCheck, "Guide": guideCheck, "Languages": languagesCheck, "Gallery": galleryCheck,
        "Showcase": showcase, "ShowPrepare": showPrepare,
    ]

    static func start(_ model: BookModel, _ stage: Stage) async {
        let env = ProcessInfo.processInfo.environment
        guard let name = env["PB_ONLY"], let shots = env["PB_SHOTS"] else { return }
        setvbuf(stdout, nil, _IONBF, 0)
        CrashWords.listen()
        guard let check = checks[name] else { print("no check called \(name); there are", checks.keys.sorted()); exit(1) }
        // Behind other windows macOS would slow the check's clock down.
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "check")
        defer { ProcessInfo.processInfo.endActivity(awake) }
        let run = CheckRun(model, stage, URL(filePath: shots))
        if env["SANDBOX"] != nil { run.expect("runs in Apple's sandbox", env["APP_SANDBOX_CONTAINER_ID"] != nil) }
        // The intro's check goes through the first start itself.
        await run.until("the year is open", within: 20) { stage.size.width > 100 && (name == "Intro" || model.years != nil && !model.loose.isEmpty) }
        model.isUseful = { _, _ in false }  // what Apple says of a painted picture says nothing; a check that needs receipts names them
        run.window?.ignoresMouseEvents = true  // whoever works on this Mac meanwhile does not disturb the check
        run.stage.view.point(to: nil)
        // PB_SIZE=1280x800 gives pictures of 2560 x 1600, which the App Store takes; 1440 x 900 does not fit under the menu bar of a small screen.
        let sides = (env["PB_SIZE"] ?? "1440x900").split(separator: "x").compactMap { Double($0) }
        run.freeWindow()
        run.window?.setContentSize(CGSize(width: sides[0], height: sides[1])); await run.wait(0.3)
        print("the window: \(Int(stage.window.width)) x \(Int(stage.window.height)), on a screen of \(run.window?.screen.map { "\(Int($0.frame.width)) x \(Int($0.frame.height))" } ?? "nothing")\(Self.isSlow ? "; a slow Mac: times are only told" : "")")
        run.expect("the window is as large as the checks count on", abs(stage.window.width - sides[0]) < 1 && stage.window.height > sides[1] - 1)
        // PB_WATCH=1, for someone who looks on: in front of everything and on every desktop, without taking the keyboard.
        if env["PB_WATCH"] != nil, let window = run.window {
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; window.level = .floating
            window.center(); window.orderFrontRegardless(); await run.wait(0.5)
            print("to be seen: \(window.occlusionState.contains(.visible))")
        }
        // The turner's Metal layers stand still then, and the clock runs slower.
        var wasCovered = false
        let watch = Task { while !Task.isCancelled { if run.window?.occlusionState.contains(.visible) == false { wasCovered = true }; try? await Task.sleep(for: .seconds(0.5)) } }
        await check(run)
        watch.cancel()
        if wasCovered { print("The window was covered: do not trust the comparisons of Book and the frame times of this run.") }
        print(run.failed == 0 ? "all checks passed" : "\(run.failed) checks FAILED")
        exit(run.failed == 0 ? 0 : 1)
    }
    private init(_ model: BookModel, _ stage: Stage, _ folder: URL) { self.model = model; self.stage = stage; self.folder = folder }

    var window: NSWindow? { stage.view.window }

    /// PB_SLOW=1, for a virtual Mac without a real graphics chip, like those at GitHub: how long something took is told, never judged, and `until`
    /// waits four times as long. What has to happen stays the same.
    static let isSlow = ProcessInfo.processInfo.environment["PB_SLOW"] != nil

    /// macOS makes no window higher than its screen, and the one at GitHub has 768 points. The checks draw their pictures themselves, so the lower
    /// part may lie outside.
    private func freeWindow() {
        guard let window, let own = object_getClass(window), let method = class_getInstanceMethod(NSWindow.self, #selector(NSWindow.constrainFrameRect(_:to:))) else { return }
        let asAsked: @convention(block) (NSWindow, NSRect, NSScreen?) -> NSRect = { _, frame, _ in frame }
        for type in [NSWindow.self, own] as [AnyClass] { class_replaceMethod(type, #selector(NSWindow.constrainFrameRect(_:to:)), imp_implementationWithBlock(asAsked), method_getTypeEncoding(method)) }
    }

    private let started = CACurrentMediaTime()
    var clock: String { String(format: "%4.1f s  ", CACurrentMediaTime() - started) }
    func expect(_ what: String, _ isTrue: Bool) { print("\(clock)\(what): \(isTrue)"); if !isTrue { failed += 1 } }
    func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    @discardableResult func until(_ what: String, within seconds: Double = 10, _ isDone: () -> Bool) async -> Bool {
        let end = CACurrentMediaTime() + seconds * (Self.isSlow ? 4 : 1)
        while !isDone() { if CACurrentMediaTime() > end { expect(what, false); return false }; await wait(0.03) }
        return true
    }
    /// Like `expect`, for what may take a moment.
    func expectSoon(_ what: String, within seconds: Double = 3, _ isTrue: () -> Bool) async { if await until(what, within: seconds, isTrue) { expect(what, true) } }
    /// Answers the question that is open by clicking one of its buttons, as a person does: the one with this name, else Cancel, else the only one.
    /// Taking a question back in code is something only a check can do, and AppKit crashed now and then when its sheet was closed
    /// that way in the middle of a layout (three of ten runs of Trips).
    func answer(_ name: String? = nil) async {
        guard await until("the question is there", within: 5, { window?.attachedSheet != nil }) else { return }
        await wait(0.5)  // it has come in
        func buttons(_ view: NSView) -> [NSButton] {
            let own: [NSButton] = (view as? NSButton).map { [$0] } ?? []
            return own + view.subviews.flatMap(buttons)
        }
        let all: [NSButton] = window?.attachedSheet?.contentView.map(buttons) ?? []
        var wanted: NSButton?
        if let name { wanted = all.first { $0.title == name } } else { wanted = all.first { $0.keyEquivalent == "\u{1b}" } ?? all.last }
        guard let wanted else { return expect("the question has the button “\(name ?? "Cancel")” among \(all.map(\.title))", false) }
        wanted.performClick(nil)
        await until("the question is gone", within: 5) { window?.attachedSheet == nil }
    }
    /// A time this Mac should keep to.
    func quick(_ what: String, _ milliseconds: Double, under limit: Double) {
        if Self.isSlow { print("\(clock)\(what): \(String(format: "%.1f", milliseconds)) of \(Int(limit)) ms, not judged here") } else { expect(what, milliseconds < limit) }
    }
    /// July's double pages. Most checks go through several of them and would crash without; so they say what is missing and stop.
    func july(atLeast count: Int) -> [Spread]? {
        let july = model.year.spreads.filter { $0.month == 7 }
        print("photos on July's pages:", model.year.month(7)?.pages.map { "\($0.placed.count)" }.joined(separator: " ") ?? "none", "and in its tray:", model.loose[7]?.count ?? 0)
        expect("July has \(count) double pages or more: \(july.count)", july.count >= count)
        return july.count >= count ? july : nil
    }
    /// Until the stage stands still and all pictures are there.
    func settle() async {
        await wait(0.15)
        await until("the stage comes to rest", within: 12) { stage.view.isResting && stage.pictures.isIdle && !model.isArranging }
        await wait(0.25)  // the last pictures fade in
    }
    func dark(_ isDark: Bool) async { NSApp.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua); await wait(0.5) }

    /// Prints how long the app's own work took for each frame while `action` runs.
    func frames(_ what: String, _ action: () async -> Void) async {
        stage.view.frameTimes = []
        let start = CACurrentMediaTime()
        await action()
        let seconds = CACurrentMediaTime() - start
        let times = (stage.view.frameTimes ?? []).sorted()
        stage.view.frameTimes = nil
        guard !times.isEmpty else { return expect("\(what) moved", false) }
        func ms(_ part: Double) -> String { String(format: "%.2f", times[min(Int(Double(times.count) * part), times.count - 1)] * 1000) }
        print("\(clock)frame time, \(what): middle \(ms(0.5)) ms, 95 % \(ms(0.95)) ms, longest \(ms(1)) ms, \(times.count) frames in \(String(format: "%.1f", seconds)) s")
        quick("\(what) stays under 8 ms", times[Int(Double(times.count) * 0.95)] * 1000, under: 8)
    }

    // MARK: Hands

    func click(_ p: CGPoint) { stage.view.pressDown(at: p, time: CACurrentMediaTime()); stage.view.pressUp(at: p, time: CACurrentMediaTime()) }
    /// Presses, moves there in steps, and stays pressed; `release` lets go.
    func drag(from a: CGPoint, to b: CGPoint, seconds: Double = 0.5) async {
        stage.view.pressDown(at: a, time: CACurrentMediaTime())
        let start = CACurrentMediaTime()
        while true {
            let part = min((CACurrentMediaTime() - start) / seconds, 1)
            stage.view.pressMove(to: CGPoint(x: mix(a.x, b.x, smooth(part)), y: mix(a.y, b.y, smooth(part))), time: CACurrentMediaTime())
            if part >= 1 { return }
            await wait(0.008)
        }
    }
    /// Sends a click the way macOS does: through the window and whatever lies over the stage.
    func realClick(_ p: CGPoint) {
        guard let window else { return }
        let at = stage.view.convert(p, to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { window.sendEvent(event) }
        }
    }
    func scroll(_ dy: Int32, dx: Int32 = 0, isWheel: Bool = false, isCommand: Bool = false) {
        guard let event = CGEvent(scrollWheelEvent2Source: nil, units: isWheel ? .line : .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0) else { return }
        event.flags = isCommand ? .maskCommand : []
        // An event without a window counts from the bottom of the screen.
        let at = stage.view.convert(stage.view.pointer ?? CGPoint(x: stage.size.width / 2, y: stage.size.height / 2), to: nil)
        event.location = CGPoint(x: at.x, y: (NSScreen.screens.first?.frame.height ?? 0) - at.y)
        if let event = NSEvent(cgEvent: event) { stage.view.scrollWheel(with: event) }
    }
    func release(at p: CGPoint) { stage.view.pressUp(at: p, time: CACurrentMediaTime()) }
    func press(_ key: String, code: UInt16 = 0) {
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code) { stage.view.keyDown(with: event) }
    }

    // MARK: Pictures

    /// Small photos that lie on glass and keep their colours in `shot`, in the stage's points.
    var smallPictures: () -> [CGRect] = { [] }

    /// The window drawn into a file by the app itself. macOS leaves the glass out of such drawings, and what stands on
    /// it only has the right shape; drawing a thousand layers that way takes seconds. So the stage is drawn by Core Animation into a texture, then each piece of
    /// glass is imitated from it, then the controls are laid over it. The glass in these pictures is a stand-in, the rest is real.
    func shot(_ name: String) {
        guard let window, let all = window.contentView?.superview else { return print("no window") }
        let scale = window.backingScaleFactor, size = all.bounds.size
        guard let whole = stage.view.picture().map({ CIImage(cgImage: $0) }) else { return print("no picture") }
        let background = window.backgroundColor
        stage.view.isEmptied = true; window.isOpaque = false; window.backgroundColor = .clear
        let controls = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        controls.size = size
        all.cacheDisplay(in: all.bounds, to: controls)
        stage.view.isEmptied = false; window.isOpaque = true; window.backgroundColor = background
        // Where the glass is, from the layers that show what is behind them.
        var glass: [CGRect] = []
        func search(_ layer: CALayer, _ root: CALayer) {
            if layer.isHidden || layer.opacity < 0.05 { return }
            if layer === stage.view.layer?.sublayers?.first { return }
            if NSStringFromClass(type(of: layer)).contains("Backdrop") {
                let r = layer.convert(layer.bounds, to: root)
                if r.width > 12, r.height > 12, r.width < size.width * 0.95, !glass.contains(where: { $0.insetBy(dx: -3, dy: -3).contains(r) }) { glass.removeAll { r.insetBy(dx: -3, dy: -3).contains($0) }; glass.append(r) }
            }
            layer.sublayers?.forEach { search($0, root) }
        }
        if let root = all.layer { search(root, root) }
        let isDark = all.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let extent = whole.extent, blurred = whole.clampedToExtent().applyingGaussianBlur(sigma: 9 * scale).cropped(to: extent)
        let context = CGContext(data: nil, width: Int(extent.width), height: Int(extent.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let ci = CIContext()
        guard let base = ci.createCGImage(whole, from: extent), let soft = ci.createCGImage(blurred, from: extent) else { return }
        context.draw(base, in: extent)
        let isFlipped = all.layer?.isGeometryFlipped ?? false || all.layer?.contentsAreFlipped() ?? false
        func sliders(_ view: NSView) -> [CGRect] { ["Slider", "StripView", "MapView", "DatePicker"].contains(where: "\(type(of: view))".contains) ? [view.convert(view.bounds, to: all)] : view.subviews.flatMap(sliders) }
        ink(controls, isDark ? 245 : 28, in: glass.map { isFlipped == all.isFlipped ? $0 : CGRect(x: $0.minX, y: size.height - $0.maxY, width: $0.width, height: $0.height) }, not: sliders(all) + smallPictures().map { stage.view.convert($0, to: all) }, isFlipped: all.isFlipped, scale)
        for r in glass {
            let rect = CGRect(x: r.minX * scale, y: (isFlipped ? size.height - r.maxY : r.minY) * scale, width: r.width * scale, height: r.height * scale)
            let shape = CGPath(roundedRect: rect, cornerWidth: min(rect.height / 2, 24 * scale, rect.width / 2), cornerHeight: min(rect.height / 2, 24 * scale), transform: nil)
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -3 * scale), blur: 14 * scale, color: CGColor(gray: 0, alpha: 0.22))
            context.addPath(shape); context.setFillColor(CGColor(gray: 0.5, alpha: 1)); context.fillPath()
            context.restoreGState()
            context.saveGState()
            context.addPath(shape); context.clip()
            context.draw(soft, in: extent)
            context.setFillColor(isDark ? CGColor(gray: 0.12, alpha: 0.55) : CGColor(gray: 1, alpha: 0.62)); context.fill(rect)
            context.restoreGState()
            context.addPath(shape); context.setStrokeColor(CGColor(gray: 1, alpha: isDark ? 0.18 : 0.7)); context.setLineWidth(scale * 0.75); context.strokePath()
        }
        if let image = controls.cgImage { context.draw(image, in: extent) }
        guard let image = context.makeImage() else { return }
        let url = folder.appending(path: "\(name).jpg")
        try? NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])?.write(to: url)
        print("picture:", url.lastPathComponent)
    }

    /// Gives grey text and symbols on glass the colour the glass would give them.
    private func ink(_ picture: NSBitmapImageRep, _ grey: Int, in glass: [CGRect], not spared: [CGRect], isFlipped: Bool, _ scale: Double) {
        guard let data = picture.bitmapData else { return }
        for r in glass.map({ $0.intersection(CGRect(x: 0, y: 0, width: Double(picture.pixelsWide) / scale, height: Double(picture.pixelsHigh) / scale)) }) where !r.isEmpty {
            for y in max(Int(r.minY * scale), 0)..<min(Int(r.maxY * scale), picture.pixelsHigh) {
                for x in max(Int(r.minX * scale), 0)..<min(Int(r.maxX * scale), picture.pixelsWide) {
                    let row = isFlipped ? y : picture.pixelsHigh - 1 - y
                    let p = data + row * picture.bytesPerRow + x * 4, a = Int(p[3])
                    if a == 0 || Int(max(p[0], p[1], p[2])) - Int(min(p[0], p[1], p[2])) > a / 8 || spared.contains(where: { $0.contains(CGPoint(x: Double(x) / scale, y: Double(y) / scale)) }) { continue }
                    for i in 0..<3 { p[i] = UInt8(grey * a / 255) }
                }
            }
        }
    }
}
#endif
