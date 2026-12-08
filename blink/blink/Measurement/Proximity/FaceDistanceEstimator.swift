// MediaPipeの虹彩サイズから画面までの距離を推定する。
import Foundation

struct FaceDistanceEstimator {
    private static let calibratedFeatureKey = "faceDistance.calibratedIrisWidthRatio"
    private static let calibratedDistanceKey = "faceDistance.calibratedDistanceCm"
    private static let assumedIrisDiameterCm = 1.17
    private static let assumedHorizontalFieldOfViewDegrees = 62.0
    private static let smoothing = 0.15

    private let defaults: UserDefaults
    private var calibratedIrisWidthRatio: Double?
    private var calibratedDistanceCm: Double?
    private var smoothedDistanceCm: Double?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let featureRatio = defaults.double(forKey: Self.calibratedFeatureKey)
        let distanceCm = defaults.double(forKey: Self.calibratedDistanceKey)
        calibratedIrisWidthRatio = featureRatio > 0 ? featureRatio : nil
        calibratedDistanceCm = distanceCm > 0 ? distanceCm : nil
    }

    var hasSavedCalibration: Bool {
        calibratedIrisWidthRatio != nil && calibratedDistanceCm != nil
    }

    mutating func update(irisDiameterPixels: Double?, imageWidth: Int?) -> Double? {
        guard let irisDiameterPixels, irisDiameterPixels.isFinite, irisDiameterPixels > 0,
              let imageWidth, imageWidth > 0 else {
            smoothedDistanceCm = nil
            return nil
        }

        let featureRatio = irisDiameterPixels / Double(imageWidth)
        let rawDistanceCm: Double
        if let calibratedIrisWidthRatio, let calibratedDistanceCm {
            // 解像度に依存しないよう、画像幅に対する虹彩幅の比率で補正する。
            rawDistanceCm = calibratedDistanceCm * calibratedIrisWidthRatio / featureRatio
        } else {
            // HTML版と同じく、平均的な虹彩径と水平画角から未補正の目安を出す。
            let halfFovRadians = Self.assumedHorizontalFieldOfViewDegrees * .pi / 360
            let focalPixels = Double(imageWidth) / (2 * tan(halfFovRadians))
            rawDistanceCm = focalPixels * Self.assumedIrisDiameterCm / irisDiameterPixels
        }

        guard rawDistanceCm.isFinite, rawDistanceCm > 0 else {
            smoothedDistanceCm = nil
            return nil
        }
        let value = smoothedDistanceCm.map { $0 + Self.smoothing * (rawDistanceCm - $0) } ?? rawDistanceCm
        smoothedDistanceCm = value
        return value
    }

    mutating func calibrate(irisDiameterPixels: Double?, imageWidth: Int?, distanceCm: Double) -> Bool {
        guard let irisDiameterPixels, irisDiameterPixels.isFinite, irisDiameterPixels > 0,
              let imageWidth, imageWidth > 0,
              distanceCm.isFinite, distanceCm > 0 else { return false }

        let featureRatio = irisDiameterPixels / Double(imageWidth)
        defaults.set(featureRatio, forKey: Self.calibratedFeatureKey)
        defaults.set(distanceCm, forKey: Self.calibratedDistanceKey)
        calibratedIrisWidthRatio = featureRatio
        calibratedDistanceCm = distanceCm
        smoothedDistanceCm = distanceCm
        return true
    }

    mutating func resetCalibration() {
        defaults.removeObject(forKey: Self.calibratedFeatureKey)
        defaults.removeObject(forKey: Self.calibratedDistanceKey)
        calibratedIrisWidthRatio = nil
        calibratedDistanceCm = nil
        smoothedDistanceCm = nil
    }

    mutating func resetSmoothing() {
        smoothedDistanceCm = nil
    }
}
