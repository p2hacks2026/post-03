import SwiftUI
import Charts
import FirebaseAuth
import FirebaseCore

struct BlinkDetailView: View {
    @ObservedObject var store: iPhoneStore
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPeriod: ReportPeriod = .day
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedDay: Date?
    @State private var chartScrollPosition = Calendar.current.startOfDay(for: .now)
    @State private var positionedDay: Date?
    private let visibleChartSeconds: TimeInterval = 4 * 60 * 60
    @State private var weeklyReport: WeeklyBlinkReport?
    @State private var weeklyStatus = "記録を読み込み中…"
    @State private var dailyReport: DailyBlinkReport?
    @State private var dailyMessage = "記録を読み込み中…"

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                // ヘッダー
                ZStack {
                    HStack {
                        Button {
                            dismiss()
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                        Spacer()
                    }
                    Text("レポート")
                        .font(.headline.bold())
                        .foregroundStyle(iPhoneTheme.textPrimary)
                }

                // タイトル & 期間切替ピル
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("瞬き")
                            .font(.title2.bold())
                            .foregroundStyle(iPhoneTheme.textPrimary)
                        if selectedPeriod == .day {
                            dayNavigation
                        } else {
                            Text(periodSubtitle)
                                .font(.caption)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                    }
                    Spacer()
                    periodSelector
                }

                // メイングラフカード
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(averageLabel)
                                .font(.caption)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(averageValueText)
                                    .font(.system(size: 34, weight: .bold))
                                    .foregroundStyle(iPhoneTheme.textPrimary)
                                Text("回/分")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(iPhoneTheme.textPrimary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(diffHeaderText)
                                .font(.subheadline.bold())
                                .foregroundStyle(iPhoneTheme.textPrimary)
                            Text(previousPeriodText)
                                .font(.caption)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(chartTitle)
                            .font(.subheadline.bold())
                            .foregroundStyle(iPhoneTheme.textPrimary)
                        if selectedPeriod == .day {
                            Text("15分ごとの平均 ・ 横にスクロール")
                                .font(.caption)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                    }

                    // グラフ本体
                    chartView.frame(height: 190)

                    Text(footnoteText)
                        .font(.caption2)
                        .foregroundStyle(iPhoneTheme.textSecondary)
                }
                .padding(20)
                .iPhoneCard()

