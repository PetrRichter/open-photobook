import CoreGraphics
import Vision

/// What Apple's on-device analysis says about one photo. Nothing leaves the Mac.
public struct PhotoAnalysis: Sendable {
    public let quality: Double
    public let subject: PhotoSubject?
    let print: FeaturePrintObservation

    public static func of(_ image: CGImage) async throws -> PhotoAnalysis {
        async let print = GenerateImageFeaturePrintRequest().perform(on: image)
        async let score = CalculateImageAestheticsScoresRequest().perform(on: image)
        async let subject = PhotoSubject.of(image)
        return try await PhotoAnalysis(quality: Double(score.overallScore), subject: subject, print: print)
    }

    public func distance(to other: PhotoAnalysis) -> Double? { try? print.distance(to: other.print) }
}

extension PhotoSubject {
    /// Faces first; only without any, the part of the photo that draws the eye.
    public static func of(_ image: CGImage) async -> PhotoSubject? {
        /// Vision counts from the bottom.
        func box(_ found: NormalizedRect) -> CGRect { let r = found.cgRect; return CGRect(x: r.minX, y: 1 - r.maxY, width: r.width, height: r.height) }
        if let faces = try? await DetectFaceRectanglesRequest().perform(on: image), !faces.isEmpty { return PhotoSubject(faces: faces.map { box($0.boundingBox) }) }
        guard let eye = try? await GenerateAttentionBasedSaliencyImageRequest().perform(on: image) else { return nil }
        return PhotoSubject(faces: [], salient: eye.salientObjects.map { box($0.boundingBox) })
    }
}
