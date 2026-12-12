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

    @MainActor
    static func makeCard(day: Date, color: MeerkatColor) async -> Card? {
        let values: RecordCardValues
        if FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid,
           let report = try? await DailyBlinkReport.load(for: uid, on: day),
           Auth.auth().currentUser?.uid == uid,
           report.averageRate != nil || report.metrics.totalWorkSeconds != nil {
            values = RecordCardValues(report: report)
        } else {
            values = .sample
        }

        let renderer = ImageRenderer(content: DailyRecordCard(day: day, color: color, values: values)
            .environment(\.colorScheme, .light)
            .environment(\.dynamicTypeSize, .medium))
        renderer.scale = 2
        return renderer.uiImage.map { Card(image: $0) }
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
    let rest: String
    let isSample: Bool

    static let sample = Self(blink: "18回/分", work: "2時間14分", rest: "3回", isSample: true)

    private init(blink: String, work: String, rest: String, isSample: Bool) {
        self.blink = blink
        self.work = work
        self.rest = rest
        self.isSample = isSample
    }

    init(report: DailyBlinkReport) {
        blink = report.averageRate.map { $0.formatted(.number.precision(.fractionLength(0...1))) + "回/分" } ?? "—"
        if let seconds = report.metrics.totalWorkSeconds {
            let minutes = seconds / 60
            work = minutes >= 60 ? "\(minutes / 60)時間\(minutes % 60)分" : "\(minutes)分"
        } else {
            work = "—"
        }
        rest = "—"
        isSample = false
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
                        metric("休憩回数", values.rest, icon: "cup.and.saucer", tint: iPhoneTheme.accentPink)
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
                if values.isSample {
                    Text("サンプル")
                        .font(.system(size: 12))
                        .foregroundStyle(iPhoneTheme.textSecondary)
                }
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
