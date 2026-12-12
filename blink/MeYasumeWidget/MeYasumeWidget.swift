import Foundation
import SwiftUI
import WidgetKit

private enum WidgetRestState: String, Codable {
    case idle
    case gentle
    case concerned
    case urgent
    case resting

    var title: String {
        switch self {
        case .idle: "今日も見守るね"
        case .gentle: "そろそろひと休み"
        case .concerned: "目を休ませよう！"
        case .urgent: "今こそ休憩！"
        case .resting: "ただいま休憩中"
        }
    }

    var message: String {
        switch self {
        case .idle: "無理のないペースでいこう"
        case .gentle: "遠くを見て、ゆっくり瞬き"
        case .concerned: "少し画面から離れてみよう"
        case .urgent: "目とからだをしっかり休めよう"
        case .resting: "目を閉じて、深呼吸"
        }
    }

    var meerkatLevel: Int {
        switch self {
        case .idle, .gentle, .resting: 1
        case .concerned: 2
        case .urgent: 3
        }
    }
}

private struct MeYasumeEntry: TimelineEntry {
    let date: Date
    let state: WidgetRestState
    let color: MeerkatColor
}

private struct MeYasumeProvider: TimelineProvider {
    func placeholder(in context: Context) -> MeYasumeEntry {
        MeYasumeEntry(date: .now, state: .gentle, color: selectedColor)
    }

    func getSnapshot(in context: Context, completion: @escaping (MeYasumeEntry) -> Void) {
        completion(MeYasumeEntry(date: .now, state: context.isPreview ? .concerned : .idle, color: selectedColor))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MeYasumeEntry>) -> Void) {
        // The app will replace these defaults when measurement-state sharing is connected.
        // Until then the widget honestly presents the neutral, seated state.
        let defaults = UserDefaults.standard
        let state = WidgetRestState(rawValue: defaults.string(forKey: "widgetRestState") ?? "") ?? .idle
        let entry = MeYasumeEntry(date: .now, state: state, color: selectedColor)
        completion(Timeline(entries: [entry], policy: .after(Date.now.addingTimeInterval(15 * 60))))
    }

    private var selectedColor: MeerkatColor {
        MeerkatColorPreference.read(from: UserDefaults(suiteName: MeerkatColorPreference.appGroup))
    }
}

private struct MeYasumeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MeYasumeEntry

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallLayout
            default:
                mediumLayout
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color(red: 0.98, green: 0.96, blue: 1), Color(red: 0.92, green: 0.89, blue: 0.98)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 2) {
                Text("Bl!nk")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.black)
                Spacer(minLength: 0)
                Circle()
                    .fill(statusColor)
                    .frame(width: 8, height: 8)
                    .padding(.top, 3)
            }

            ZStack {
                Circle()
                    .fill(.white.opacity(0.48))
                    .padding(5)
                WidgetMeerkatView(state: entry.state, color: entry.color)
                    .padding(.horizontal, 8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(entry.state.title)
                .font(.headline)
                .foregroundStyle(Color.black)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var mediumLayout: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(.white.opacity(0.48))
                WidgetMeerkatView(state: entry.state, color: entry.color)
                    .padding(5)
            }
            .padding(.trailing, 12)
            .frame(width: 122)

            VStack(alignment: .leading, spacing: 7) {
                Label("Bl!nk", systemImage: "eye")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.black)

                Text(entry.state.title)
                    .font(.title3.bold())
                    .foregroundStyle(Color.black)
                    .lineLimit(2)

                Text(entry.state.message)
                    .font(.caption)
                    .foregroundStyle(Color.black)
                    .lineLimit(2)

                Spacer(minLength: 0)

                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 7, height: 7)
                    Text(statusLabel)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.black)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var statusColor: Color {
        switch entry.state {
        case .idle, .resting: Color(red: 0.49, green: 0.37, blue: 0.80)
        case .gentle: .green
        case .concerned: .orange
        case .urgent: Color(red: 0.94, green: 0.50, blue: 0.62)
        }
    }

    private var statusLabel: String {
        entry.state == .idle ? "見守り中" : entry.state.title
    }
}

private struct WidgetMeerkatView: View {
    let state: WidgetRestState
    let color: MeerkatColor

    var body: some View {
        Image(color.softAssetName(level: state.meerkatLevel))
            .resizable()
            .scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityLabel(entryAccessibilityLabel)
    }

    private var entryAccessibilityLabel: String {
        switch state {
        case .idle: "見守り中のミーアキャット"
        case .gentle: "休憩を提案するミーアキャット"
        case .concerned: "休憩の看板を持ったミーアキャット"
        case .urgent: "今すぐ休憩してほしいミーアキャット"
        case .resting: "座って休憩するミーアキャット"
        }
    }
}

struct MeYasumeWidget: Widget {
    let kind = MeerkatColorPreference.widgetKind

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: MeYasumeProvider()) { entry in
            MeYasumeWidgetView(entry: entry)
        }
        .configurationDisplayName("Bl!nk")
        .description("ミーアキャットが目の休憩タイミングをそっと知らせます。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

@main
struct MeYasumeWidgetBundle: WidgetBundle {
    var body: some Widget {
        MeYasumeWidget()
    }
}

#if DEBUG
#Preview(as: .systemSmall) {
    MeYasumeWidget()
} timeline: {
    MeYasumeEntry(date: .now, state: .idle, color: .brown)
    MeYasumeEntry(date: .now, state: .gentle, color: .orange)
    MeYasumeEntry(date: .now, state: .resting, color: .blue)
}

#Preview(as: .systemMedium) {
    MeYasumeWidget()
} timeline: {
    MeYasumeEntry(date: .now, state: .concerned, color: .pink)
    MeYasumeEntry(date: .now, state: .urgent, color: .purple)
}
#endif
