// DEBUG用の通知デモ。実測した疲労度とミーアキャット表示を連動させる。
#if os(macOS)
import SwiftUI

private enum DemoFatigue: String {
    case low = "低"
    case medium = "中"
    case high = "高"
}

private enum DemoNotificationMode: String, CaseIterable, Identifiable {
    case focus = "集中優先"
    case balanced = "バランス"
    case health = "健康優先"

    var id: Self { self }
}

private enum DemoPrompt: String, Identifiable, Equatable {
    case subtle = "そろそろ休憩しない？" // ミーアキャット Level 1 に相当
    case strong = "休憩しようよ〜" // 全身で休憩　に相当

    var id: Self { self }
}

struct NotificationDemoView: View {
    @ObservedObject var meerkatOverlay: MeerkatOverlayManager
    let secondsSinceLastInput: Int
    let hasDetectedInputSinceStart: Bool
    let canStartBreak: Bool
    let canEvaluateAutomaticNotifications: Bool
    let fatigueLevel: String?
    let fatigueScore: Double?
    let sessionID: UUID?
    let continuousWorkSeconds: Int
    let secondsSinceLastBreak: Int
    let onTakeBreak: () -> Void

    private struct FatigueSample: Equatable {
        let at: Date
        let score: Double
    }

    @AppStorage("notificationPersonalizationEnabled") private var personalizationEnabled = true
    @State private var mode: DemoNotificationMode = .balanced
    @State private var manualPrompt: DemoPrompt?
    @State private var pendingPrompt: DemoPrompt?
    @State private var snoozeUntil: Date?
    @State private var snoozeCount = 0
    @State private var lastNotificationResponse: BreakNotificationResponse?
    @State private var isSuppressingTimedOutPrompt = false
    @State private var ownsMeerkatOverlay = false
    @State private var activeNotificationRecordID: UUID?
    @State private var fatigueSamples: [FatigueSample] = []
    @State private var recordingError: String?

    private let snoozesBeforeUrgentLevel = 3

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let now = timeline.date
            let snoozing = snoozeUntil.map { $0 > now } ?? false
            let automaticPrompt = canEvaluateAutomaticNotifications ? self.automaticPrompt : nil
            let prompt = snoozing || isSuppressingTimedOutPrompt
                ? nil
                : (pendingPrompt ?? manualPrompt ?? automaticPrompt)
            let resultLabel = snoozing ? "スヌーズ中" : (prompt == .subtle ? "控えめ通知" : (prompt == .strong ? "強め通知" : "通知なし"))

            VStack(alignment: .leading, spacing: 10) {
                Text("通知デモ")
                    .font(.headline)

                HStack(spacing: 8) {
                    Picker("通知モード", selection: $mode) {
                        ForEach(DemoNotificationMode.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)

                }

                VStack(alignment: .leading, spacing: 4) {
                    Toggle("パーソナライズ（通知データの記録）", isOn: $personalizationEnabled)
                        .toggleStyle(.switch)
                    Text(personalizationEnabled
                         ? "オン：通知と反応を端末内のJSONに記録します（通知タイミングの自動調整は未対応）"
                         : "オフ：通知イベントは記録しません。計測セッションのJSON保存は別です")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 10) {
                    Text("最後の操作から \(secondsSinceLastInput) 秒")
                        .monospacedDigit()
                        .fixedSize()
                    Button("控えめ通知を表示") {
                        manualPrompt = .subtle
                        pendingPrompt = .subtle
                        snoozeCount = 0
                        snoozeUntil = nil
                        isSuppressingTimedOutPrompt = false
                    }
                    Button("強め通知を表示") {
                        manualPrompt = .strong
                        pendingPrompt = .strong
                        snoozeCount = 0
                        snoozeUntil = nil
                        isSuppressingTimedOutPrompt = false
                    }
                    Button("自動判定") {
                        manualPrompt = nil
                        pendingPrompt = automaticPrompt
                        snoozeCount = 0
                        snoozeUntil = nil
                        isSuppressingTimedOutPrompt = false
                    }
                    Text("判定結果：\(resultLabel)")
                        .lineLimit(1)
                        .fixedSize()
                    if let lastNotificationResponse {
                        Text("直近の結果：\(lastNotificationResponse.label)")
                            .lineLimit(1)
                            .fixedSize()
                    }
                }
                .controlSize(.small)

                if snoozing, let snoozeUntil {
                    Text("スヌーズ中：あと \(max(0, Int(snoozeUntil.timeIntervalSince(now).rounded(.up)))) 秒で再判定します")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let recordingError {
                    Text("通知記録を保存できませんでした：\(recordingError)")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.06))
            .clipShape(.rect(cornerRadius: 10))
            .onChange(of: automaticPrompt) { _, newPrompt in
                isSuppressingTimedOutPrompt = false
                guard !snoozing, manualPrompt == nil, let newPrompt else { return }
                if pendingPrompt == nil || (pendingPrompt == .subtle && newPrompt == .strong) {
                    pendingPrompt = newPrompt
                }
            }
            .onChange(of: fatigueScore) { _, newScore in
                appendFatigueSample(newScore)
            }
            .onChange(of: prompt) { _, newPrompt in
                synchronizeMeerkat(with: newPrompt)
            }
            .onChange(of: personalizationEnabled) { _, isEnabled in
                recordingError = nil
                if !isEnabled {
                    activeNotificationRecordID = nil
                } else if let prompt {
                    // 記録をオンにした時点で表示中の通知を、新しい記録対象として扱う。
                    synchronizeMeerkat(with: prompt)
                }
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
            .onAppear {
                appendFatigueSample(fatigueScore)
                synchronizeMeerkat(with: prompt)
            }
            .onDisappear { dismissLinkedMeerkat() }
        }
    }

    private var automaticPrompt: DemoPrompt? {
        guard canEvaluateAutomaticNotifications,
              let fatigueLevel,
              let fatigue = DemoFatigue(rawValue: fatigueLevel) else { return nil }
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
            activeNotificationRecordID = nil
            dismissLinkedMeerkat()
            return
        }
        let level: RestAlertLevel
        if snoozeCount >= snoozesBeforeUrgentLevel {
            level = .urgent
        } else {
            level = prompt == .subtle ? .gentle : .concerned
        }
        let notificationID = activeNotificationRecordID ?? createNotificationRecord(for: prompt)
        activeNotificationRecordID = notificationID
        meerkatOverlay.showPersistent(
            level,
            prompt: prompt.rawValue,
            canStartBreak: canStartBreak,
            shouldAskSnoozeReason: { personalizationEnabled },
            onRest: { restFromPrompt(recordID: activeNotificationRecordID) },
            onSnooze: { reason in snoozeFromPrompt(reason, recordID: activeNotificationRecordID) },
            onNoResponse: { noResponseToPrompt(recordID: activeNotificationRecordID) }
        )
        ownsMeerkatOverlay = true
    }

