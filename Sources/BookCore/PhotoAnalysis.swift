import CoreGraphics
import Vision

/// What Apple's on-device analysis says about one photo. Nothing leaves the Mac.
public struct PhotoAnalysis: Sendable {
    public let quality: Double
    let print: FeaturePrintObservation

    public static func of(_ image: CGImage) async throws -> PhotoAnalysis {
        async let print = GenerateImageFeaturePrintRequest().perform(on: image)
        async let score = CalculateImageAestheticsScoresRequest().perform(on: image)
        return try await PhotoAnalysis(quality: Double(score.overallScore), print: print)
    }

    public func distance(to other: PhotoAnalysis) -> Double? { try? print.distance(to: other.print) }
}
