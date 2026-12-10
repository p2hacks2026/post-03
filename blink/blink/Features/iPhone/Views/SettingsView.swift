import SwiftUI

struct SettingsView: View {
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @ObservedObject var store: iPhoneStore
    @Binding var selectedTab: iPhoneTab
    @State private var isMeerkatPickerPresented = false
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    #if os(iOS)
    @AppStorage(NotificationPersonality.storageKey) private var notificationPersonality = NotificationPersonality.balanced
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // ヘッダー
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
                    Text("設定")
                        .font(.headline.bold())
                        .foregroundStyle(iPhoneTheme.textPrimary)
                }

                #if os(iOS)
                SyncAccountSection()
                #endif

                Button {
                    isMeerkatPickerPresented = true
                } label: {
                    HStack(spacing: 16) {
                        MeerkatFaceView(color: meerkatColor.selection)
                            .frame(width: 44, height: 44)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("キャラクター")
                                .font(.headline.bold())
                                .foregroundStyle(iPhoneTheme.textPrimary)
                            Text(meerkatColor.selection.characterName)
                                .font(.subheadline)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(iPhoneTheme.textSecondary)
                            .accessibilityHidden(true)
                    }
                    .padding(20)
                    .iPhoneCard(backgroundColor: iPhoneTheme.softPurple)
                }
                .buttonStyle(.plain)

#if os(iOS)
                VStack(alignment: .leading, spacing: 8) {
                    Text("通知")
                        .font(.caption)
                        .foregroundStyle(iPhoneTheme.textSecondary)
                        .padding(.leading, 4)

                    HStack {
                        Text("通知のタイミング")
                            .font(.subheadline.bold())
                            .foregroundStyle(iPhoneTheme.textPrimary)
                            .accessibilityHidden(true)
                        Spacer(minLength: 12)
                        Menu {
                            Picker("通知のタイミング", selection: $notificationPersonality) {
                                ForEach(NotificationPersonality.allCases) { personality in
                                    Text(personality.title).tag(personality)
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(notificationPersonality.title)
                                    .font(.subheadline.weight(.semibold))
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(iPhoneTheme.accentPurple)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("通知のタイミング")
                        .accessibilityValue(notificationPersonality.title)
                    }
                    .padding(.horizontal, 16)
                    .iPhoneCard()
                }
#endif

                // 画面とデバイスセクション
                VStack(alignment: .leading, spacing: 8) {
                    Text("画面とデバイス")
                        .font(.caption)
                        .foregroundStyle(iPhoneTheme.textSecondary)
                        .padding(.leading, 4)

                    VStack(spacing: 0) {
                        Toggle(isOn: $store.isAutoDisplayAdjustEnabled) {
                            Text("自動画面調整")
                                .font(.subheadline.bold())
                                .foregroundStyle(iPhoneTheme.textPrimary)
                        }
                        .tint(iPhoneTheme.barLightPurple)
                        .padding(.vertical, 12)

                        Divider()

                        Toggle(isOn: $store.isAppleWatchEnabled) {
                            Text("Apple Watch")
                                .font(.subheadline.bold())
                                .foregroundStyle(iPhoneTheme.textPrimary)
                        }
                        .tint(iPhoneTheme.barLightPurple)
                        .padding(.vertical, 12)

                        Divider()

                        HStack {
                            Text("Macとの接続")
                                .font(.subheadline.bold())
                                .foregroundStyle(iPhoneTheme.textPrimary)
                            Spacer()
                            Text(store.isPCConnected ? "接続中" : "未接続")
                                .font(.subheadline)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                        .padding(.vertical, 16)
                    }
                    .padding(.horizontal, 18)
                    .iPhoneCard()
                }

                Text("カメラ映像は保存しません。")
                    .font(.caption2)
                    .foregroundStyle(iPhoneTheme.textSecondary)
                    .padding(.leading, 4)

                #if DEBUG
                Button {
                    hasCompletedOnboarding = false
                } label: {
                    Label("オンボーディングを再表示", systemImage: "sparkles")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.bordered)
                .tint(iPhoneTheme.accentPurple)
                #endif
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 100)
        }
        .background(iPhoneTheme.background)
        .sheet(isPresented: $isMeerkatPickerPresented) {
            MeerkatColorPickerView(selection: $meerkatColor.selection)
        }
    }
}
