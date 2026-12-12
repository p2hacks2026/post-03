import SwiftUI

struct SettingsView: View {
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @ObservedObject var history: SessionHistory
    @Binding var selectedTab: iPhoneTab
    @State private var isMeerkatPickerPresented = false
    @State private var isPersonalizationInfoPresented = false
    @State private var guideDevice: SettingsDevice?
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    #if os(iOS)
    @State private var isNotificationExpanded = false
    @State private var isPersonalizationExpanded = false
    @ObservedObject private var watchSync = MeerkatWatchColorSync.shared
    @ObservedObject private var personalizationSettings = NotificationPersonalizationSettingsStore.shared
    @AppStorage(NotificationPersonality.storageKey) private var notificationPersonality = NotificationPersonality.balanced
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                #if os(iOS)
                SyncAccountSection(onAccountChanged: history.reload)
                #endif

                characterCard

                #if os(iOS)
                SettingsSection(title: "通知") {
                    VStack(spacing: 0) {
                        notificationRows
                        Divider().padding(.horizontal, 16)
                        RestDaysRows()
                        Divider().padding(.horizontal, 16)
                        notificationPersonalizationRows
                    }
                    .iPhoneCard()
                }
                #endif

                SettingsSection(title: "デバイス") {
                    VStack(spacing: 0) {
                        #if os(iOS)
                        deviceRow(.watch, status: watchStatus)
                        Divider().padding(.horizontal, 16)
                        #endif
                        deviceRow(.mac, status: macStatus)
                    }
                    .iPhoneCard()
                }

