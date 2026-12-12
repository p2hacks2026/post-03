import SwiftUI
import Charts
import FirebaseAuth
import FirebaseCore

/// 3指標で期間移動とグラフを共有する。表示する指標はカードの遷移先で指定する。
struct ReportDetailView: View {
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    let metric: ReportMetric
    let today: Date
    @Environment(\.dismiss) private var dismiss
    @State private var selectedPeriod: ReportPeriod = .day
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedDay: Date?
    @State private var chartScrollPosition: Date
    @State private var positionedDay: Date?
    private let visibleChartSeconds: TimeInterval = 4 * 60 * 60
    @State private var weekPage = 0
    @GestureState private var weekDrag: CGFloat = 0
    @State private var weekSlide: CGFloat = 0
    @State private var isSlidingWeek = false
    @State private var oldestWeekPage = -3
    @State private var weeklyReportUID: String?
    @State private var weeklyReport: BlinkPeriodReport?
    @State private var weeklyStatus = "記録を読み込み中…"
    @State private var monthsBack = 0
    @State private var yearsBack = 0
    @State private var yearlyReport: YearlyBlinkReport?
    @State private var yearlyStatus = "記録を読み込み中…"
    @State private var monthlyReport: BlinkPeriodReport?
    @State private var monthlyStatus = "記録を読み込み中…"
    @State private var dailyReport: DailyBlinkReport?
    @State private var dailyMessage = "記録を読み込み中…"

    init(metric: ReportMetric, today: Date) {
        self.metric = metric
        self.today = today
        _chartScrollPosition = State(initialValue: today)
    }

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

                ViewThatFits(in: .horizontal) {
                    HStack {
                        metricPeriodHeader
                        Spacer()
                        periodSelector
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        metricPeriodHeader
                        periodSelector
                    }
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
                                Text(metric.unit)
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
                            Text(metric == .blink ? "15分ごとの平均 ・ 横にスクロール" : "セッションごとの平均 ・ 横にスクロール")
                                .font(.caption)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                    }

                    // グラフ本体
                    if selectedPeriod == .month || selectedPeriod == .year {
                        chartView.frame(height: 190)
                            .contentShape(Rectangle())
                            .simultaneousGesture(periodSwipe)
                    } else {
                        chartView.frame(height: 190)
                    }

                    if metric == .work {
                        Text("作業区間数が記録されているセッションを集計")
                            .font(.caption2)
                            .foregroundStyle(iPhoneTheme.textSecondary)
                    }

