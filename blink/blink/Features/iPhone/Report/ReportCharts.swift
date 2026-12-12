import Charts
import SwiftUI

func reportChartUpperBound(maximum: Double, minimum: Double) -> Double {
    max(minimum, maximum * 1.25).rounded(.up)
}

/// 同じseriesを持つ点だけ線でつなぐ。seriesがnilなら点だけを描く。
struct ReportLineChart: View {
    struct Point {
        let date: Date
        let value: Double
        let series: Int?
    }

    let points: [Point]
    let domain: ClosedRange<Date>
    let visibleSeconds: TimeInterval
    let scrollPosition: Date
    let onSwipePastDayEdge: (Int) -> Void
    @State private var chartPosition: Date?
    let unit: String
    let minimumUpperBound: Double
    let reference: (label: String, value: Double)?

    var body: some View {
        let maximum = max(points.map(\.value).max() ?? 0, reference?.value ?? 0)

        Chart {
            if let reference {
                RuleMark(y: .value(reference.label, reference.value))
                    .foregroundStyle(iPhoneTheme.accentPink.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                    .annotation(
                        position: .top,
                        alignment: .trailing,
                        overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
                    ) {
                        Text(reference.label)
                            .font(.caption2)
                            .foregroundStyle(iPhoneTheme.textSecondary)
                    }
            }

            ForEach(Array(points.enumerated()), id: \.offset) { entry in
                let point = entry.element
                if let series = point.series {
                    LineMark(
                        x: .value("時刻", point.date),
                        y: .value(unit, point.value),
                        series: .value("計測区間", series)
                    )
                    .foregroundStyle(iPhoneTheme.accentPurple)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
                }

                PointMark(x: .value("時刻", point.date), y: .value(unit, point.value))
                    .foregroundStyle(iPhoneTheme.accentPurple)
                    .symbolSize(40)
            }
        }
        .chartXScale(domain: domain)
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: visibleSeconds)
        .chartScrollPosition(x: Binding(
            get: { chartPosition ?? scrollPosition },
            set: { chartPosition = $0 }
        ))
        .onChange(of: scrollPosition) { _, position in
            chartPosition = position
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onEnded { gesture in
                    let x = gesture.translation.width
                    guard abs(x) >= 48, abs(x) > abs(gesture.translation.height) else { return }
                    let position = chartPosition ?? scrollPosition
                    if x > 0, position <= domain.lowerBound.addingTimeInterval(60) {
                        onSwipePastDayEdge(-1)
                    } else if x < 0,
                              position.addingTimeInterval(visibleSeconds + 60) >= domain.upperBound {
                        onSwipePastDayEdge(1)
                    }
                }
        )
        .chartXAxis {
            AxisMarks(values: .stride(by: .hour)) { axis in
                AxisGridLine()
                if let date = axis.as(Date.self) {
                    AxisValueLabel { Text(DisplayDateFormat.time.string(from: date)) }
                }
            }
        }
        .chartYScale(domain: 0...reportChartUpperBound(maximum: maximum, minimum: minimumUpperBound))
        .chartYAxis { AxisMarks(position: .leading) }
        .reportChartInsets()
    }
}

/// 日付ごとの値を描く。nil は記録なし、0 は記録された値として扱う。
struct ReportBarChart: View {
    struct Point: Identifiable {
        let date: Date
        let value: Double?
        var id: Date { date }
    }

    let points: [Point]
    let range: Range<Date>
    let axisDates: [Date]
    let unit: String
    let minimumUpperBound: Double
    let cornerRadius: CGFloat
    let barWidth: MarkDimension
    let reference: Double?
    let referenceLabel: String

    var body: some View {
        let maximum = max(points.compactMap(\.value).max() ?? 0, reference ?? 0)
        let upper = reportChartUpperBound(maximum: maximum, minimum: minimumUpperBound)

        Chart {
            ForEach(points) { point in
                if let rate = point.value {
                    let color = Calendar.current.isDateInToday(point.date)
                        ? iPhoneTheme.accentPurple : iPhoneTheme.barLightPurple
                    if rate == 0 {
                        PointMark(x: .value("日付", point.date, unit: .day), y: .value(unit, rate))
                            .foregroundStyle(color)
                    } else {
                        BarMark(x: .value("日付", point.date, unit: .day), y: .value(unit, rate), width: barWidth)
                            .foregroundStyle(color)
                            .cornerRadius(cornerRadius)
                    }
                }
            }
            if let reference {
                RuleMark(y: .value(referenceLabel, reference))
                    .foregroundStyle(Color.gray.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            }
        }
        .chartXScale(domain: range.lowerBound...range.upperBound)
        .chartXAxis {
            AxisMarks(values: axisDates) { axis in
                if let date = axis.as(Date.self) {
                    AxisValueLabel { Text(DisplayDateFormat.shortDate.string(from: date)) }
                }
            }
        }
        .chartYScale(domain: 0...upper)
        .chartYAxis { AxisMarks(position: .leading) }
        .reportChartInsets()
    }
}

extension View {
    func reportChartInsets() -> some View {
        padding(.top, 16)
            .padding(.bottom, 6)
    }
}
