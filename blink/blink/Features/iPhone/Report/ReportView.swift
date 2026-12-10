import SwiftUI
import FirebaseAuth
import FirebaseCore

struct ReportView: View {
    let today: Date
    @Environment(\.scenePhase) private var scenePhase
    @State private var report: DailyBlinkReport?
    @State private var status = "記録を読み込み中…"
    @Binding var selectedTab: iPhoneTab

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // カスタムナビゲーションヘッダー
                ZStack {
                    HStack {
                        Button {
                            selectedTab = .home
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
                .padding(.bottom, 4)

                // 日付・期間ラベル
                HStack {
                    Text(DisplayDateFormat.fullDate.string(from: today))
                    Spacer()
                    Text("今日")
                }
                .font(.caption)
                .foregroundStyle(iPhoneTheme.textSecondary)

                // 警告バナー
                NavigationLink {
                    ReportDetailView(metric: .blink, today: today)
                } label: {
                    HStack {
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.title3.bold())
                            .foregroundStyle(iPhoneTheme.accentPink)
                            .frame(width: 24)
                        Spacer()
                        Text(status)
                            .font(.subheadline.bold())
                            .foregroundStyle(iPhoneTheme.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(iPhoneTheme.textSecondary)
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .iPhoneCard(backgroundColor: iPhoneTheme.alertPinkBg, cornerRadius: 20)
                }
                .buttonStyle(.plain)

                // 瞬きカード
                NavigationLink {
                    ReportDetailView(metric: .blink, today: today)
                } label: {
                    metricCard(
                        title: "瞬き",
                        value: number(report?.averageRate),
                        unit: "回/分",
                        diffText: comparison(report?.averageRate, report?.previousDayRate, unit: "回/分")
                    ) {
                        MiniBarChart(values: Array((report?.chartBuckets.compactMap(\.rate) ?? []).suffix(5)))
                    }
                }
                .buttonStyle(.plain)

                // 画面との距離カード
                NavigationLink {
                    ReportDetailView(metric: .proximity, today: today)
                } label: {
                    metricCard(
                        title: "顔の近さ",
                        value: number(report?.metrics.proximityAverage, digits: 2),
                        unit: "倍",
                        diffText: comparison(report?.metrics.proximityAverage, report?.previousDayMetrics.proximityAverage, unit: "倍", digits: 2)
                    ) {
                        MiniLineChart(values: report?.metrics.recentProximity ?? [])
                    }
                }
                .buttonStyle(.plain)

                // 連続作業カード
                NavigationLink {
                    ReportDetailView(metric: .work, today: today)
                } label: {
                    metricCard(
                        title: "平均連続作業時間",
                        value: number(report?.metrics.workAverage),
                        unit: "分",
                        diffText: comparison(report?.metrics.workAverage, report?.previousDayMetrics.workAverage, unit: "分")
                    ) {
                        MiniBarChart(values: report?.metrics.recentWork ?? [])
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 100)
        }
        .background(iPhoneTheme.background)
        .task(id: scenePhase == .active ? today : nil) {
            guard scenePhase == .active else { return }
            await loadReport(for: today)
        }
        .refreshable { await loadReport(for: today) }
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
    }

    private func loadReport(for day: Date) async {
        report = nil
        status = "記録を読み込み中…"
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else {
            status = "同期アカウントでログインしてください。"
            return
        }
        do {
            let dailyReport = try await DailyBlinkReport.load(for: uid, on: day)
            guard !Task.isCancelled, Calendar.autoupdatingCurrent.isDateInToday(day),
                  Auth.auth().currentUser?.uid == uid else { return }
            report = dailyReport
            status = dailyReport.averageRate != nil || dailyReport.metrics.proximityAverage != nil || dailyReport.metrics.workAverage != nil
                ? "今日の計測記録" : "今日の計測記録がありません。"
        } catch {
            guard !Task.isCancelled, Calendar.autoupdatingCurrent.isDateInToday(day),
                  Auth.auth().currentUser?.uid == uid else { return }
            status = "記録を読み込めませんでした。"
        }
    }

    private func number(_ value: Double?, digits: Int = 1) -> String {
        value?.formatted(.number.precision(.fractionLength(0...digits))) ?? "—"
    }

    private func comparison(_ today: Double?, _ yesterday: Double?, unit: String, digits: Int = 1) -> String {
        let change = SessionHistory.Change(latest: today, previous: yesterday, unit: unit, digits: digits)
        return "前日比 " + change.signedText
    }

    private func metricCard<ChartContent: View>(
        title: String,
        value: String,
        unit: String,
        diffText: String,
        @ViewBuilder chart: () -> ChartContent
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.subheadline.bold())
                    .foregroundStyle(iPhoneTheme.accentPurple)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(iPhoneTheme.textSecondary)
            }

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(value)
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(iPhoneTheme.textPrimary)
                        Text(unit)
                            .font(.headline.bold())
                            .foregroundStyle(iPhoneTheme.textPrimary)
                    }
                    Text(diffText)
                        .font(.caption)
                        .foregroundStyle(iPhoneTheme.textSecondary)
                }
                Spacer()
                chart()
                    .frame(width: 110, height: 50)
            }
        }
        .padding(20)
        .iPhoneCard()
    }
}

// MARK: - カード内ミニグラフ
private struct MiniBarChart: View {
    let values: [Double]

    var body: some View {
        let maxVal = max(values.max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, val in
                RoundedRectangle(cornerRadius: 4)
                    .fill(index == values.count - 1 ? iPhoneTheme.accentPurple : Color.gray.opacity(0.22))
                    .frame(height: max(8, CGFloat(val / maxVal) * 46))
            }
        }
    }
}

private struct MiniLineChart: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let minVal = (values.min() ?? 0) - 4
            let maxVal = (values.max() ?? 1) + 4
            let range = max(maxVal - minVal, 1)

            let points: [CGPoint] = values.enumerated().map { idx, val in
                let x = geo.size.width * CGFloat(idx) / CGFloat(max(values.count - 1, 1))
                let y = geo.size.height * (1 - CGFloat((val - minVal) / range))
                return CGPoint(x: x, y: y)
            }

            ZStack {
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for pt in points.dropFirst() {
                        path.addLine(to: pt)
                    }
                }
                .stroke(Color.gray.opacity(0.4), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))

                if points.count >= 2 {
                    Path { path in
                        path.move(to: points[points.count - 2])
                        path.addLine(to: points[points.count - 1])
                    }
                    .stroke(iPhoneTheme.accentPurple, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

                    Circle()
                        .fill(iPhoneTheme.accentPurple)
                        .frame(width: 7, height: 7)
                        .position(points[points.count - 1])
                }
            }
        }
    }
}