    private func restFromPrompt(recordID: UUID?) {
        recordOutcome(.init(kind: .breakStarted, occurredAt: .now), for: recordID)
        lastNotificationResponse = .breakStarted
        activeNotificationRecordID = nil
        manualPrompt = nil
        pendingPrompt = nil
        snoozeCount = 0
        snoozeUntil = nil
        dismissLinkedMeerkat()
        onTakeBreak()
    }

    private func snoozeFromPrompt(_ reason: SnoozeReason, recordID: UUID?) {
        recordOutcome(.init(kind: .snoozed, occurredAt: .now, snoozeReason: reason), for: recordID)
        lastNotificationResponse = .snoozed(reason)
        activeNotificationRecordID = nil
        pendingPrompt = nil
        snoozeCount += 1
        snoozeUntil = .now.addingTimeInterval(30)
        dismissLinkedMeerkat()
    }

    private func noResponseToPrompt(recordID: UUID?) {
        recordOutcome(.init(kind: .noResponse, occurredAt: .now), for: recordID)
        lastNotificationResponse = .noResponse
        activeNotificationRecordID = nil
        manualPrompt = nil
        pendingPrompt = nil
        isSuppressingTimedOutPrompt = true
        dismissLinkedMeerkat()
    }

    private func createNotificationRecord(for prompt: DemoPrompt) -> UUID? {
        guard personalizationEnabled else { return nil }
        let now = Date.now
        let id = UUID()
        let context = NotificationEventContext(
            fatigueScore: fatigueScore,
            fatigueDelta60s: fatigueDelta60s,
            continuousWorkSeconds: max(0, continuousWorkSeconds),
            secondsSinceLastInput: max(0, secondsSinceLastInput),
            secondsSinceLastNotification: nil,
            secondsSinceLastSnooze: nil,
            secondsSinceLastBreak: max(0, secondsSinceLastBreak),
            snoozesThisEpisode: snoozeCount
        )
        let record = NotificationEventRecord(
            id: id,
            sessionID: sessionID,
            shownAt: now,
            timeZoneIdentifier: TimeZone.current.identifier,
            mode: mode.storageCode,
            notificationType: prompt.storageCode,
            context: context,
            outcome: nil,
            feedback: nil
        )
        Task { @MainActor in
            guard personalizationEnabled else { return }
            do {
                try await NotificationEventStore.shared.append(record)
                recordingError = nil
            } catch {
                recordingError = error.localizedDescription
            }
        }
        return id
    }

    private func recordOutcome(_ outcome: NotificationEventOutcome, for id: UUID?) {
        guard personalizationEnabled, let id else { return }
        Task { @MainActor in
            guard personalizationEnabled else { return }
            do {
                try await NotificationEventStore.shared.recordOutcome(outcome, for: id)
                recordingError = nil
            } catch {
                recordingError = error.localizedDescription
            }
        }
    }

    private func appendFatigueSample(_ score: Double?) {
        guard let score, score.isFinite else { return }
        let now = Date.now
        fatigueSamples = fatigueSamples.filter { now.timeIntervalSince($0.at) <= 120 }
        fatigueSamples.append(FatigueSample(at: now, score: score))
    }

    private var fatigueDelta60s: Double? {
        guard let latest = fatigueSamples.last,
              let earlier = fatigueSamples.last(where: {
                  let age = latest.at.timeIntervalSince($0.at)
                  return age >= 55 && age <= 65
              }) else { return nil }
        return latest.score - earlier.score
    }

    private func dismissLinkedMeerkat() {
        guard ownsMeerkatOverlay else { return }
        meerkatOverlay.dismiss()
        ownsMeerkatOverlay = false
    }
}

private extension DemoNotificationMode {
    var storageCode: String {
        switch self {
        case .focus: "focus"
        case .balanced: "balanced"
        case .health: "health"
        }
    }
}

private extension DemoPrompt {
    var storageCode: String {
        switch self {
        case .subtle: "subtle"
        case .strong: "strong"
        }
    }
}
#endif
