import FirebaseFirestore
import Foundation

enum BlinkReportData {
        /// 表示範囲の開始時刻をまたぐセッションも集計できるよう、終了時刻から取得する。
    static func sessions(for uid: String, endingAfter start: Date, serverOnly: Bool = false) async throws -> [[String: Any]] {
        let snapshot = try await Firestore.firestore()
            .collection("users").document(uid)
            .collection("sessionSummaries")
            .whereField("endedAt", isGreaterThan: Timestamp(date: start))
            .getDocuments(source: serverOnly ? .server : .default)
        return snapshot.documents.map { $0.data() }.filter { $0["isTest"] as? Bool != true }
    }

        /// 同じ15分枠に複数のセッションが入った場合は、回数と検出秒数をそれぞれ合算する。
    static func buckets(in range: Range<Date>, from sessions: [[String: Any]]) -> [BlinkTimeBucket] {
        var buckets: [Date: BlinkTimeBucket] = [:]
        for data in sessions {
            guard let stored = data["buckets"] as? [[String: Any]] else { continue }
            for item in stored {
                guard let timestamp = item["startedAt"] as? Timestamp,
                      let count = item["blinkCount"] as? Int, count >= 0,
                      let seconds = item["measuredSeconds"] as? Double, seconds.isFinite, seconds > 0 else { continue }
                let start = timestamp.dateValue()
                guard range.contains(start) else { continue }
                buckets[start, default: BlinkTimeBucket(startedAt: start)].blinkCount += count
                buckets[start, default: BlinkTimeBucket(startedAt: start)].measuredSeconds += seconds
            }
        }
        return Array(buckets.values)
    }

    static func average(for buckets: [BlinkTimeBucket]) -> Double? {
        let seconds = buckets.reduce(0) { $0 + $1.measuredSeconds }
        guard seconds > 0 else { return nil }
        let blinks = buckets.reduce(0) { $0 + $1.blinkCount }
        return Double(blinks) * 60 / seconds
    }
}
