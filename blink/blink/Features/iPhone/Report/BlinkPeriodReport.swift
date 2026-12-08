import Foundation

struct BlinkPeriodReport {
    struct Day: Identifiable {
        let date: Date
        let buckets: [BlinkTimeBucket]
        let session: SessionReportMetrics
        var id: Date { date }
        func value(for metric: ReportMetric) -> Double? {
            metric.value(blinkRate: BlinkReportData.average(for: buckets), session: session)
        }
    }

    let days: [Day]

        /// 日別の表示値を平均せず、期間内の回数・秒数・件数を合算してから割る。
    func average(in range: Range<Date>, metric: ReportMetric) -> Double? {
        let selected = days.filter { range.contains($0.date) }
        let session = selected.reduce(into: SessionReportMetrics()) { $0.include($1.session) }
        return metric.value(blinkRate: BlinkReportData.average(for: selected.flatMap(\.buckets)), session: session)
    }

    static func load(for uid: String, from start: Date, until end: Date) async throws -> Self {
        let calendar = Calendar.current
        let sessions = try await BlinkReportData.sessions(for: uid, endingAfter: start)
        let buckets = BlinkReportData.buckets(in: start..<end, from: sessions)
        let grouped = Dictionary(grouping: buckets) { calendar.startOfDay(for: $0.startedAt) }
        let metrics = SessionReportMetrics.grouped(sessions, in: start..<end, by: .day)
        let days = Set(grouped.keys).union(metrics.keys).sorted().map {
            Day(date: $0, buckets: grouped[$0] ?? [], session: metrics[$0] ?? SessionReportMetrics())
        }
        return Self(days: days)
    }
}
