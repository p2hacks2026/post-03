// DEBUG用の独立した通知判定デモ。ミーアキャットの表示とは連動しない。
#if os(macOS)
import SwiftUI

private enum DemoFatigue: String, CaseIterable, Identifiable {
    case low = "低"
    case medium = "中"
    case high = "高"

    var id: Self { self }
}

private enum DemoNotificationMode: String, CaseIterable, Identifiable {
    case focus = "集中優先"
    case balanced = "バランス"
    case health = "健康優先"

    var id: Self { self }
}

private enum DemoPrompt: String, Identifiable, Equatable {
    case subtle = "そろそろ休憩しない？" // ミーアキャット Level 1 に相当
    case strong = "休憩しようよ〜" // 全身で休憩を提案　に相当

    var id: Self { self }
}

struct NotificationDemoView: View {
    @ObservedObject var meerkatOverlay: MeerkatOverlayManager
    let secondsSinceLastInput: Int
    let hasDetectedInputSinceStart: Bool
    let canStartBreak: Bool
    let canEvaluateAutomaticNotifications: Bool
    let onTakeBreak: () -> Void

    @State private var fatigue: DemoFatigue = .medium
    @State private var mode: DemoNotificationMode = .balanced
    @State private var manualPrompt: DemoPrompt?
    @State private var pendingPrompt: DemoPrompt?
    @State private var snoozeUntil: Date?
    @State private var snoozeCount = 0
    @State private var ownsMeerkatOverlay = false

    private let snoozesBeforeUrgentLevel = 3

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let now = timeline.date
            let snoozing = snoozeUntil.map { $0 > now } ?? false
            let automaticPrompt = canEvaluateAutomaticNotifications ? self.automaticPrompt : nil
            let prompt = snoozing ? nil : (pendingPrompt ?? manualPrompt ?? automaticPrompt)

            VStack(alignment: .leading, spacing: 10) {
                Text("通知デモ")
                    .font(.headline)

                Picker("通知モード", selection: $mode) {
                    ForEach(DemoNotificationMode.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)

                Picker("仮の疲労度", selection: $fatigue) {
                    ForEach(DemoFatigue.allCases) { level in
                        Text(level.rawValue).tag(level)
                    }
                }
                .pickerStyle(.segmented)

                Text("最後の操作から \(secondsSinceLastInput) 秒（20秒で操作停止と判定）")
                    .monospacedDigit()

                HStack {
                    Button("控えめ通知を表示") {
                        manualPrompt = .subtle
                        pendingPrompt = .subtle
                        snoozeCount = 0
                        snoozeUntil = nil
                    }
                    Button("強め通知を表示") {
                        manualPrompt = .strong
                        pendingPrompt = .strong
                        snoozeCount = 0
                        snoozeUntil = nil
                    }
                    Button("自動判定") {
                        manualPrompt = nil
                        pendingPrompt = automaticPrompt
                        snoozeCount = 0
                        snoozeUntil = nil
                    }
                }

                if snoozing, let snoozeUntil {
                    Text("スヌーズ中：あと \(max(0, Int(snoozeUntil.timeIntervalSince(now).rounded(.up)))) 秒で再判定します")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else if let prompt {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(prompt.rawValue)
                            .font(prompt == .strong ? .title3.weight(.semibold) : .body)
                        HStack {
                            Button("休憩する") {
                                manualPrompt = nil
                                pendingPrompt = nil
                                snoozeCount = 0
                                snoozeUntil = nil
                                dismissLinkedMeerkat()
                                onTakeBreak()
                            }
                            .disabled(!canStartBreak)
                            Button("もう少し後で") {
                                pendingPrompt = nil
                                snoozeCount += 1
                                snoozeUntil = now.addingTimeInterval(30)
                                dismissLinkedMeerkat()
                            }
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(prompt == .strong ? Color.orange.opacity(0.16) : Color.blue.opacity(0.10))
                    .clipShape(.rect(cornerRadius: 8))
                } else {
                    Text("判定結果：通知なし")
                        .foregroundStyle(.secondary)
                }

                Text("デモ条件：操作中は低＝通知なし／中＝健康優先のみ控えめ／高＝バランス・健康優先で控えめ。20秒以上の停止後は低＝通知なし／中＝集中優先は通知なし、バランスは控えめ、健康優先は強め／高＝全モードで強め。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.06))
            .clipShape(.rect(cornerRadius: 10))
            .onChange(of: automaticPrompt) { _, newPrompt in
                guard !snoozing, manualPrompt == nil, let newPrompt else { return }
                if pendingPrompt == nil || (pendingPrompt == .subtle && newPrompt == .strong) {
                    pendingPrompt = newPrompt
                }
            }
            .onChange(of: prompt) { _, newPrompt in
                synchronizeMeerkat(with: newPrompt)
            }
            .onChange(of: snoozing) { wasSnoozing, isSnoozing in
                guard wasSnoozing, !isSnoozing, manualPrompt == nil else { return }
                pendingPrompt = automaticPrompt
            }
            .onChange(of: canStartBreak) { _, canStart in
                guard !canStart else { return }
                manualPrompt = nil
                pendingPrompt = nil
                snoozeCount = 0
                snoozeUntil = nil
                dismissLinkedMeerkat()
            }
            .onAppear { synchronizeMeerkat(with: prompt) }
            .onDisappear { dismissLinkedMeerkat() }
        }
    }

    private var automaticPrompt: DemoPrompt? {
        guard canEvaluateAutomaticNotifications else { return nil }
        let isIdle = secondsSinceLastInput >= 20
        // 開始・再開直後は「操作中」の通知を出さず、20秒の停止判定か実入力を待つ。
        if !isIdle && !hasDetectedInputSinceStart { return nil }
        switch (isIdle, fatigue, mode) {
        case (_, .low, _):
            return nil
        case (false, .medium, .health), (false, .high, .balanced), (false, .high, .health):
            return .subtle
        case (false, _, _):
            return nil
        case (true, .medium, .focus):
            return nil
        case (true, .medium, .balanced):
            return .subtle
        case (true, .medium, .health), (true, .high, _):
            return .strong
        }
    }

    private func synchronizeMeerkat(with prompt: DemoPrompt?) {
        guard let prompt else {
            dismissLinkedMeerkat()
            return
        }
        let level: RestAlertLevel
        if snoozeCount >= snoozesBeforeUrgentLevel {
            level = .urgent
        } else {
            level = prompt == .subtle ? .gentle : .concerned
        }
        meerkatOverlay.showPersistent(level)
        ownsMeerkatOverlay = true
    }

    private func dismissLinkedMeerkat() {
        guard ownsMeerkatOverlay else { return }
        meerkatOverlay.dismiss()
        ownsMeerkatOverlay = false
    }
}
#endif
