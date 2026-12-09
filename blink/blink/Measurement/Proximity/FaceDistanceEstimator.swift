// MediaPipeの虹彩サイズから顔と画面の距離の目安を計算する。
import Foundation

struct FaceDistanceEstimator {
    private let assumedIrisDiameterCm = 1.17
    private let assumedHorizontalFieldOfViewDegrees = 62.0
    private let fixedCorrectionCm = 3.0
    private let smoothing = 0.15
    private var smoothedDistanceCm: Double?

    mutating func update(irisDiameterPixels: Double?, imageWidth: Int?) -> Double? {
        guard let irisDiameterPixels, irisDiameterPixels.isFinite, irisDiameterPixels > 0,
              let imageWidth, imageWidth > 0 else {
            smoothedDistanceCm = nil
            return nil
        }

        let halfFovRadians = assumedHorizontalFieldOfViewDegrees * .pi / 360
        let focalPixels = Double(imageWidth) / (2 * tan(halfFovRadians))
        let rawDistanceCm = focalPixels * assumedIrisDiameterCm / irisDiameterPixels
        guard rawDistanceCm.isFinite, rawDistanceCm > 0 else {
            smoothedDistanceCm = nil
            return nil
        }

        let correctedDistanceCm = max(0, rawDistanceCm - fixedCorrectionCm)
        let result = smoothedDistanceCm.map {
            $0 + smoothing * (correctedDistanceCm - $0)
        } ?? correctedDistanceCm
        smoothedDistanceCm = result
        return result
    }

    mutating func reset() {
        smoothedDistanceCm = nil
    }
}
