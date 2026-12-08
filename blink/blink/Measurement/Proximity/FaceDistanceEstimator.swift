// MediaPipeの虹彩サイズから画面までの距離を推定する。
import Foundation

struct FaceDistanceEstimator {
    private static let assumedIrisDiameterCm = 1.17
    private static let assumedHorizontalFieldOfViewDegrees = 62.0
    private static let fixedCorrectionCm = 3.0
    private static let smoothing = 0.15

    private var smoothedDistanceCm: Double?

    mutating func update(irisDiameterPixels: Double?, imageWidth: Int?) -> Double? {
        guard let irisDiameterPixels, irisDiameterPixels.isFinite, irisDiameterPixels > 0,
              let imageWidth, imageWidth > 0 else {
            smoothedDistanceCm = nil
            return nil
        }

        // HTML版と同じく、平均的な虹彩径と水平画角から距離の目安を出す。
        let halfFovRadians = Self.assumedHorizontalFieldOfViewDegrees * .pi / 360
        let focalPixels = Double(imageWidth) / (2 * tan(halfFovRadians))
        let rawDistanceCm = focalPixels * Self.assumedIrisDiameterCm / irisDiameterPixels

        guard rawDistanceCm.isFinite, rawDistanceCm > 0 else {
            smoothedDistanceCm = nil
            return nil
        }
        let correctedDistanceCm = max(0, rawDistanceCm - Self.fixedCorrectionCm)
        let value = smoothedDistanceCm.map { $0 + Self.smoothing * (correctedDistanceCm - $0) } ?? correctedDistanceCm
        smoothedDistanceCm = value
        return value
    }

    mutating func resetSmoothing() {
        smoothedDistanceCm = nil
    }
}
