import Foundation

struct WeeklyBlinkReport {
    struct Day: Identifiable {
        let date: Date
        let rate: Double?
        var id: Date { date }
        var label: String { date.formatted(.dateTime.month(.defaultDigits).day()) }
    }

    let days: [Day]
    let average: Double?
    let previousAverage: Double?

    static func load(for uid: String, now: Date = .now) async throws -> Self {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let dates = (-13...1).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        guard dates.count == 15 else { return Self(days: [], average: nil, previousAverage: nil) }

        let currentStart = dates[7]
        let sessions = try await BlinkReportData.sessions(for: uid, endingAfter: dates[0])
        let buckets = BlinkReportData.buckets(in: dates[0]..<dates[14], from: sessions)
        let current = buckets.filter { $0.startedAt >= currentStart }
        let grouped = Dictionary(grouping: current) { calendar.startOfDay(for: $0.startedAt) }
        let days = dates[7..<14].map { date in
            Day(date: date, rate: BlinkReportData.average(for: grouped[date, default: []]))
        }
        return Self(
            days: days,
            average: BlinkReportData.average(for: current),
            previousAverage: BlinkReportData.average(for: buckets.filter { $0.startedAt < currentStart })
        )
    }
}