                // 下部サマリーカード
                if selectedPeriod == .day {
                    HStack(spacing: 14) {
                        // TODO: Assetsにキャラクター顔アイコンを追加したら差し替え
                        Text("🐵")
                            .font(.system(size: 36))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(isToday ? "今日の計測" : "この日の計測")
                                .font(.subheadline.bold())
                                .foregroundStyle(iPhoneTheme.textPrimary)
                            Text(dailyMessage)
                                .font(.caption)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                        Spacer()
                    }
                    .padding(18)
                    .iPhoneCard(backgroundColor: iPhoneTheme.alertPinkBg, cornerRadius: 20)
                } else {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("記録あり")
                                .font(.subheadline.bold())
                                .foregroundStyle(iPhoneTheme.textPrimary)
                            Text(selectedPeriod == .week ? weeklyStatus : "記録のない期間は集計しません")
                                .font(.caption2)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                        Spacer()
                        Text(recordedCountText)
                            .font(.headline.bold())
                            .foregroundStyle(iPhoneTheme.textPrimary)
                    }
                    .padding(18)
                    .iPhoneCard(backgroundColor: iPhoneTheme.softPurple, cornerRadius: 20)
                }

                Text((selectedPeriod == .day || selectedPeriod == .week) ? "計測値は診断に使用できません" : "サンプルデータ・診断値ではありません")
                    .font(.caption2)
                    .foregroundStyle(iPhoneTheme.textSecondary)
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 100)
        }
        .background(iPhoneTheme.background)
        .task(id: dayLoadDate) {
            guard let day = dayLoadDate else { return }
            await loadDailyReport(on: day)
        }
        .task(id: shouldLoadWeek) {
            if shouldLoadWeek { await loadWeeklyReport() }
        }
        .refreshable {
            if shouldLoadWeek {
                await loadWeeklyReport()
            } else if let day = dayLoadDate {
                await loadDailyReport(on: day)
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private var shouldLoadWeek: Bool {
        scenePhase == .active && selectedPeriod == .week
    }

    private func loadWeeklyReport() async {
        weeklyReport = nil
        weeklyStatus = "記録を読み込み中…"
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else {
            weeklyStatus = "同期アカウントでログインしてください。"
            return
        }
        do {
            let report = try await WeeklyBlinkReport.load(for: uid)
            guard !Task.isCancelled, shouldLoadWeek, Auth.auth().currentUser?.uid == uid else { return }
            weeklyReport = report
            weeklyStatus = "記録のない日は集計しません。"
        } catch {
            guard !Task.isCancelled, shouldLoadWeek, Auth.auth().currentUser?.uid == uid else { return }
            weeklyStatus = "読み込めませんでした。下に引いて再試行できます。"
        }
    }

    private var displayedDay: Date {
        selectedDay ?? Calendar.current.startOfDay(for: .now)
    }

    private var isToday: Bool {
        Calendar.current.isDateInToday(displayedDay)
    }

    private var dayLoadDate: Date? {
        scenePhase == .active && selectedPeriod == .day ? displayedDay : nil
    }

    private var dayNavigation: some View {
        HStack(spacing: 2) {
            dayButton(by: -1, icon: "chevron.left", label: "前日")
            Text(periodSubtitle)
                .font(.caption)
                .foregroundStyle(iPhoneTheme.textSecondary)
                .fixedSize()
            dayButton(by: 1, icon: "chevron.right", label: "翌日")
                .disabled(isToday)
        }
    }

    private func dayButton(by offset: Int, icon: String, label: String) -> some View {
        Button {
            moveDay(by: offset)
        } label: {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(offset > 0 && isToday ? iPhoneTheme.textSecondary.opacity(0.35) : iPhoneTheme.textSecondary)
        .accessibilityLabel(label)
    }

    private var dayChartDomain: ClosedRange<Date> {
        let start = displayedDay
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)
            ?? start.addingTimeInterval(24 * 60 * 60)
        return start...end
    }

    private func moveDay(by offset: Int) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        guard let next = calendar.date(byAdding: .day, value: offset, to: displayedDay),
              next <= today else { return }
        dailyReport = nil
        dailyMessage = "記録を読み込み中…"
        chartScrollPosition = next
        positionedDay = nil
        selectedDay = next == today ? nil : next
    }

    private var dayChartPoints: [(date: Date, rate: Double, series: Int)] {
        var points: [(date: Date, rate: Double, series: Int)] = []
        for bucket in dailyReport?.chartBuckets ?? [] {
            guard let rate = bucket.rate else { continue }
            let previous = points.last
            let contiguous = previous.map { bucket.startedAt.timeIntervalSince($0.date) == BlinkTimeBucket.duration } ?? false
            let series = (previous?.series ?? 0) + (contiguous ? 0 : 1)
            points.append((bucket.startedAt, rate, series))
        }
        return points
    }

    private func rateText(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...1))) ?? "—"
    }

    private func loadDailyReport(on day: Date) async {
        dailyReport = nil
        dailyMessage = "記録を読み込み中…"
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else {
            dailyMessage = "同期アカウントでログインしてください。"
            return
        }
        do {
            let report = try await DailyBlinkReport.load(for: uid, on: day)
            guard !Task.isCancelled, dayLoadDate == day, Auth.auth().currentUser?.uid == uid else { return }
            dailyReport = report
            let chartBuckets = report.chartBuckets
            if positionedDay != day, let lastBucket = chartBuckets.last {
                let end = lastBucket.startedAt.addingTimeInterval(BlinkTimeBucket.duration)
                chartScrollPosition = max(day, end.addingTimeInterval(-visibleChartSeconds))
                positionedDay = day
            }
            dailyMessage = chartBuckets.isEmpty
                ? "1分以上計測できた枠がありません。"
                : "\(chartBuckets.count)枠に計測記録があります。"
        } catch {
            guard !Task.isCancelled, dayLoadDate == day, Auth.auth().currentUser?.uid == uid else { return }
            dailyMessage = "記録を読み込めませんでした。下に引いて再読み込みできます。"
        }
    }

    // MARK: - 期間切替セグメント
    private var periodSelector: some View {
        HStack(spacing: 4) {
            ForEach(ReportPeriod.allCases) { period in
                let isSelected = selectedPeriod == period
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selectedPeriod = period
                    }
                } label: {
                    Text(period.rawValue)
                        .font(.caption.bold())
                        .foregroundStyle(isSelected ? iPhoneTheme.textPrimary : iPhoneTheme.textPrimary.opacity(0.7))
                        .frame(width: 40, height: 30)
                        .background(isSelected ? Color.white : Color.clear)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(iPhoneTheme.barLightPurple.opacity(0.65))
        .clipShape(Capsule())
    }

    // MARK: - グラフ分岐
    @ViewBuilder
    private var chartView: some View {
        switch selectedPeriod {
        case .day:
            Chart {
                RuleMark(y: .value("通知目安", 10))
                    .foregroundStyle(iPhoneTheme.accentPink.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("通知目安")
                            .font(.caption2)
                            .foregroundStyle(iPhoneTheme.textSecondary)
                    }

                ForEach(Array(dayChartPoints.enumerated()), id: \.offset) { entry in
                    let point = entry.element
                    LineMark(
                        x: .value("時刻", point.date),
                        y: .value("回/分", point.rate),
                        series: .value("計測区間", point.series)
                    )
                    .foregroundStyle(iPhoneTheme.accentPurple)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))

                    PointMark(x: .value("時刻", point.date), y: .value("回/分", point.rate))
                        .foregroundStyle(iPhoneTheme.accentPurple)
                        .symbolSize(40)
                }
            }
            .chartXScale(domain: dayChartDomain)
            .chartScrollableAxes(.horizontal)
            .chartXVisibleDomain(length: visibleChartSeconds)
            .chartScrollPosition(x: $chartScrollPosition)
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour)) {
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .chartYScale(domain: 0...max(20, (dayChartPoints.map(\.rate).max() ?? 0).rounded(.up)))
            .chartYAxis { AxisMarks(position: .leading) }

        case .week:
            let days = weeklyReport?.days ?? []
            let reference = weeklyReport?.previousAverage
            Chart {
                ForEach(days) { day in
                    if let rate = day.rate {
                        let color = Calendar.current.isDateInToday(day.date)
                            ? iPhoneTheme.accentPurple : iPhoneTheme.barLightPurple
                        if rate == 0 {
                            PointMark(x: .value("日付", day.label), y: .value("回/分", rate))
                                .foregroundStyle(color)
                        } else {
                            BarMark(x: .value("日付", day.label), y: .value("回/分", rate))
                                .foregroundStyle(color)
                                .cornerRadius(6)
                        }
                    }
                }
                if let reference {
                    RuleMark(y: .value("前の7日間の平均", reference))
                        .foregroundStyle(Color.gray.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
            }
            .chartXScale(domain: days.map(\.label))
            .chartXAxis { AxisMarks(values: days.map(\.label)) }
            .chartYScale(domain: 0...max(20, (days.compactMap(\.rate) + [reference ?? 0]).max()?.rounded(.up) ?? 0))
            .chartYAxis { AxisMarks(position: .leading) }

        case .month, .year:
            let points = currentBarPoints
            let refValue = referenceAverageValue
            Chart {
                ForEach(points) { item in
                    BarMark(
                        x: .value("期間", item.label),
                        y: .value("回数", item.value ?? 0)
                    )
                    .foregroundStyle(
                        item.isHighlighted
                        ? iPhoneTheme.accentPurple
                        : iPhoneTheme.barLightPurple
                    )
                    .cornerRadius(selectedPeriod == .month ? 3 : 6)
                }

                RuleMark(y: .value("前回平均", refValue))
                    .foregroundStyle(Color.gray.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            }
            .chartYScale(domain: 0...20)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 10, 20])
            }
        }
    }

    // MARK: - 期間ごとの表示テキスト
    private var currentBarPoints: [MetricPoint] {
        switch selectedPeriod {
        case .day: return store.dayBlinkPoints
        case .week: return store.weekBlinkPoints
        case .month: return store.monthBlinkPoints
        case .year: return store.yearBlinkPoints
        }
    }

    private var periodSubtitle: String {
        switch selectedPeriod {
        case .day: return displayedDay.formatted(.dateTime.month().day())
        case .week:
            guard let first = weeklyReport?.days.first, let last = weeklyReport?.days.last else { return "直近7日間" }
            return "\(first.label)–\(last.label)"
        case .month: return "11/7–12/6"
        case .year: return "2026年"
        }
    }

    private var averageLabel: String {
        switch selectedPeriod {
        case .day: return isToday ? "今日の平均" : "この日の平均"
        case .week: return "週平均"
        case .month: return "月平均"
        case .year: return "年平均"
        }
    }

    private var averageValueText: String {
        switch selectedPeriod {
        case .day: return rateText(dailyReport?.averageRate)
        case .week: return rateText(weeklyReport?.average)
        case .month: return "13.6"
        case .year: return "13.7"
        }
    }

    private var diffHeaderText: String {
        switch selectedPeriod {
        case .day:
            guard let today = dailyReport?.averageRate, let yesterday = dailyReport?.previousDayRate else { return "—" }
            return (today - yesterday).formatted(.number.sign(strategy: .always(includingZero: false)).precision(.fractionLength(0...1))) + " 回/分"
        case .week:
            return SessionHistory.Change(latest: weeklyReport?.average, previous: weeklyReport?.previousAverage,
                                         unit: "回/分", digits: 1).signedText
        case .month: return "+0.6 回/分"
        case .year: return "+0.9 回/分"
        }
    }

    private var previousPeriodText: String {
        switch selectedPeriod {
        case .day: return (isToday ? "昨日 " : "前日 ") + rateText(dailyReport?.previousDayRate) + " 回/分"
        case .week: return "前の7日間 " + rateText(weeklyReport?.previousAverage) + " 回/分"
        case .month: return "前の30日 13.0 回/分"
        case .year: return "前年 12.8 回/分"
        }
    }

    private var chartTitle: String {
        switch selectedPeriod {
        case .day: return "時間ごとの推移"
        case .week, .month: return "日ごとの平均"
        case .year: return "月ごとの平均"
        }
    }

    private var footnoteText: String {
        switch selectedPeriod {
        case .day: return "点線：通知の目安（暫定）"
        case .week: return weeklyReport?.previousAverage == nil ? "" : "点線：前の7日間の平均"
        case .month: return "点線：前の30日の平均"
        case .year: return "点線：前年の平均"
        }
    }

    private var referenceAverageValue: Double {
        switch selectedPeriod {
        case .day: return 10.0
        case .week: return 13.4
        case .month: return 13.0
        case .year: return 12.8
        }
    }

    private var recordedCountText: String {
        switch selectedPeriod {
        case .day: return ""
        case .week: return weeklyReport.map { "\($0.days.filter { $0.rate != nil }.count) / 7日" } ?? "—"
        case .month: return "24 / 30日"
        case .year: return "11 / 12か月"
        }
    }
}
