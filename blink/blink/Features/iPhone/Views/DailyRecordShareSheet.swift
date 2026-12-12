#if os(iOS)
import FirebaseAuth
import FirebaseCore
import LinkPresentation
import SwiftUI
import UIKit

struct RecordCardShareActivity: UIViewControllerRepresentable {
    struct Card: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    let card: Card

    enum CardError: LocalizedError {
        case requiresSignIn, noRecords, renderingFailed

        var errorDescription: String? {
            switch self {
            case .requiresSignIn: "記録を共有するにはログインしてください。"
            case .noRecords: "共有できる今日の記録はまだありません。"
            case .renderingFailed: "共有画像を作成できませんでした。"
            }
        }
    }

    @MainActor
    static func makeCard(day: Date, color: MeerkatColor) async throws -> Card {
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else {
            throw CardError.requiresSignIn
        }
        let report = try await DailyBlinkReport.load(for: uid, on: day)
        guard Auth.auth().currentUser?.uid == uid else {
            throw CardError.requiresSignIn
        }
        guard report.averageRate != nil || report.metrics.totalWorkSeconds != nil || report.metrics.proximityAverage != nil else {
            throw CardError.noRecords
        }
        let values = RecordCardValues(report: report)
        let renderer = ImageRenderer(content: DailyRecordCard(day: day, color: color, values: values)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .medium))
        renderer.scale = 2
        guard let image = renderer.uiImage else { throw CardError.renderingFailed }
        return Card(image: image)
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: [RecordCardImageSource(image: card.image), RecordCardCaption()],
            applicationActivities: nil
        )
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private final class RecordCardImageSource: NSObject, UIActivityItemSource {
    let image: UIImage

    init(image: UIImage) {
        self.image = image
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        image
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        image
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = "blink"
        metadata.imageProvider = NSItemProvider(object: squareThumbnail())
        return metadata
    }

    private func squareThumbnail() -> UIImage {
        let side: CGFloat = 240
        let size = CGSize(width: side, height: side)
        let scale = (side - 16) / max(image.size.width, image.size.height)
        let width = image.size.width * scale
        let height = image.size.height * scale

        return UIGraphicsImageRenderer(size: size).image { context in
            UIColor(red: 0.96, green: 0.94, blue: 0.99, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(x: (side - width) / 2, y: (side - height) / 2, width: width, height: height))
        }
    }
}

private final class RecordCardCaption: NSObject, UIActivityItemSource {
    private let text = "今日の目の記録 | blink\nhttps://euphonious-pixie-801225.netlify.app/"

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        text
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        if activityType == .airDrop || activityType == .saveToCameraRoll {
            return nil
        }
        return text
    }
}

private struct RecordCardValues {
    let blink: String
    let work: String
    let distance: String

    init(report: DailyBlinkReport) {
        blink = report.averageRate.map { $0.formatted(.number.precision(.fractionLength(0...1))) + "回/分" } ?? "—"
        if let seconds = report.metrics.totalWorkSeconds {
            let minutes = seconds / 60
            work = minutes >= 60 ? "\(minutes / 60)時間\(minutes % 60)分" : "\(minutes)分"
        } else {
            work = "—"
        }
        distance = report.metrics.proximityAverage.map {
            $0.formatted(.number.precision(.fractionLength(0...ReportMetric.proximity.digits))) + " " + ReportMetric.proximity.unit
        } ?? "—"
    }
}

private struct DailyRecordCard: View {
    let day: Date
    let color: MeerkatColor
    let values: RecordCardValues

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 30) {
                MeerkatStaticView(color: color, pose: .seated)
                    .frame(width: 248, height: 248)
                    .frame(width: 186, height: 190, alignment: .top)
                    .background(
                        LinearGradient(
                            colors: [iPhoneTheme.softPurple.opacity(0.38), iPhoneTheme.softPurple.opacity(0.85)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 26))

                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        metric("瞬き", values.blink, icon: "eye", tint: iPhoneTheme.accentPurple)
                        metric("作業時間", values.work, icon: "clock", tint: iPhoneTheme.accentPurple)
                    }
                    GridRow {
                        metric("平均距離", values.distance, icon: "ruler", tint: iPhoneTheme.accentPink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)

            Rectangle()
                .fill(iPhoneTheme.softPurple.opacity(0.55))
                .frame(height: 1)

            HStack(spacing: 10) {
                dateLabel
                Spacer()
                Text("blink")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(iPhoneTheme.textPrimary)
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 22)
        .background(iPhoneTheme.cardBackground, in: RoundedRectangle(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(iPhoneTheme.softPurple.opacity(0.8), lineWidth: 1)
        }
        .shadow(color: iPhoneTheme.textPrimary.opacity(0.07), radius: 9, y: 3)
        .padding(15)
        .frame(width: 600, height: 315)
        .background(iPhoneTheme.background)
    }

    private var dateLabel: some View {
        Text(DisplayDateFormat.fullDate.string(from: day))
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(iPhoneTheme.textPrimary)
    }

    private func metric(_ label: String, _ value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(tint)
                Text(label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(iPhoneTheme.textSecondary)
            }
            Text(value)
                .font(.system(size: 21, weight: .semibold, design: .rounded))
                .foregroundStyle(iPhoneTheme.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 78, alignment: .leading)
        .background(iPhoneTheme.background.opacity(0.72), in: RoundedRectangle(cornerRadius: 15))
    }
}
#endif
