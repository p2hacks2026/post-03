#if os(iOS)
import SwiftUI

struct HomeSessionCards: View {
    @ObservedObject var history: SessionHistory
    let showReport: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Button(action: showReport) {
                VStack(alignment: .leading, spacing: 18) {
                    HStack {
                        Text("前回比")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(iPhoneTheme.textPrimary)

                        Spacer()

                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(iPhoneTheme.textSecondary)
                            .accessibilityHidden(true)
                    }

                    HStack(spacing: 0) {
                        diffColumn(title: "瞬き", change: history.comparison?.blinkRate)
                        diffColumn(title: "距離", change: history.comparison?.proximity)
                        diffColumn(title: "連続作業", change: history.comparison?.continuousWork)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("レポートを開きます")

            if case .failed = history.state {
                Button("再読み込み") { history.reload() }
                    .font(.subheadline)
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
}
#endif
