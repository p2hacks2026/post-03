import Foundation

struct WeeklyBlinkReport {
    struct Day: Identifiable {
        let date: Date
        let buckets: [BlinkTimeBucket]
        var id: Date { date }
        var rate: Double? { BlinkReportData.average(for: buckets) }
    }

    let days: [Day]

    func average(in range: Range<Date>) -> Double? {
        BlinkReportData.average(for: days.filter { range.contains($0.date) }.flatMap(\.buckets))
    }

    static func load(for uid: String, from start: Date, until end: Date) async throws -> Self {
        let calendar = Calendar.current
        let sessions = try await BlinkReportData.sessions(for: uid, endingAfter: start)
        let buckets = BlinkReportData.buckets(in: start..<end, from: sessions)
        let grouped = Dictionary(grouping: buckets) { calendar.startOfDay(for: $0.startedAt) }
        let days = grouped.map { Day(date: $0.key, buckets: $0.value) }.sorted { $0.date < $1.date }
        return Self(days: days)
    }
}
