import Foundation

struct YearlyBlinkReport {
    struct Month: Codable {
        var blinkCount = 0
        var measuredSeconds = 0.0

        var rate: Double? {
            measuredSeconds > 0 ? Double(blinkCount) * 60 / measuredSeconds : nil
        }

        mutating func include(_ month: Month) {
            blinkCount += month.blinkCount
            measuredSeconds += month.measuredSeconds
        }
    }

    let months: [Month?]
    let previousAverage: Double?

    var average: Double? { Self.average(months) }
    var recordedCount: Int { months.compactMap { $0?.rate }.count }

    private static func average(_ months: [Month?]) -> Double? {
        months.compactMap { $0 }.reduce(into: Month()) { $0.include($1) }.rate
    }

    /// 完了した月を端末内に保存。初回表示や手動更新では Firestore の記録から作り直す。
    static func load(for uid: String, yearStart: Date, today: Date, refresh: Bool) async throws -> Self {
        let calendar = Calendar.current
        let previousYearStart = calendar.date(byAdding: .year, value: -1, to: yearStart) ?? yearStart
        let currentMonth = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        let dates = (0..<24).compactMap { calendar.date(byAdding: .month, value: $0, to: previousYearStart) }
        let cacheDirectory = URL.applicationSupportDirectory.appending(path: "Blink/MonthlyReports")
        let cacheKey = Data("\(uid)|\(calendar.identifier)|\(calendar.timeZone.identifier)".utf8)
            .map { String(format: "%02x", $0) }.joined()
        let cacheFile = cacheDirectory.appending(path: cacheKey).appendingPathExtension("json")
        var cache = (try? JSONDecoder().decode([Date: Month].self, from: Data(contentsOf: cacheFile))) ?? [:]
        var summaries = cache
        let needed = dates.filter { $0 <= currentMonth && ($0 == currentMonth || refresh || cache[$0] == nil) }
        if let start = needed.first, let last = needed.last {
            let monthEnd = calendar.date(byAdding: .month, value: 1, to: last) ?? tomorrow
            let end = min(monthEnd, tomorrow)
            let sessions = try await BlinkReportData.sessions(for: uid, endingAfter: start, serverOnly: true)
            try Task.checkCancellation()
            let bucketsByMonth = Dictionary(grouping: BlinkReportData.buckets(in: start..<end, from: sessions)) {
                calendar.dateInterval(of: .month, for: $0.startedAt)?.start
            }
            for date in needed {
                var summary = Month()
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
        return Self(months: Array(values.dropFirst(12)), previousAverage: average(Array(values.prefix(12))))
    }
}