                    Text(footnoteText)
                        .font(.caption2)
                        .foregroundStyle(iPhoneTheme.textSecondary)
                }
                .padding(20)
                .iPhoneCard()

                // 下部サマリーカード
                if selectedPeriod == .day {
                    HStack(spacing: 14) {
                        MeerkatFaceView(color: meerkatColor.selection)
                            .frame(width: 36, height: 36)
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
                            Text(selectedPeriod == .week ? weeklyStatus : selectedPeriod == .month ? monthlyStatus : yearlyStatus)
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

                Text("計測値は診断に使用できません")
                    .font(.caption2)
                    .foregroundStyle(iPhoneTheme.textSecondary)
                    .padding(.leading, 4)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 100)
        }
        .background(iPhoneTheme.background)
        .onChange(of: displayedDay) { _, day in
            chartScrollPosition = day
            positionedDay = nil
        }
        .task(id: dayLoadDate) {
            guard let day = dayLoadDate else { return }
            await loadDailyReport(on: day)
        }
        .task(id: weekLoadRange) {
            if let range = weekLoadRange { await loadWeeklyReport(in: range) }
        }
        .onChange(of: weekPage) { _, page in
            guard selectedPeriod == .week, page == oldestWeekPage else { return }
            oldestWeekPage -= 4
        }
        .task(id: monthLoadRange) {
            if let range = monthLoadRange { await loadMonthlyReport(in: range) }
        }
        .task(id: yearLoadDate) {
            if let year = yearLoadDate { await loadYearlyReport(for: year) }
        }
        .refreshable {
            if let year = yearLoadDate {
                await loadYearlyReport(for: year, refresh: true)
            } else if let range = monthLoadRange {
                await loadMonthlyReport(in: range)
            } else if let range = weekLoadRange {
                await loadWeeklyReport(in: range)
            } else if let day = dayLoadDate {
                await loadDailyReport(on: day)
            }
        }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func weekDate(_ offset: Int, from date: Date) -> Date {
        Calendar.current.date(byAdding: .day, value: offset, to: date) ?? date
    }

    private var visibleWeek: Range<Date> { weekRange(for: weekPage) }

        /// ページ0は今週。曜日順は月曜から日曜で固定し、負のページ番号で過去へ移動する。
    private func weekRange(for page: Int) -> Range<Date> {
        let weekday = Calendar.current.component(.weekday, from: today)
        let daysSinceMonday = (weekday + 5) % 7
        let start = weekDate(7 * page - daysSinceMonday, from: today)
        return start..<weekDate(7, from: start)
    }

    private var previousWeekAverage: Double? {
        let start = visibleWeek.lowerBound
        return weeklyReport?.average(in: weekDate(-7, from: start)..<start, metric: metric)
    }

    private var weekAverage: Double? { weeklyReport?.average(in: visibleWeek, metric: metric) }

        /// 表示用の週に加えて、最も古い表示週の比較に使う前週も読み込む。
    private var weekLoadRange: Range<Date>? {
        guard scenePhase == .active, selectedPeriod == .week else { return nil }
        let oldest = weekRange(for: oldestWeekPage).lowerBound
        return weekDate(-7, from: oldest)..<weekDate(1, from: today)
    }

    private func loadWeeklyReport(in range: Range<Date>) async {
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else {
            weeklyReport = nil
            weeklyReportUID = nil
            weeklyStatus = "同期アカウントでログインしてください。"
            return
        }
        if weeklyReportUID != uid {
            weeklyReport = nil
            weeklyReportUID = uid
            weekPage = 0
        }
        weeklyStatus = "記録を読み込み中…"
        do {
            let report = try await BlinkPeriodReport.load(for: uid, from: range.lowerBound, until: range.upperBound)
            guard !Task.isCancelled, weekLoadRange == range, Auth.auth().currentUser?.uid == uid else { return }
            weeklyReport = report
            weeklyStatus = "記録のない日は集計しません。"
        } catch {
            guard !Task.isCancelled, weekLoadRange == range, Auth.auth().currentUser?.uid == uid else { return }
            weeklyStatus = "読み込めませんでした。下に引いて再試行できます。"
        }
    }

    private var displayedMonth: DateInterval? {
        let calendar = Calendar.current
        guard let current = calendar.dateInterval(of: .month, for: today),
              let date = calendar.date(byAdding: .month, value: -monthsBack, to: current.start) else { return nil }
        return calendar.dateInterval(of: .month, for: date)
    }

        /// 横軸は月末まで表示しつつ、Firestoreの集計範囲は今日までに制限する。
    private var displayedMonthRange: Range<Date>? {
        guard let month = displayedMonth else { return nil }
        let tomorrow = weekDate(1, from: today)
        return month.start..<min(month.end, tomorrow)
    }

    private var previousMonthRange: Range<Date>? {
        guard let month = displayedMonth,
              let previous = Calendar.current.dateInterval(of: .month, for: month.start.addingTimeInterval(-1)) else { return nil }
        return previous.start..<month.start
    }

    private var monthLoadRange: Range<Date>? {
        guard scenePhase == .active, selectedPeriod == .month,
              let current = displayedMonthRange, let previous = previousMonthRange else { return nil }
        return previous.lowerBound..<current.upperBound
    }

    private var monthAverage: Double? {
        displayedMonthRange.flatMap { monthlyReport?.average(in: $0, metric: metric) }
    }

    private var previousMonthAverage: Double? {
        previousMonthRange.flatMap { monthlyReport?.average(in: $0, metric: metric) }
    }

    private func loadMonthlyReport(in range: Range<Date>) async {
        monthlyReport = nil
        monthlyStatus = "記録を読み込み中…"
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else {
            monthlyStatus = "同期アカウントでログインしてください。"
            return
        }
        do {
            let report = try await BlinkPeriodReport.load(for: uid, from: range.lowerBound, until: range.upperBound)
            guard !Task.isCancelled, monthLoadRange == range, Auth.auth().currentUser?.uid == uid else { return }
            monthlyReport = report
            monthlyStatus = "記録のない日は集計しません。"
        } catch {
            guard !Task.isCancelled, monthLoadRange == range, Auth.auth().currentUser?.uid == uid else { return }
            monthlyStatus = "読み込めませんでした。下に引いて再試行できます。"
        }
    }

    private var displayedYearStart: Date {
        let calendar = Calendar.current
        let start = calendar.dateInterval(of: .year, for: today)?.start ?? today
        return calendar.date(byAdding: .year, value: -yearsBack, to: start) ?? start
    }

    private var yearLoadDate: Date? {
        scenePhase == .active && selectedPeriod == .year ? displayedYearStart : nil
    }

    private func loadYearlyReport(for year: Date, refresh: Bool = false) async {
        yearlyReport = nil
        yearlyStatus = "記録を読み込み中…"
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else {
            yearlyStatus = "同期アカウントでログインしてください。"
            return
        }
        do {
            let report = try await YearlyBlinkReport.load(for: uid, yearStart: year, today: today, refresh: refresh)
            guard !Task.isCancelled, yearLoadDate == year, Auth.auth().currentUser?.uid == uid else { return }
            yearlyReport = report
            yearlyStatus = "記録のない月は集計しません。"
        } catch {
            guard !Task.isCancelled, yearLoadDate == year, Auth.auth().currentUser?.uid == uid else { return }
            yearlyStatus = "読み込めませんでした。下に引いて再試行できます。"
        }
    }

    private var displayedDay: Date {
        min(selectedDay ?? today, today)
    }

    private var isToday: Bool {
        Calendar.current.isDate(displayedDay, inSameDayAs: today)
    }

    private var dayLoadDate: Date? {
        scenePhase == .active && selectedPeriod == .day ? displayedDay : nil
    }

    private var metricPeriodHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(metric.title)
                .font(.title2.bold())
                .foregroundStyle(iPhoneTheme.textPrimary)
            periodNavigation
        }
    }

    private var periodNavigation: some View {
        HStack(spacing: 4) {
            periodButton(by: -1, icon: "chevron.left", label: periodNavigationLabels.previous)
            Button(action: returnToCurrentPeriod) {
                Text(periodSubtitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(iPhoneTheme.textPrimary)
                    .fixedSize()
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .modifier(LiquidGlassBarBackground(tint: iPhoneTheme.softPurple.opacity(0.55)))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(currentPeriodAccessibilityHint)
            .disabled(selectedPeriod == .week && isSlidingWeek)
            periodButton(by: 1, icon: "chevron.right", label: periodNavigationLabels.next)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(periodSwipe)
    }

    private var periodNavigationLabels: (previous: String, next: String) {
        switch selectedPeriod {
        case .day: return ("前日", "翌日")
        case .week: return ("前週", "翌週")
        case .month: return ("前月", "翌月")
        case .year: return ("前年", "翌年")
        }
    }

    private var currentPeriodAccessibilityHint: String {
        switch selectedPeriod {
        case .day: return "今日に戻ります"
        case .week: return "今週に戻ります"
        case .month: return "今月に戻ります"
        case .year: return "今年に戻ります"
        }
    }

    private func returnToCurrentPeriod() {
        guard !isCurrentPeriod else { return }
        switch selectedPeriod {
        case .day:
            let days = Calendar.current.dateComponents([.day], from: displayedDay, to: today).day ?? 0
            movePeriod(by: days)
        case .week:
            movePeriod(by: -weekPage)
        case .month:
            movePeriod(by: monthsBack)
        case .year:
            movePeriod(by: yearsBack)
        }
    }

    private var isCurrentPeriod: Bool {
        switch selectedPeriod {
        case .day: return isToday
        case .week: return weekPage == 0
        case .month: return monthsBack == 0
        case .year: return yearsBack == 0
        }
    }

    private func periodButton(by offset: Int, icon: String, label: String) -> some View {
        let disabled = (offset > 0 && isCurrentPeriod) || (selectedPeriod == .week && isSlidingWeek)
        return Button {
            movePeriod(by: offset)
        } label: {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(disabled ? iPhoneTheme.textSecondary.opacity(0.35) : iPhoneTheme.textSecondary)
        .accessibilityLabel(label)
        .disabled(disabled)
    }

    private var periodSwipe: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { drag in
                let x = drag.translation.width
                guard abs(x) >= 40, abs(x) > abs(drag.translation.height) else { return }
                movePeriod(by: x > 0 ? -1 : 1)
            }
    }

    private func movePeriod(by offset: Int) {
        guard offset < 0 || !isCurrentPeriod else { return }
        switch selectedPeriod {
        case .day:
            moveDay(by: offset)
        case .week:
            guard !isSlidingWeek else { return }
            weekPage = min(0, weekPage + offset)
        case .month:
            monthlyReport = nil
            monthlyStatus = "記録を読み込み中…"
            monthsBack = max(0, monthsBack - offset)
        case .year:
            yearlyReport = nil
            yearlyStatus = "記録を読み込み中…"
            yearsBack = max(0, yearsBack - offset)
        }
    }

    private var dayChartDomain: ClosedRange<Date> {
        let start = displayedDay
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)
            ?? start.addingTimeInterval(24 * 60 * 60)
        return start...end
    }

    private func moveDay(by offset: Int) {
        let calendar = Calendar.current
        guard let next = calendar.date(byAdding: .day, value: offset, to: displayedDay),
              next <= today else { return }
        dailyReport = nil
        dailyMessage = "記録を読み込み中…"
        selectedDay = next == today ? nil : next
    }

    private var dayChartPoints: [ReportLineChart.Point] {
        dayChartPoints(for: dailyReport)
    }

        /// 瞬きは15分枠を使い、計測の空白をまたぐ箇所で折れ線を分ける。
    private func dayChartPoints(for report: DailyBlinkReport?) -> [ReportLineChart.Point] {
        if metric != .blink {
            return report?.metrics.samples(for: metric).map {
                .init(date: $0.0, value: $0.1, series: nil)
            } ?? []
        }
        var points: [ReportLineChart.Point] = []
        for bucket in report?.chartBuckets ?? [] {
            guard let rate = bucket.rate else { continue }
            let previous = points.last
            let contiguous = previous.map { bucket.startedAt.timeIntervalSince($0.date) == BlinkTimeBucket.duration } ?? false
            let series = (previous?.series ?? 0) + (contiguous ? 0 : 1)
            points.append(.init(date: bucket.startedAt, value: rate, series: series))
        }
        return points
    }

    private func rateText(_ value: Double?) -> String {
        value?.formatted(.number.precision(.fractionLength(0...metric.digits))) ?? "—"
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
            let points = dayChartPoints(for: report)
            if positionedDay != day, let lastPoint = points.last {
                let end = lastPoint.date.addingTimeInterval(BlinkTimeBucket.duration)
                chartScrollPosition = max(day, end.addingTimeInterval(-visibleChartSeconds))
                positionedDay = day
            }
            if metric == .blink {
                dailyMessage = points.isEmpty ? "1分以上計測できた枠がありません。" : "\(points.count)枠に計測記録があります。"
            } else {
                dailyMessage = points.isEmpty ? "この指標の計測記録がありません。" : "\(points.count)件の計測記録があります。"
            }
        } catch {
            guard !Task.isCancelled, dayLoadDate == day, Auth.auth().currentUser?.uid == uid else { return }
            dailyMessage = "記録を読み込めませんでした。下に引いて再読み込みできます。"
        }
    }

    // MARK: - 期間切替セグメント
    private var periodSelector: some View {
        let periods = ReportPeriod.allCases
        let itemWidth: CGFloat = 40
        let itemHeight: CGFloat = 30
        let spacing: CGFloat = 4
        let selectedIndex = periods.firstIndex(of: selectedPeriod) ?? 0
        let selectedOffset = CGFloat(selectedIndex) * (itemWidth + spacing)

        return HStack(spacing: spacing) {
            ForEach(periods) { period in
                let isSelected = selectedPeriod == period
                Button {
                    selectedPeriod = period
                } label: {
                    Text(period.rawValue)
                        .font(.caption.bold())
                        .foregroundStyle(isSelected ? iPhoneTheme.textPrimary : iPhoneTheme.textPrimary.opacity(0.7))
                        .frame(width: itemWidth, height: itemHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background(alignment: .leading) {
            Capsule()
                .fill(.white)
                .frame(width: itemWidth, height: itemHeight)
                .offset(x: selectedOffset)
                .animation(.spring(response: 0.25, dampingFraction: 0.85), value: selectedPeriod)
                .allowsHitTesting(false)
        }
        .padding(4)
        .modifier(LiquidGlassBarBackground(tint: iPhoneTheme.barLightPurple.opacity(0.65)))
    }

    // MARK: - グラフ分岐
    @ViewBuilder
    private var chartView: some View {
        switch selectedPeriod {
        case .day:
            ReportLineChart(points: dayChartPoints, domain: dayChartDomain,
                            visibleSeconds: visibleChartSeconds, scrollPosition: $chartScrollPosition,
                            unit: metric.unit, minimumUpperBound: metric.minimumUpperBound,
                            reference: metric == .blink ? (label: "通知目安", value: 10) : nil)

        case .week:
            weekPager

        case .month:
            if let month = displayedMonth {
                let calendar = Calendar.current
                let mondays = (0..<monthDayCount).map { weekDate($0, from: month.start) }
                    .filter { calendar.component(.weekday, from: $0) == 2 }
                periodChart(report: monthlyReport, range: month.start..<month.end, reference: previousMonthAverage,
                            axisDates: mondays, cornerRadius: 3, referenceLabel: "前月平均",
                            barWidth: .fixed(5))
            }

        case .year:
            let rates = yearlyReport?.months.map { $0?.value(for: metric) } ?? []
            let months = Array(1...12)
            let currentMonth = Calendar.current.component(.month, from: today)
            let upper = max(metric.minimumUpperBound, (rates.compactMap { $0 } + [yearlyReport?.previousAverage(for: metric) ?? 0]).max()?.rounded(.up) ?? 0)
            Chart {
                ForEach(Array(rates.enumerated()), id: \.offset) { index, rate in
                    if let rate {
                        let color = yearsBack == 0 && index + 1 == currentMonth
                            ? iPhoneTheme.accentPurple : iPhoneTheme.barLightPurple
                        if rate == 0 {
                            PointMark(x: .value("月", index + 1), y: .value(metric.unit, rate))
                                .foregroundStyle(color)
                        } else {
                            BarMark(x: .value("月", index + 1), y: .value(metric.unit, rate))
                                .foregroundStyle(color)
                                .cornerRadius(6)
                        }
                    }
                }
                if let reference = yearlyReport?.previousAverage(for: metric) {
                    RuleMark(y: .value("前年平均", reference))
                        .foregroundStyle(Color.gray.opacity(0.7))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                }
            }
            .chartXScale(domain: 0.5...12.5)
            .chartXAxis {
                AxisMarks(values: months) { axis in
                    if let month = axis.as(Int.self) {
                        AxisValueLabel { Text("\(month)月") }
                    }
                }
            }
            .chartYScale(domain: 0...upper)
            .chartYAxis { AxisMarks(position: .leading) }
        }
    }

    private var weekPager: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            HStack(spacing: 0) {
                ForEach(-1...1, id: \.self) { offset in
                    if weekPage + offset <= 0 {
                        weeklyChart(for: weekPage + offset)
                            .frame(width: width)
                    } else {
                        Color.clear.frame(width: width)
                    }
                }
            }
            .offset(x: -width + (isSlidingWeek ? weekSlide : weekDrag))
            .frame(width: width, alignment: .leading)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 12)
                    .updating($weekDrag) { drag, state, _ in
                        let x = drag.translation.width
                        guard !isSlidingWeek, abs(x) > abs(drag.translation.height) else { return }
                        state = min(width, max(weekPage == 0 ? 0 : -width, x))
                    }
                    .onEnded { drag in
                        let x = drag.translation.width
                        guard !isSlidingWeek, abs(x) > abs(drag.translation.height), abs(x) > 20 else { return }
                        let step = abs(drag.predictedEndTranslation.width) > width * 0.25 ? (x > 0 ? -1 : 1) : 0
                        let next = min(0, weekPage + step)
                        weekSlide = min(width, max(weekPage == 0 ? 0 : -width, x))
                        isSlidingWeek = true
                        withAnimation(.easeOut(duration: 0.22)) {
                            weekSlide = CGFloat(weekPage - next) * width
                        } completion: {
                            weekPage = next
                            weekSlide = 0
                            isSlidingWeek = false
                        }
                    }
            )
            .accessibilityAdjustableAction { direction in
                guard !isSlidingWeek else { return }
                switch direction {
                case .increment: weekPage = min(0, weekPage + 1)
                case .decrement: weekPage -= 1
                @unknown default: break
                }
            }
        }
    }

    private func weeklyChart(for page: Int) -> some View {
        let range = weekRange(for: page)
        let reference = weeklyReport?.average(in: weekDate(-7, from: range.lowerBound)..<range.lowerBound, metric: metric)
        let axisDates = (0..<7).map { weekDate($0, from: range.lowerBound) }
        return periodChart(report: weeklyReport, range: range, reference: reference,
                           axisDates: axisDates, cornerRadius: 6, referenceLabel: "前の7日間の平均")
    }

    private func periodChart(report: BlinkPeriodReport?, range: Range<Date>, reference: Double?,
                             axisDates: [Date], cornerRadius: CGFloat, referenceLabel: String,
                             barWidth: MarkDimension = .automatic) -> some View {
        let points = report?.days.filter { range.contains($0.date) }.map {
            ReportBarChart.Point(date: $0.date, value: $0.value(for: metric))
        } ?? []
        return ReportBarChart(points: points, range: range, axisDates: axisDates, unit: metric.unit,
                              minimumUpperBound: metric.minimumUpperBound, cornerRadius: cornerRadius, barWidth: barWidth,
                              reference: reference, referenceLabel: referenceLabel)
    }

    // MARK: - 期間ごとの表示テキスト
    private var monthDayCount: Int {
        guard let month = displayedMonth else { return 0 }
        return Calendar.current.dateComponents([.day], from: month.start, to: month.end).day ?? 0
    }

    private var periodSubtitle: String {
        switch selectedPeriod {
        case .day:
            return DisplayDateFormat.shortDate.string(from: displayedDay)
        case .week:
            let start = DisplayDateFormat.shortDate.string(from: visibleWeek.lowerBound)
            let end = DisplayDateFormat.shortDate.string(from: weekDate(-1, from: visibleWeek.upperBound))
            return "\(start)–\(end)"
        case .month:
            return displayedMonth.map { DisplayDateFormat.yearMonth.string(from: $0.start) } ?? "月"
        case .year:
            return DisplayDateFormat.year.string(from: displayedYearStart)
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

    private var dailyAverage: Double? {
        dailyReport.flatMap { metric.value(blinkRate: $0.averageRate, session: $0.metrics.totals) }
    }

    private var previousDailyAverage: Double? {
        dailyReport.flatMap { metric.value(blinkRate: $0.previousDayRate, session: $0.previousDayMetrics.totals) }
    }

    private var averageValueText: String {
        switch selectedPeriod {
        case .day: return rateText(dailyAverage)
        case .week: return rateText(weekAverage)
        case .month: return rateText(monthAverage)
        case .year: return rateText(yearlyReport?.average(for: metric))
        }
    }

    private var diffHeaderText: String {
        switch selectedPeriod {
        case .day:
            guard let today = dailyAverage, let yesterday = previousDailyAverage else { return "—" }
            return (today - yesterday).formatted(.number.sign(strategy: .always(includingZero: false)).precision(.fractionLength(0...metric.digits))) + " " + metric.unit
        case .week:
            return SessionHistory.Change(latest: weekAverage, previous: previousWeekAverage,
                                         unit: metric.unit, digits: metric.digits).signedText
        case .month:
            return SessionHistory.Change(latest: monthAverage, previous: previousMonthAverage,
                                         unit: metric.unit, digits: metric.digits).signedText
        case .year:
            return SessionHistory.Change(latest: yearlyReport?.average(for: metric), previous: yearlyReport?.previousAverage(for: metric),
                                         unit: metric.unit, digits: metric.digits).signedText
        }
    }

    private var previousPeriodText: String {
        switch selectedPeriod {
        case .day: return (isToday ? "昨日 " : "前日 ") + rateText(previousDailyAverage) + " " + metric.unit
        case .week: return "前の7日間 " + rateText(previousWeekAverage) + " " + metric.unit
        case .month: return "前月 " + rateText(previousMonthAverage) + " " + metric.unit
        case .year: return "前年 " + rateText(yearlyReport?.previousAverage(for: metric)) + " " + metric.unit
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
        case .day: return metric == .blink ? "点線：通知の目安（暫定）" : ""
        case .week: return previousWeekAverage == nil ? "左右にスライドして週を移動" : "点線：前の7日間の平均 ・ 左右にスライド"
        case .month: return previousMonthAverage == nil ? "" : "点線：前月の平均"
        case .year: return yearlyReport?.previousAverage(for: metric) == nil ? "" : "点線：前年の平均"
        }
    }

    private var recordedCountText: String {
        switch selectedPeriod {
        case .day: return ""
        case .week: return weeklyReport.map { "\($0.days.filter { visibleWeek.contains($0.date) && $0.value(for: metric) != nil }.count) / 7日" } ?? "—"
        case .month:
            guard let report = monthlyReport, let range = displayedMonthRange else { return "—" }
            return "\(report.days.filter { range.contains($0.date) && $0.value(for: metric) != nil }.count) / \(monthDayCount)日"
        case .year: return yearlyReport.map { "\($0.recordedCount(for: metric)) / 12か月" } ?? "—"
        }
    }
}
