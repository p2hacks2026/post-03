#if os(iOS)
import SwiftUI

struct HomeSessionCards: View {
    @ObservedObject var history: SessionHistory

    var body: some View {
        VStack(spacing: 20) {
            // TODO: レポート画面に同期記録の表示を実装したら、確認用のカードを削除する。
            latestCard
            comparisonCard
        }
    }

    private var latestCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("直近の記録")
                .font(.subheadline.bold())
                .foregroundStyle(iPhoneTheme.textPrimary)
            switch history.state {
            case .loading:
                ProgressView("記録を読み込み中…")
                    .font(.subheadline)
            case .signedOut:
                message("設定からMacと同じアカウントでログインしてください。")
            case .empty:
                message("まだ計測記録がありません。")
            case .failed:
                message("記録を読み込めませんでした。")
                Button("再読み込み") {
                    history.reload()
                }
                .font(.subheadline)
            case .loaded(let latest, _):
                sessionDetails(latest)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .iPhoneCard()
    }

    @ViewBuilder
    private func sessionDetails(_ session: SessionHistory.Session) -> some View {
        message(session.endedAt.formatted(date: .abbreviated, time: .shortened))
        LabeledContent("瞬き", value: "\(session.blinkCount) 回")
        LabeledContent("作業時間", value: "\(session.workSeconds / 60)分 \(session.workSeconds % 60)秒")
        if let ratio = session.averageProximityRatio {
            let formatted = ratio.formatted(.number.precision(.fractionLength(2)))
            LabeledContent("顔の近さ（平均）", value: "基準の \(formatted) 倍")
        }
    }

    private var comparisonCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("前回比")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(iPhoneTheme.textPrimary)

            HStack(spacing: 0) {
                diffColumn(title: "瞬き", change: history.comparison?.blinkRate)
                diffColumn(title: "距離", change: history.comparison?.proximity)
                diffColumn(title: "連続作業", change: history.comparison?.continuousWork)
            }
        }
        .padding(24)
        .iPhoneCard()
    }

    private func diffColumn(title: String, change: SessionHistory.Change?) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(iPhoneTheme.textSecondary)

            Image(systemName: change?.arrow ?? "minus")
                .font(.title3.weight(.bold))
                .foregroundStyle(iPhoneTheme.accentPurple)
                .accessibilityHidden(true)

            Text(change?.magnitude ?? "—")
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(iPhoneTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(iPhoneTheme.textSecondary)
    }

}
#endif
