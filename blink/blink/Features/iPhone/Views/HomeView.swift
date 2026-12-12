import SwiftUI

struct HomeView: View {
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @ObservedObject var store: iPhoneStore
    let history: SessionHistory
    let today: Date
    let isMacConnected: Bool
    let showReport: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // ヘッダー
                HStack(alignment: .center) {
                    Text(DisplayDateFormat.fullDate.string(from: today))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(iPhoneTheme.textPrimary)
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isMacConnected ? iPhoneTheme.accentPurple : Color.gray)
                            .frame(width: 7, height: 7)
                        Text(isMacConnected ? "接続中" : "未接続")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(iPhoneTheme.textSecondary)
                    }
                }

                // キャラクターカード
                VStack(spacing: 16) {
                    MeerkatStaticView(
                        color: meerkatColor.selection,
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
                HomeSessionCards(history: history, showReport: showReport)
                #endif
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 100)
        }
    }
}
