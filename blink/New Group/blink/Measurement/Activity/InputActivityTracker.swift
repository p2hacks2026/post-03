// キーボード・マウスなど、最後の入力からの経過時間を計測する。

#if os(macOS)
import CoreGraphics
import Foundation

struct InputActivityTracker {
    // CoreGraphicsのkCGAnyInputEventTypeに相当するイベント種別。
    private let anyInputEventType = CGEventType(rawValue: UInt32.max)!
    private var baselineSystemIdleSeconds: TimeInterval?
    private var previousSystemIdleSeconds: TimeInterval?
    private(set) var hasDetectedInputSinceStart = false

    mutating func start() {
        let current = systemIdleSeconds()
        baselineSystemIdleSeconds = current
        previousSystemIdleSeconds = current
        hasDetectedInputSinceStart = false
    }

    mutating func secondsSinceLastInput() -> Int {
        let current = systemIdleSeconds()
        if let previousSystemIdleSeconds, current + 0.05 < previousSystemIdleSeconds {
            // 前回の取得から新しい入力があったため、計測開始時の差し引きを解除する。
            baselineSystemIdleSeconds = 0
            hasDetectedInputSinceStart = true
        }
        previousSystemIdleSeconds = current

        let baseline = baselineSystemIdleSeconds ?? current
        return Int(max(0, current - baseline))
    }

    private func systemIdleSeconds() -> TimeInterval {
        let value = CGEventSource.secondsSinceLastEventType(
            .combinedSessionState,
            eventType: anyInputEventType
        )
        return value.isFinite ? max(0, value) : 0
    }
}
#endif
