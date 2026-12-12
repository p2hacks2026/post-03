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

    var usesStandingPose: Bool {
        self == .concerned || self == .urgent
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

    private let canvas = CGSize(width: 500, height: 650)

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / canvas.width, proxy.size.height / canvas.height)

            ZStack(alignment: .topLeading) {
                part("tail", x: state.usesStandingPose ? 273 : 298, y: state.usesStandingPose ? 508 : 510, width: state.usesStandingPose ? 179 : 155, height: 83)
                part("body", x: state.usesStandingPose ? 162 : 105, y: state.usesStandingPose ? 193 : 286, width: state.usesStandingPose ? 176 : 260, height: state.usesStandingPose ? 391 : 310)
                part("foot_L", x: state.usesStandingPose ? 163 : 120, y: 562, width: 65, height: 34)
                part("foot_R", x: state.usesStandingPose ? 272 : 191, y: 562, width: 66, height: 34)
                part("head_base", x: state.usesStandingPose ? 122 : 74, y: state.usesStandingPose ? 38 : 205, width: 256, height: state.usesStandingPose ? 168 : 169)
                eyes
                part("arm_L", x: state.usesStandingPose ? 182 : 161, y: state.usesStandingPose ? 293 : 428, width: state.usesStandingPose ? 57 : 48, height: state.usesStandingPose ? 118 : 94)
                part("arm_R", x: state.usesStandingPose ? 261 : 209, y: state.usesStandingPose ? 293 : 430, width: state.usesStandingPose ? 58 : 48, height: state.usesStandingPose ? 118 : 94)

                if state == .concerned {
                    sign
                    Image("brows_mild").resizable().frame(width: 252, height: 164).position(x: 250, y: 122)
                } else if state == .urgent {
                    Image("brows_angry").resizable().frame(width: 252, height: 164).position(x: 250, y: 122)
                    Image("anger_mark").resizable().frame(width: 68, height: 68).position(x: 390, y: 76)
                }
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            // scaleEffect changes drawing but not layout. Collapse the layout to
            // the scaled canvas before centering so the character is not clipped.
            .frame(width: canvas.width * scale, height: canvas.height * scale, alignment: .topLeading)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entryAccessibilityLabel)
    }

    private var eyes: some View {
        let closed = state == .resting
        let name = closed ? "eyes_blink" : "eyes_open"
        let crouched = !state.usesStandingPose
        return Image(assetName(name, crouched: closed ? false : crouched))
            .resizable()
            .frame(width: 252, height: 164)
            .position(x: crouched ? 202 : 250, y: crouched ? 289 : 122)
    }

    private func part(_ name: String, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> some View {
        Image(assetName(name, crouched: !state.usesStandingPose))
            .resizable()
            .frame(width: width, height: height)
            .position(x: x + width / 2, y: y + height / 2)
    }

    private func assetName(_ part: String, crouched: Bool) -> String {
        color.assetName(part, crouched: crouched)
    }

    private var sign: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20).fill(.white)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(red: 0.94, green: 0.50, blue: 0.62), lineWidth: 5))
            Text("!")
                .font(.system(size: 82, weight: .black, design: .rounded))
                .foregroundStyle(Color(red: 0.94, green: 0.50, blue: 0.62))
        }
        .frame(width: 108, height: 109)
        .position(x: 390, y: 140)
    }

    private var entryAccessibilityLabel: String {
        switch state {
        case .idle: "見守り中のミーアキャット"
        case .gentle: "休憩を提案するミーアキャット"
        case .concerned: "休憩の看板を持ったミーアキャット"
        case .urgent: "今すぐ休憩してほしいミーアキャット"
        case .resting: "目を閉じて休憩するミーアキャット"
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
