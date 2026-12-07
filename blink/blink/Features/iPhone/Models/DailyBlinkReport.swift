import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

struct DailyBlinkReport {
    private let buckets: [BlinkTimeBucket]
    let previousDayRate: Double?
    var metrics = DayMetrics()
    var previousDayMetrics = DayMetrics()

    /// 距離と作業時間は、セッションを開始した日に集計する。
    struct DayMetrics {
        private var proximitySum = 0.0
        private var sampleCount = 0.0
        private var workSeconds = 0.0
        private var intervalCount = 0.0
        private var missingIntervalCount = false
        private var proximitySamples: [(Date, Double)] = []
        private var workSamples: [(Date, Double)] = []

        var proximityAverage: Double? { sampleCount > 0 ? proximitySum / sampleCount : nil }
        var workAverage: Double? { intervalCount > 0 && !missingIntervalCount ? workSeconds / intervalCount / 60 : nil }
        var recentProximity: [Double] { recentValues(proximitySamples) }
        var recentWork: [Double] { recentValues(workSamples) }

        private func recentValues(_ values: [(Date, Double)]) -> [Double] {
            values.sorted { $0.0 < $1.0 }.suffix(5).map { $0.1 }
        }

        mutating func add(_ data: [String: Any], startedAt: Date) {
            if let proximity = data["proximity"] as? [String: Any],
               let ratio = proximity["averageRatio"] as? Double, ratio.isFinite, ratio > 0,
               let count = proximity["sampleCount"] as? Int, count > 0 {
                proximitySum += ratio * Double(count)
                sampleCount += Double(count)
                proximitySamples.append((startedAt, ratio))
            }

            guard let seconds = data["totalWorkSeconds"] as? Int, seconds > 0 else { return }
            guard let count = data["workIntervalCount"] as? Int, count > 0 else {
                missingIntervalCount = true
                return
            }
            workSeconds += Double(seconds)
            intervalCount += Double(count)
            workSamples.append((startedAt, Double(seconds) / Double(count) / 60))
        }
    }

    /// 同じ枠の計測時間を合算したあと、1分以上の枠だけグラフに出す。
    var chartBuckets: [BlinkTimeBucket] {
        buckets.filter { $0.measuredSeconds >= 60 }
    }

    var averageRate: Double? {
        Self.average(for: buckets)
    }

    private static func average(for buckets: [BlinkTimeBucket]) -> Double? {
        let seconds = buckets.reduce(0) { $0 + $1.measuredSeconds }
        guard seconds > 0 else { return nil }
        let blinks = buckets.reduce(0) { $0 + $1.blinkCount }
        return Double(blinks) * 60 / seconds
    }

    /// セッションをまたいでも同じ時刻の枠は1つにまとめる。
    static func load(for uid: String, on date: Date) async throws -> Self {
        let calendar = Calendar.current
        guard let day = calendar.dateInterval(of: .day, for: date),
              let previousDay = calendar.dateInterval(of: .day, for: day.start.addingTimeInterval(-1)) else {
            return Self(buckets: [], previousDayRate: nil)
        }
        let snapshot = try await Firestore.firestore()
            .collection("users").document(uid)
            .collection("sessionSummaries")
            .whereField("endedAt", isGreaterThan: Timestamp(date: previousDay.start))
            .getDocuments()

        var buckets: [Date: BlinkTimeBucket] = [:]
        var metrics = DayMetrics()
        var previousDayMetrics = DayMetrics()
        for doc in snapshot.documents {
            let data = doc.data()
            guard data["isTest"] as? Bool != true else { continue }
            if let startedAt = (data["startedAt"] as? Timestamp)?.dateValue() {
                if startedAt >= day.start, startedAt < day.end {
                    metrics.add(data, startedAt: startedAt)
                } else if startedAt >= previousDay.start, startedAt < day.start {
                    previousDayMetrics.add(data, startedAt: startedAt)
                }
            }
            guard let stored = data["buckets"] as? [[String: Any]] else { continue }
            for item in stored {
                guard let timestamp = item["startedAt"] as? Timestamp,
                      let count = item["blinkCount"] as? Int, count >= 0,
                      let seconds = item["measuredSeconds"] as? Double, seconds.isFinite, seconds > 0 else { continue }
                let start = timestamp.dateValue()
                guard start >= previousDay.start, start < day.end else { continue }
                buckets[start, default: BlinkTimeBucket(startedAt: start)].blinkCount += count
                buckets[start, default: BlinkTimeBucket(startedAt: start)].measuredSeconds += seconds
            }
        }
        return Self(
            buckets: buckets.values.filter { $0.startedAt >= day.start }.sorted { $0.startedAt < $1.startedAt },
            previousDayRate: average(for: buckets.values.filter { $0.startedAt < day.start }),
            metrics: metrics,
            previousDayMetrics: previousDayMetrics
        )
    }
}
