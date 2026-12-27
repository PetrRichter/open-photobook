import WebKit
// snap <page> <out.png> <pixels>: a page as a square picture with a clear background
let a = CommandLine.arguments, pixels = Int(a[3])!
let app = NSApplication.shared; app.setActivationPolicy(.prohibited)
let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 1024)); view.setValue(false, forKey: "drawsBackground")
let parts = a[1].split(separator: "#"); var url = URLComponents(url: URL(filePath: String(parts[0])), resolvingAgainstBaseURL: true)!
if parts.count > 1 { url.fragment = String(parts[1]) }
view.loadFileURL(url.url!, allowingReadAccessTo: URL(filePath: "/"))
DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
    view.takeSnapshot(with: nil) { image, error in
        guard let image else { print(error?.localizedDescription ?? "no picture"); exit(1) }
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); NSGraphicsContext.current!.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(filePath: a[2])); exit(0)
    }
}
app.run()
