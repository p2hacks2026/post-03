import SwiftUI

struct HomeView: View {
    @ObservedObject var store: iPhoneStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // ヘッダー
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(store.dateText)
                            .font(.subheadline)
                            .foregroundStyle(iPhoneTheme.textSecondary)
                        Text("今日の目の調子")
                            .font(.title2.weight(.bold))
                            .foregroundStyle(iPhoneTheme.textPrimary)
                    }
                    Spacer()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.isPCConnected ? iPhoneTheme.accentPurple : Color.gray)
                            .frame(width: 7, height: 7)
                        Text(store.isPCConnected ? "PC接続中" : "未接続")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(iPhoneTheme.textSecondary)
                    }
                }

                // キャラクターカード
                VStack(spacing: 16) {
                    MeerkatStaticView(
                        color: MeerkatColor(label: store.selectedCharacterName),
                        pose: .seated
                    )
                    .frame(width: 150, height: 195)

                    Text(store.currentStatusText)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(iPhoneTheme.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .iPhoneCard(backgroundColor: iPhoneTheme.softPurple.opacity(0.55), cornerRadius: 24)

                #if os(iOS)
                // TODO: レポート画面に同期記録の表示を実装したら、確認用のカードを削除する。
                LatestSessionCard()
                #endif

                // 前回比カード
                VStack(alignment: .leading, spacing: 18) {
                    Text("前回比")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(iPhoneTheme.textPrimary)

                    HStack(spacing: 0) {
                        diffColumn(title: "瞬き", diff: store.blinkDiff, unit: "回/分")
                        diffColumn(title: "距離", diff: store.distanceDiff, unit: "cm")
                        diffColumn(title: "連続作業", diff: store.workDurationDiff, unit: "分")
                    }
                }
                .padding(24)
                .iPhoneCard()
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 100)
        }
    }

    private func diffColumn(title: String, diff: Int, unit: String) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.caption)
                .foregroundStyle(iPhoneTheme.textSecondary)

            Image(systemName: diff >= 0 ? "arrow.up" : "arrow.down")
                .font(.title3.weight(.bold))
                .foregroundStyle(iPhoneTheme.accentPurple)

            Text("\(abs(diff)) \(unit)")
                .font(.headline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(iPhoneTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }
}