                Text("カメラ映像は保存しません。")
                    .font(.caption)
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
        #if os(iOS)
        .sheet(isPresented: $isPersonalizationInfoPresented) {
            NotificationPersonalizationInfoSheet()
                .presentationDetents([.height(550)])
                .presentationDragIndicator(.visible)
        }
        #endif
        #if os(iOS)
        .fullScreenCover(isPresented: isGuidePresented) {
            if let device = guideDevice {
                DeviceGuidePopup(device: device)
                    .presentationBackground(.clear)
            }
        }
        #else
        .alert(guideDevice?.title ?? "", isPresented: isGuidePresented, presenting: guideDevice) { _ in
            Button("閉じる", role: .cancel) {}
        } message: { device in
            Text(device.guide)
        }
        #endif
    }

    private var header: some View {
        ZStack {
            HStack {
                Button {
                    selectedTab = .home
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(iPhoneTheme.textSecondary)
                }
                .accessibilityLabel("ホームに戻る")
                Spacer()
            }
            Text("設定")
                .font(.headline.bold())
                .foregroundStyle(iPhoneTheme.textPrimary)
        }
    }

    private var characterCard: some View {
        Button {
            isMeerkatPickerPresented = true
        } label: {
            HStack(spacing: 16) {
                MeerkatFaceView(color: meerkatColor.selection)
                    .frame(width: 52, height: 44)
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
                SettingsChevron()
            }
            .padding(20)
            .contentShape(Rectangle())
            .iPhoneCard(backgroundColor: iPhoneTheme.softPurple)
        }
        .buttonStyle(.plain)
    }

    #if os(iOS)
    private var notificationRows: some View {
        VStack(spacing: 0) {
            HStack {
                Text("通知のタイミング")
                    .font(.subheadline.bold())
                    .foregroundStyle(iPhoneTheme.textPrimary)
                    .accessibilityHidden(true)
                Spacer(minLength: 12)
                Button {
                    isNotificationExpanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Text(notificationPersonality.title)
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: isNotificationExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(iPhoneTheme.accentPurple)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("通知のタイミング")
                .accessibilityValue("\(notificationPersonality.title)、\(isNotificationExpanded ? "展開中" : "折りたたみ中")")
            }
            .padding(.horizontal, 16)

            if isNotificationExpanded {
                Divider().padding(.horizontal, 16)

                NotificationModeOptions(selection: $notificationPersonality)
                    .padding(12)
            }
        }
    }

    private var notificationPersonalizationRows: some View {
        VStack(spacing: 0) {
            Button {
                isPersonalizationExpanded.toggle()
            } label: {
                HStack(spacing: 12) {
                    Text("パーソナライズ")
                        .font(.subheadline.bold())
                        .foregroundStyle(iPhoneTheme.textPrimary)

                    Spacer(minLength: 0)

                    Text(personalizationSettings.isEnabled ? "オン" : "オフ")
                        .font(.subheadline.weight(.semibold))
                    Image(systemName: isPersonalizationExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(iPhoneTheme.accentPurple)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("パーソナライズ")
            .accessibilityValue("\(personalizationSettings.isEnabled ? "オン" : "オフ")、\(isPersonalizationExpanded ? "展開中" : "折りたたみ中")")

            if isPersonalizationExpanded {
                Divider().padding(.horizontal, 16)

                NotificationPersonalizationOptions(selection: $personalizationSettings.isEnabled) {
                    isPersonalizationInfoPresented = true
                }
                .padding(12)

                if let syncError = personalizationSettings.syncError {
                    Text(syncError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 16)
                }
            }
        }
    }

    private var watchStatus: DeviceStatus {
        switch watchSync.isWatchLinked {
        case true?: .confirmed("連携済み")
        case false?: .guide("未連携")
        case nil: .checking
        }
    }
    #endif

    private var macStatus: DeviceStatus {
        switch history.state {
        case .loading: .checking
        case .signedOut: .guide("未連携")
        case .empty: .guide("未同期")
        case .failed: .guide("確認できません")
        case .loaded: .confirmed("同期済み")
        }
    }

    private var isGuidePresented: Binding<Bool> {
        Binding(
            get: { guideDevice != nil },
            set: { if !$0 { guideDevice = nil } }
        )
    }

    @ViewBuilder
    private func deviceRow(_ device: SettingsDevice, status: DeviceStatus) -> some View {
        if case .guide = status {
            Button {
                guideDevice = device
            } label: {
                deviceLabel(device, status: status)
            }
            .buttonStyle(.plain)
        } else {
            deviceLabel(device, status: status)
                .accessibilityElement(children: .combine)
        }
    }

    private func deviceLabel(_ device: SettingsDevice, status: DeviceStatus) -> some View {
        HStack(spacing: 8) {
            Text(device.title)
                .font(.subheadline.bold())
                .foregroundStyle(iPhoneTheme.textPrimary)
            Spacer(minLength: 12)
            switch status {
            case .checking:
                Text("確認中…")
            case .guide(let text):
                Text(text)
                SettingsChevron()
            case .confirmed(let text):
                Text(text)
                    .foregroundStyle(iPhoneTheme.accentPurple)
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(iPhoneTheme.accentPurple)
                    .accessibilityHidden(true)
            }
        }
        .font(.subheadline)
        .foregroundStyle(iPhoneTheme.textSecondary)
        .padding(16)
        .contentShape(Rectangle())
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.caption)
                .foregroundStyle(iPhoneTheme.textSecondary)
                .padding(.leading, 4)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

struct SettingsChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(iPhoneTheme.textSecondary)
            .accessibilityHidden(true)
    }
}

private enum DeviceStatus {
    case checking
    case guide(String)
    case confirmed(String)
}

private enum SettingsDevice {
    case watch, mac

    var title: String {
        switch self {
        case .watch: "Apple Watch"
        case .mac: "Macとの接続"
        }
    }

    var symbol: String {
        switch self {
        case .watch: "applewatch"
        case .mac: "laptopcomputer"
        }
    }

    var summary: String {
        switch self {
        case .watch: "Apple Watchで通知を受け取れます。"
        case .mac: "Macで計測した記録を、iPhoneの「レポート」で確認できます。"
        }
    }

    var steps: [String] {
        switch self {
        case .watch:
            [
                "Apple WatchをiPhoneとペアリングします。",
                "iPhoneの「Watch」アプリを開き、「マイウォッチ」を選びます。",
                "「利用可能なApp」でBl!nkの横にある「インストール」をタップします。"
            ]
        case .mac:
            [
                "MacでBl!nkを開いてログインします。",
                "Macで計測したあと、iPhoneのBl!nkで「レポート」を開きます。"
            ]
        }
    }

    var guide: String {
        let numberedSteps = steps.enumerated().map { index, step in "\(index + 1). \(step)" }
        return ([summary, ""] + numberedSteps).joined(separator: "\n")
    }
}

#if os(iOS)
private struct DeviceGuidePopup: View {
    let device: SettingsDevice
    @Environment(\.dismiss) private var dismiss

    private let lavender = Color(red: 0.95, green: 0.91, blue: 1)
    private let purple = Color(red: 0.38, green: 0.25, blue: 0.57)

    var body: some View {
        ZStack {
            Color.black.opacity(0.24)
                .ignoresSafeArea()
                .onTapGesture { dismiss() }
                .accessibilityHidden(true)

            VStack(spacing: 22) {
                ViewThatFits(in: .vertical) {
                    instructions
                    ScrollView { instructions }
                }

                Button {
                    dismiss()
                } label: {
                    Text("閉じる")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(purple)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(lavender, in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 26)
            .frame(maxWidth: 360)
            .background(.white, in: RoundedRectangle(cornerRadius: 26))
            .shadow(color: .black.opacity(0.12), radius: 18, y: 6)
            .environment(\.colorScheme, .light)
            .padding(.horizontal, 18)
            .padding(.vertical, 24)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }

    private var instructions: some View {
        VStack(spacing: 18) {
            Image(systemName: device.symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(purple)
                .frame(width: 52, height: 52)
                .background(lavender, in: RoundedRectangle(cornerRadius: 17))
                .accessibilityHidden(true)

            VStack(spacing: 9) {
                Text(device.title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(device.summary)
                    .font(.subheadline)
                    .lineSpacing(4)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 16) {
                ForEach(device.steps.indices, id: \.self) { index in
                    HStack(alignment: .top, spacing: 12) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(purple)
                            .padding(5)
                            .frame(minWidth: 24, minHeight: 24)
                            .background(.white, in: Circle())

                        Text(device.steps[index])
                            .font(.subheadline)
                            .lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
            .background(lavender.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
#endif

#if os(iOS)
private struct NotificationModeOptions: View {
    @Binding var selection: NotificationPersonality

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(NotificationPersonality.allCases) { personality in
                option(personality)
            }
        }
    }

    private func option(_ personality: NotificationPersonality) -> some View {
        let isSelected = selection == personality
        return Button {
            selection = personality
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(personality.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(iPhoneTheme.textPrimary)
                    Text(personality.detail)
                        .font(.caption)
                        .foregroundStyle(iPhoneTheme.textSecondary)
                }
                Spacer()
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.body)
                    .foregroundStyle(isSelected ? iPhoneTheme.accentPurple : iPhoneTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(
                isSelected ? iPhoneTheme.softPurple : Color.clear,
                in: RoundedRectangle(cornerRadius: 12)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct NotificationPersonalizationOptions: View {
    @Binding var selection: Bool
    let onMoreInfo: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            option(
                title: "オン",
                detail: "あなたに合わせて通知のタイミングを最適化するための記録を取ります。いつでもやめることができます。",
                isSelected: selection,
                action: { selection = true },
                onMoreInfo: onMoreInfo
            )
            option(
                title: "オフ",
                detail: nil,
                isSelected: !selection,
                action: { selection = false }
            )
        }
    }

    @ViewBuilder
    private func option(
        title: String,
        detail: String?,
        isSelected: Bool,
        action: @escaping () -> Void,
        onMoreInfo: (() -> Void)? = nil
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(iPhoneTheme.textPrimary)
                    if let detail {
                        Text(detail)
                            .font(.caption)
                            .foregroundStyle(iPhoneTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.body)
                    .foregroundStyle(isSelected ? iPhoneTheme.accentPurple : iPhoneTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(
                isSelected ? iPhoneTheme.softPurple : Color.clear,
                in: RoundedRectangle(cornerRadius: 12)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])

        if let onMoreInfo {
            Button("詳しく", action: onMoreInfo)
                .font(.caption.weight(.semibold))
                .foregroundStyle(iPhoneTheme.accentPurple)
                .padding(.leading, 12)
                .padding(.bottom, 6)
        }
    }
}

private struct NotificationPersonalizationInfoSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    infoSection(
                        title: "どんなことを記録するの？",
                        text: "通知した時の疲労度や作業の状況と、休憩を受け入れたか、スヌーズしたかなどを記録します。スヌーズの理由を選んだ場合は、その理由も参考にします。"
                    )
                    infoSection(
                        title: "記録はどう使われるの？",
                        text: "将来、こうした情報から休憩を受け入れやすいタイミングを学び、あなたに合う通知を目指します。現在は学習機能と通知タイミングの自動調整はまだ利用できません。オンにすると、その準備として記録をためます。"
                    )
                    infoSection(
                        title: "いつでも停止できます",
                        text: "設定からオン／オフをいつでも切り替えられます。オフにすると、学習のための新しい記録は行われません。"
                    )
                }
                .padding(20)
            }
            .background(iPhoneTheme.background)
            .navigationTitle("パーソナライズについて")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    private func infoSection(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .foregroundStyle(iPhoneTheme.textPrimary)
            Text(text)
                .font(.body)
                .foregroundStyle(iPhoneTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
#endif

#if os(iOS)
private struct RestDaysRows: View {
    @AppStorage("longBreakWeekdays") private var selectedDays = Day.weekendMask
    @State private var isExpanded = false

    private var selectedDaySummary: String {
        switch selectedDays {
        case 0: "未選択"
        case Day.weekdayMask: "平日"
        case Day.weekendMask: "休日"
        case Day.weekdayMask | Day.weekendMask: "毎日"
        default:
            Day.allCases.filter { selectedDays & $0.bit != 0 }.map(\.title).joined(separator: "・")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                isExpanded.toggle()
            } label: {
                HStack(spacing: 12) {
                    Text("のんびり作業日")
                        .font(.subheadline.bold())
                        .foregroundStyle(iPhoneTheme.textPrimary)

                    Spacer(minLength: 0)

                    Text(selectedDaySummary)
                        .font(.subheadline.weight(.semibold))
                        .multilineTextAlignment(.trailing)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(iPhoneTheme.accentPurple)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("のんびり作業日")
            .accessibilityValue("\(selectedDaySummary)、\(isExpanded ? "展開中" : "折りたたみ中")")

            if isExpanded {
                Divider().padding(.horizontal, 16)

                VStack(alignment: .leading, spacing: 8) {
                    Text("長めの休憩を取りたい曜日を選べます。")
                        .font(.caption)
                        .foregroundStyle(iPhoneTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 2) {
                        ForEach(Day.allCases, id: \.self) { day in
                            dayButton(day)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    private func dayButton(_ day: Day) -> some View {
        let isSelected = selectedDays & day.bit != 0
        return Button {
            selectedDays ^= day.bit
        } label: {
            Text(day.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(iPhoneTheme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background {
                    Circle()
                        .fill(isSelected ? iPhoneTheme.softPurple : Color.clear)
                        .overlay {
                            Circle().strokeBorder(
                                isSelected ? iPhoneTheme.accentPurple : iPhoneTheme.textSecondary.opacity(0.25),
                                lineWidth: isSelected ? 2 : 1
                            )
                        }
                        .frame(maxWidth: 38, maxHeight: 38)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.title + "曜日")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private enum Day: Int, CaseIterable {
        case monday = 2, tuesday, wednesday, thursday, friday, saturday
        case sunday = 1

        static let weekendMask = saturday.bit | sunday.bit
        static let weekdayMask = monday.bit | tuesday.bit | wednesday.bit | thursday.bit | friday.bit

        var bit: Int { 1 << (rawValue - 1) }

        var title: String {
            switch self {
            case .monday: "月"
            case .tuesday: "火"
            case .wednesday: "水"
            case .thursday: "木"
            case .friday: "金"
            case .saturday: "土"
            case .sunday: "日"
            }
        }
    }
}
#endif
