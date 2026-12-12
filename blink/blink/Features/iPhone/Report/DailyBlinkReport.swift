import FirebaseFirestore
import Foundation

struct DailyBlinkReport {
    private let buckets: [BlinkTimeBucket]
    let previousDayRate: Double?
    var metrics = DayMetrics()
    var previousDayMetrics = DayMetrics()

    /// 距離と作業時間は、セッションを開始した日に集計する。
    struct DayMetrics {
        private(set) var totals = SessionReportMetrics()
        private(set) var totalWorkSeconds: Int?
        private var proximitySamples: [(Date, Double)] = []
        private var workSamples: [(Date, Double)] = []

        var proximityAverage: Double? { totals.proximityAverage }
        var workAverage: Double? { totals.workAverage }
        var recentProximity: [Double] { samples(for: .proximity).suffix(5).map { $0.1 } }
        var recentWork: [Double] { samples(for: .work).suffix(5).map { $0.1 } }

                /// 日グラフ用のセッション別平均。各点の時刻はセッション開始時刻。
        func samples(for metric: ReportMetric) -> [(Date, Double)] {
            let values = metric == .proximity ? proximitySamples : workSamples
            return values.sorted { $0.0 < $1.0 }
        }

        mutating func add(_ data: [String: Any], startedAt: Date) {
            let session = SessionReportMetrics(data)
            totals.include(session)
            if let seconds = data["totalWorkSeconds"] as? Int, seconds >= 0 {
                totalWorkSeconds = (totalWorkSeconds ?? 0) + seconds
            }
            if let value = session.proximityAverage { proximitySamples.append((startedAt, value)) }
            if let value = session.workAverage { workSamples.append((startedAt, value)) }
        }
    }

    /// 同じ枠の計測時間を合算したあと、1分以上の枠だけグラフに出す。
    var chartBuckets: [BlinkTimeBucket] {
        buckets.filter { $0.measuredSeconds >= 60 }
    }

        /// 日平均には1分未満の枠も含める。1分の条件はグラフの点にだけ適用する。
    var averageRate: Double? {
        BlinkReportData.average(for: buckets)
    }

    /// セッションをまたいでも同じ時刻の枠は1つにまとめる。
    static func load(for uid: String, on date: Date) async throws -> Self {
        let calendar = Calendar.current
        guard let day = calendar.dateInterval(of: .day, for: date),
              let previousDay = calendar.dateInterval(of: .day, for: day.start.addingTimeInterval(-1)) else {
            return Self(buckets: [], previousDayRate: nil)
        }
        let sessions = try await BlinkReportData.sessions(for: uid, endingAfter: previousDay.start)
        let buckets = BlinkReportData.buckets(in: previousDay.start..<day.end, from: sessions)
        var metrics = DayMetrics()
        var previousDayMetrics = DayMetrics()
        for data in sessions {
            if let startedAt = (data["startedAt"] as? Timestamp)?.dateValue() {
                if startedAt >= day.start, startedAt < day.end {
                    metrics.add(data, startedAt: startedAt)
                } else if startedAt >= previousDay.start, startedAt < day.start {
                    previousDayMetrics.add(data, startedAt: startedAt)
                }
            }
        }
        return Self(
            buckets: buckets.filter { $0.startedAt >= day.start }.sorted { $0.startedAt < $1.startedAt },
            previousDayRate: BlinkReportData.average(for: buckets.filter { $0.startedAt < day.start }),
            metrics: metrics,
            previousDayMetrics: previousDayMetrics
        )
    }
}
