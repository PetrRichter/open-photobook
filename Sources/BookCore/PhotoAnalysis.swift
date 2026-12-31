import CoreGraphics
import Vision

/// What Apple's on-device analysis says about one photo. Nothing leaves the Mac.
public struct PhotoAnalysis: Sendable {
    public let quality: Double
    /// A receipt, a document, a whiteboard: Apple says that the picture is useful, finds nothing beautiful in it, and there is nobody on it.
    public let isUseful: Bool
    let print: FeaturePrintObservation

    public static func of(_ image: CGImage) async throws -> PhotoAnalysis {
        // The limits in `Draft.swift` were measured with this revision. Another one gives other distances, so the newest is not simply taken: measure them anew first.
        async let print = GenerateImageFeaturePrintRequest(.revision2).perform(on: image)
        async let score = CalculateImageAestheticsScoresRequest().perform(on: image)
        let found = try await score
        var isUseful = found.isUtility && found.overallScore < 0
        if isUseful { isUseful = await !showsSomebody(image) }
        return try await PhotoAnalysis(quality: Double(found.overallScore), isUseful: isUseful, print: print)
    }
    /// Asked only of the few pictures that would be left out. Who cannot tell says yes: a receipt on a page is better than a child in the tray.
    private static func showsSomebody(_ image: CGImage) async -> Bool {
        guard let faces = try? await DetectFaceRectanglesRequest().perform(on: image), let people = try? await DetectHumanRectanglesRequest().perform(on: image) else { return true }
        return !faces.isEmpty || !people.isEmpty
    }

    public func distance(to other: PhotoAnalysis) -> Double? { try? print.distance(to: other.print) }
}

extension PhotoSubject {
    /// Faces first; only without any, the part of the photo that draws the eye. Not a part of `PhotoAnalysis`: a fill would wait for it, and most
    /// photos are never cropped.
    public static func of(_ image: CGImage) async -> PhotoSubject? {
        if let faces = try? await DetectFaceRectanglesRequest().perform(on: image), !faces.isEmpty { return PhotoSubject(faces: faces.map { fromTop($0.boundingBox.cgRect) }) }
        guard let eye = try? await GenerateAttentionBasedSaliencyImageRequest().perform(on: image) else { return nil }
        return PhotoSubject(faces: [], salient: eye.salientObjects.map { fromTop($0.boundingBox.cgRect) })
    }
    /// Vision counts from the bottom, the book from the top.
    static func fromTop(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height) }
}
