// DEBUG用の通知デモ。実測した疲労度とミーアキャット表示を連動させる。
#if os(macOS)
import SwiftUI

private enum DemoFatigue: String {
    case low = "低"
    case medium = "中"
    case high = "高"
}

private enum DemoNotificationMode: String, CaseIterable, Identifiable {
    case gentle
    case balanced
    case clear

    var id: Self { self }
    var title: String {
        switch self {
        case .gentle: "やさしく"
        case .balanced: "バランス"
        case .clear: "しっかり"
        }
    }

    var storageCode: String {
        switch self {
        case .gentle: "focus"
        case .balanced: "balanced"
        case .clear: "health"
        }
    }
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
    let lastBreakDuration: TimeInterval?
    let onTakeBreak: () -> Void

    private struct FatigueSample: Equatable {
        let at: Date
        let score: Double
    }

    @ObservedObject private var personalizationSettings = NotificationPersonalizationSettingsStore.shared
    @AppStorage("notificationPersonality") private var savedNotificationPersonality = "balanced"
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
    private let snoozeDuration: TimeInterval = 3 * 60
    // 入力停止だけでは画面を読んでいる・考えている状態を区別できないため、短い空白を停止扱いしにくい60秒を採用。
    private let idleThresholdSeconds = 60
    private var mode: DemoNotificationMode {
        DemoNotificationMode(rawValue: savedNotificationPersonality) ?? .balanced
    }
    private var personalizationEnabled: Bool { personalizationSettings.isEnabled }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let now = timeline.date
            let snoozing = snoozeUntil.map { $0 > now } ?? false
            let coolingDown = isCoolingDown(at: now)
            let automaticPrompt = canEvaluateAutomaticNotifications ? self.automaticPrompt : nil
            let prompt = snoozing || coolingDown || isSuppressingTimedOutPrompt
                ? nil
                : (pendingPrompt ?? manualPrompt ?? automaticPrompt)
            let resultLabel = snoozing ? "スヌーズ中" : (coolingDown ? "クールダウン中" : (prompt == .subtle ? "控えめ通知" : (prompt == .strong ? "強め通知" : "通知なし")))

            VStack(alignment: .leading, spacing: 10) {
                Text("通知デモ")
                    .font(.headline)

                HStack(spacing: 8) {
                    Picker("通知モード", selection: $savedNotificationPersonality) {
                        ForEach(DemoNotificationMode.allCases) { option in
                            Text(option.title).tag(option.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)

                }

                VStack(alignment: .leading, spacing: 4) {
                    Toggle("パーソナライズ（通知データの記録）", isOn: $personalizationSettings.isEnabled)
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
                    Button("Watch実機通知") {
                        guard let sessionID else { return }
                        WatchPushCloud.publishRestPrompt(sessionID: sessionID, level: .gentle)
                    }
                    .disabled(sessionID == nil)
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
                guard !snoozing, !coolingDown, manualPrompt == nil, let newPrompt else { return }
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
            .onChange(of: personalizationSettings.isEnabled) { _, isEnabled in
                recordingError = nil
                if !isEnabled {
                    activeNotificationRecordID = nil
                } else if let prompt {
                    // 記録をオンにした時点で表示中の通知を、新しい記録対象として扱う。
                    synchronizeMeerkat(with: prompt)
                }
            }
            .onChange(of: snoozing) { wasSnoozing, isSnoozing in
                guard wasSnoozing, !isSnoozing, !coolingDown, manualPrompt == nil else { return }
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
        let isIdle = secondsSinceLastInput >= idleThresholdSeconds
        // 開始・再開直後は「操作中」の通知を出さず、60秒の入力停止判定か実入力を待つ。
        if !isIdle && !hasDetectedInputSinceStart { return nil }
        switch (isIdle, fatigue, mode) {
        case (_, .low, _):
            return nil
        case (false, .medium, .clear), (false, .high, .balanced), (false, .high, .clear):
            return .subtle
        case (false, _, _):
            return nil
        case (true, .medium, .gentle):
            return nil
        case (true, .medium, .balanced):
            return .subtle
        case (true, .medium, .clear), (true, .high, _):
            return .strong
        }
    }

    private func isCoolingDown(at now: Date) -> Bool {
        guard let duration = lastBreakDuration, duration >= 20 else { return false }
        let elapsed = TimeInterval(max(0, secondsSinceLastBreak))
        if duration < 10 * 60 {
            return elapsed < 20 * 60
        }
        guard elapsed < 60 * 60 else { return false }
        if elapsed < 20 * 60 { return true }
        guard mode == .clear, elapsed >= 30 * 60 else { return true }
        return !didFatigueRiseBy20DuringExceptionWindow(at: now)
    }

    private func didFatigueRiseBy20DuringExceptionWindow(at now: Date) -> Bool {
        guard let resumeAt = latestBreakResumeTime(at: now) else { return false }
        let windowStart = resumeAt.addingTimeInterval(20 * 60)
        let windowEnd = resumeAt.addingTimeInterval(30 * 60)
        guard now >= windowEnd,
              let baseline = nearestFatigueSample(to: windowStart),
              let endpoint = nearestFatigueSample(to: windowEnd) else { return false }
        return endpoint.score - baseline.score >= 20
    }

    private func nearestFatigueSample(to target: Date) -> FatigueSample? {
        fatigueSamples
            .filter { abs($0.at.timeIntervalSince(target)) <= 5 }
            .min { abs($0.at.timeIntervalSince(target)) < abs($1.at.timeIntervalSince(target)) }
    }

    private func latestBreakResumeTime(at now: Date) -> Date? {
        guard lastBreakDuration != nil else { return nil }
        return now.addingTimeInterval(-TimeInterval(max(0, secondsSinceLastBreak)))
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
        let didShow = meerkatOverlay.showPersistent(
            level,
            prompt: prompt.rawValue,
            canStartBreak: canStartBreak,
            onRest: { restFromPrompt(recordID: activeNotificationRecordID) },
            onSnooze: { reason in snoozeFromPrompt(reason, recordID: activeNotificationRecordID) },
            onNoResponse: { noResponseToPrompt(recordID: activeNotificationRecordID) }
        )
        ownsMeerkatOverlay = true
        if didShow, manualPrompt == nil, canEvaluateAutomaticNotifications, let sessionID {
            WatchPushCloud.publishRestPrompt(sessionID: sessionID, level: level)
        }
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
        snoozeUntil = .now.addingTimeInterval(snoozeDuration)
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
        fatigueSamples = fatigueSamples.filter { now.timeIntervalSince($0.at) <= 65 * 60 }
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

private extension DemoPrompt {
    var storageCode: String {
        switch self {
        case .subtle: "subtle"
        case .strong: "strong"
        }
    }
}
#endif
