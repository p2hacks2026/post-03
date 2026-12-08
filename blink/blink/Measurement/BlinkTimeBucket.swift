import Foundation

/// 瞬きの回数と、両目を検出できた秒数を15分枠にまとめる。
struct BlinkTimeBucket {
    static let duration: TimeInterval = 15 * 60

    let startedAt: Date
    var blinkCount = 0
    var measuredSeconds: TimeInterval = 0

    var rate: Double? {
        guard measuredSeconds > 0 else { return nil }
        return Double(blinkCount) * 60 / measuredSeconds
    }

    static func collect(from session: MeasurementSession, through end: Date) -> [Self] {
        var buckets: [Date: Self] = [:]
        var working = true
        var trackingStart: Date?

        func bucketStart(for date: Date) -> Date {
            Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / duration) * duration)
        }

                // 検出できた区間が枠の境界をまたぐ場合は、秒数を該当する枠へ振り分ける。
        func closeTracking(at time: Date) {
            guard var cursor = trackingStart else { return }
            trackingStart = nil
            while cursor < time {
                let start = bucketStart(for: cursor)
                let boundary = min(time, start.addingTimeInterval(duration))
                buckets[start, default: Self(startedAt: start)].measuredSeconds += boundary.timeIntervalSince(cursor)
                cursor = boundary
            }
        }

        for event in session.events.sorted(by: { $0.occurredAt < $1.occurredAt }) {
            let time = event.occurredAt
            guard time >= session.startedAt, time <= end else { continue }
            switch event.kind {
            case .breakStarted:
                closeTracking(at: time)
                working = false
            case .breakEnded:
                working = true
            case .trackingRestored:
                if working && trackingStart == nil {
                    trackingStart = time
                }
            case .trackingLost:
                closeTracking(at: time)
            case .blink:
                if trackingStart != nil && time < end {
                    let start = bucketStart(for: time)
                    buckets[start, default: Self(startedAt: start)].blinkCount += 1
                }
            default:
                break
            }
        }
        closeTracking(at: end)
        return buckets.values.filter { $0.measuredSeconds > 0 }.sorted { $0.startedAt < $1.startedAt }
    }
}
