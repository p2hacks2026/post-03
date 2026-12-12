import FirebaseFirestore
import Foundation

/// 詳細画面で使う指標名・単位・桁数と、集計結果から表示値を取り出す処理。
enum ReportMetric: Hashable {
    case blink, proximity, work

    var title: String {
        switch self {
        case .blink: "瞬き"
        case .proximity: "画面との距離"
        case .work: "平均連続作業時間"
        }
    }

    var unit: String {
        switch self {
        case .blink: "回/分"
        case .proximity: "cm"
        case .work: "分"
        }
    }

    var digits: Int { 1 }
    var minimumUpperBound: Double { self == .proximity ? 60 : 20 }

    func value(blinkRate: Double?, session: SessionReportMetrics) -> Double? {
        switch self {
        case .blink: blinkRate
        case .proximity: session.proximityAverage
        case .work: session.workAverage
        }
    }
}

/// 平均の再集計に必要な合計と件数を保持する。
struct SessionReportMetrics: Codable {
    private var proximityDistanceSum = 0.0
    private var proximityDistanceSampleCount = 0
    private var workSeconds = 0
    private var intervalCount = 0

    /// セッションの平均距離を、有効なcmサンプル数で重み付けする。
    var proximityAverage: Double? {
        proximityDistanceSampleCount > 0 ? proximityDistanceSum / Double(proximityDistanceSampleCount) : nil
    }
        /// 休憩や停止で区切られた作業区間1回あたりの平均（分）。
    var workAverage: Double? {
        intervalCount > 0 ? Double(workSeconds) / Double(intervalCount) / 60 : nil
    }

    init() {}

    init(_ data: [String: Any]) {
        if let proximity = data["proximity"] as? [String: Any],
           let distance = proximity["averageDistanceCm"] as? Double, distance.isFinite, distance > 0,
           let count = proximity["distanceSampleCount"] as? Int, count > 0 {
            proximityDistanceSum = distance * Double(count)
            proximityDistanceSampleCount = count
        }
        // 区間数がない旧形式のセッションは、作業時間の平均から除外する。
        if let seconds = data["totalWorkSeconds"] as? Int, seconds >= 0,
           let count = data["workIntervalCount"] as? Int, count > 0 {
            workSeconds = seconds
            intervalCount = count
        }
    }

    mutating func include(_ other: Self) {
        proximityDistanceSum += other.proximityDistanceSum
        proximityDistanceSampleCount += other.proximityDistanceSampleCount
        workSeconds += other.workSeconds
        intervalCount += other.intervalCount
    }

        /// セッション単位の値は開始日時の期間にまとめる。日付をまたいだセッションも分割しない。
    static func grouped(_ sessions: [[String: Any]], in range: Range<Date>,
                        by component: Calendar.Component) -> [Date: Self] {
        let calendar = Calendar.current
        var grouped: [Date: Self] = [:]
        for data in sessions {
            guard let startedAt = (data["startedAt"] as? Timestamp)?.dateValue(), range.contains(startedAt),
                  let start = calendar.dateInterval(of: component, for: startedAt)?.start else { continue }
            grouped[start, default: Self()].include(Self(data))
        }
        return grouped
    }
}
