#if CHECKS
import AppKit
import ScreenCaptureKit

extension CheckRun {
    /// The window as macOS shows it, with the real glass. An app may look at its own windows without asking (`currentProcess`); nothing else is ever
    /// in the picture. It takes a moment, so `shot` stays the one for things that move.
    func real(_ name: String) async {
        do {
            guard let window, let own = try await SCShareableContent.currentProcess.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return print("no window") }
            let set = SCStreamConfiguration()
            set.width = Int(window.frame.width * window.backingScaleFactor); set.height = Int(window.frame.height * window.backingScaleFactor)
            set.showsCursor = false; set.ignoreShadowsSingleWindow = true; set.captureResolution = .best
            let eye = Eye(), stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: own), configuration: set, delegate: nil)
            try stream.addStreamOutput(eye, type: .screen, sampleHandlerQueue: eye.queue)
            try await stream.startCapture()
            await until("the window is seen") { eye.picture != nil }
            try await stream.stopCapture()
            guard let picture = eye.picture else { return }
            try NSBitmapImageRep(cgImage: picture).representation(using: .jpeg, properties: [.compressionFactor: 0.85])?.write(to: folder.appending(path: "\(name).jpg"))
            print("real picture:", "\(name).jpg")
        } catch { print("no real picture of \(name): \(error.localizedDescription)") }
    }
}

private final class Eye: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "eye")
    private let lock = NSLock()
    private var seen: CGImage?
    var picture: CGImage? { lock.withLock { seen } }
    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let image = buffer.imageBuffer.map({ CIImage(cvPixelBuffer: $0) }), let made = CIContext().createCGImage(image, from: image.extent) else { return }
        lock.withLock { seen = made }
    }
}
#endif
