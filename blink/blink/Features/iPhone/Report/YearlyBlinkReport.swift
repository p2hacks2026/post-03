import Foundation

struct YearlyBlinkReport {
    struct Month: Codable {
        var blinkCount = 0
        var measuredSeconds = 0.0
                // 瞬きのみの旧JSONではnil。次の年レポート読み込みで再集計する判定に使う。
        var session: SessionReportMetrics?

        var rate: Double? {
            measuredSeconds > 0 ? Double(blinkCount) * 60 / measuredSeconds : nil
        }

        func value(for metric: ReportMetric) -> Double? {
            metric.value(blinkRate: rate, session: session ?? SessionReportMetrics())
        }

        mutating func include(_ month: Month) {
            blinkCount += month.blinkCount
            measuredSeconds += month.measuredSeconds
            var totals = session ?? SessionReportMetrics()
            if let other = month.session { totals.include(other) }
            session = totals
        }
    }

    let months: [Month?]
    let previousMonths: [Month?]

    func average(for metric: ReportMetric) -> Double? { Self.average(months, metric: metric) }
    func previousAverage(for metric: ReportMetric) -> Double? { Self.average(previousMonths, metric: metric) }
    func recordedCount(for metric: ReportMetric) -> Int { months.compactMap { $0?.value(for: metric) }.count }

    private static func average(_ months: [Month?], metric: ReportMetric) -> Double? {
        months.compactMap { $0 }.reduce(into: Month()) { $0.include($1) }.value(for: metric)
    }

    /// 完了した月を端末内に保存。初回表示や手動更新では Firestore の記録から作り直す。
    static func load(for uid: String, yearStart: Date, today: Date, refresh: Bool) async throws -> Self {
        let calendar = Calendar.current
        let previousYearStart = calendar.date(byAdding: .year, value: -1, to: yearStart) ?? yearStart
        let currentMonth = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let dates = (0..<24).compactMap { calendar.date(byAdding: .month, value: $0, to: previousYearStart) }
        let cacheDirectory = URL.applicationSupportDirectory.appending(path: "Blink/MonthlyReports")
                // アカウントと日付の区切り方が異なる集計を混ぜないようにする。
        let cacheKey = Data("\(uid)|\(calendar.identifier)|\(calendar.timeZone.identifier)".utf8)
            .map { String(format: "%02x", $0) }.joined()
        let cacheFile = cacheDirectory.appending(path: cacheKey).appendingPathExtension("json")
        var cache = (try? JSONDecoder().decode([Date: Month].self, from: Data(contentsOf: cacheFile))) ?? [:]
        var summaries = cache
                // 今月は毎回Firestoreから読む。完了済みの月のみJSONへ保存する。
        let needed = dates.filter { $0 <= currentMonth && ($0 == currentMonth || refresh || cache[$0]?.session == nil) }
        if let start = needed.first, let last = needed.last {
            let monthEnd = calendar.date(byAdding: .month, value: 1, to: last) ?? tomorrow
            let end = min(monthEnd, tomorrow)
            let sessions = try await BlinkReportData.sessions(for: uid, endingAfter: start, serverOnly: true)
            try Task.checkCancellation()
            let bucketsByMonth = Dictionary(grouping: BlinkReportData.buckets(in: start..<end, from: sessions)) {
                calendar.dateInterval(of: .month, for: $0.startedAt)?.start
            }
            let metrics = SessionReportMetrics.grouped(sessions, in: start..<end, by: .month)
            for date in needed {
                var summary = Month(session: metrics[date] ?? SessionReportMetrics())
                for bucket in bucketsByMonth[date] ?? [] {
                    summary.blinkCount += bucket.blinkCount
                    summary.measuredSeconds += bucket.measuredSeconds
                }
                summaries[date] = summary
                if date < currentMonth { cache[date] = summary }
            }
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(cache) {
                try? data.write(to: cacheFile, options: .atomic)
            }
        }

        let values = dates.map { $0 <= currentMonth ? summaries[$0] : nil }
        return Self(months: Array(values.dropFirst(12)), previousMonths: Array(values.prefix(12)))
    }
}
