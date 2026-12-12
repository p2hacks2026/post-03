#if os(macOS)
import Foundation
import OSLog

/// Drives the rest notification flow for the regular macOS app, independently of debug UI.
@MainActor
final class MacRestNotificationCoordinator {
    private enum Prompt: String {
        case subtle = "そろそろ休憩しない？"
        case strong = "休憩しようよ〜"

        var storageCode: String {
            switch self {
            case .subtle: "subtle"
            case .strong: "strong"
            }
        }
    }

    private enum Mode: String {
        case gentle, balanced, clear
    }

    private struct FatigueSample {
        let at: Date
        let score: Double
    }

    private let measurement: MeasurementController
    private let overlay: MeerkatOverlayManager
    private let settings: NotificationPersonalizationSettingsStore
    private let logger = Logger(
        subsystem: "jp.p2hacks2026.blink.gonzo",
        category: "RestNotification"
    )

    private var evaluationTask: Task<Void, Never>?
    private var fatigueSamples: [FatigueSample] = []
    private var previousAutomaticPrompt: Prompt?
    private var pendingPrompt: Prompt?
    private var activePrompt: Prompt?
    private var activeNotificationRecordID: UUID?
    private var snoozeUntil: Date?
    private var snoozeCount = 0
    private var suppressingTimedOutPrompt = false
    private var ownsOverlay = false

    #if DEBUG
    // Demo video helper: after a measurement session starts, fake a high-fatigue
    // event once so the Mac overlay and the real Watch notification are captured
    // without waiting for the production fatigue thresholds.
    private var demoPushSessionID: UUID?
    private var demoSessionStartedAt: Date?
    private var didSendDemoWatchPush = false
    private var didSendDemoPrompt = false
    #endif

    private let snoozesBeforeUrgentLevel = 3
    private let snoozeDuration: TimeInterval = 3 * 60
    private let idleThresholdSeconds = 60

    init(
        measurement: MeasurementController,
        overlay: MeerkatOverlayManager,
        settings: NotificationPersonalizationSettingsStore = .shared
    ) {
        self.measurement = measurement
        self.overlay = overlay
        self.settings = settings
    }

    func start() {
        guard evaluationTask == nil else { return }
        evaluationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.evaluate(at: .now)
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
            }
        }
    }

    private func evaluate(at now: Date) {
        appendFatigueSample(measurement.fatigueScore, at: now)

        #if DEBUG
        if evaluateVideoDemo(at: now) { return }
        #endif

        guard measurement.canEvaluateAutomaticNotifications else {
            clearActivePrompt()
            pendingPrompt = nil
            snoozeUntil = nil
            snoozeCount = 0
            suppressingTimedOutPrompt = false
            previousAutomaticPrompt = nil
            return
        }

        let mode = Mode(rawValue: UserDefaults.standard.string(forKey: "notificationPersonality") ?? "balanced") ?? .balanced
        let automaticPrompt = evaluateAutomaticPrompt(mode: mode)
        if automaticPrompt != previousAutomaticPrompt {
            previousAutomaticPrompt = automaticPrompt
            suppressingTimedOutPrompt = false
            if let automaticPrompt {
                if pendingPrompt == nil || (pendingPrompt == .subtle && automaticPrompt == .strong) {
                    pendingPrompt = automaticPrompt
                }
            } else {
                pendingPrompt = nil
            }
        }

        if let snoozeUntil, snoozeUntil <= now {
            self.snoozeUntil = nil
            if pendingPrompt == nil { pendingPrompt = automaticPrompt }
        }

        let isSnoozing = snoozeUntil.map { $0 > now } ?? false
        let isCoolingDown = isInBreakCooldown(at: now, mode: mode)
        let prompt = isSnoozing || isCoolingDown || suppressingTimedOutPrompt
            ? nil
            : (pendingPrompt ?? automaticPrompt)

        guard let prompt else {
            clearActivePrompt()
            return
        }

        if activePrompt != prompt {
            let isNewNotification = activePrompt == nil
            activePrompt = prompt
            if isNewNotification {
                activeNotificationRecordID = settings.isEnabled
                    ? createNotificationRecord(for: prompt, mode: mode)
                    : nil
            }
            show(prompt)
        } else if settings.isEnabled, activeNotificationRecordID == nil {
            // If the user enables collection while a prompt is visible, start a record then.
            activeNotificationRecordID = createNotificationRecord(for: prompt, mode: mode)
            show(prompt)
        } else if !settings.isEnabled {
            activeNotificationRecordID = nil
        }
    }

    #if DEBUG
    /// Fires once, ten seconds after the user starts a new measurement session.
    /// This is compiled out of Archive/Release builds.
    private func evaluateVideoDemo(at now: Date) -> Bool {
        guard measurement.hasSession,
              !measurement.isOnBreak else {
            demoPushSessionID = nil
            demoSessionStartedAt = nil
            didSendDemoWatchPush = false
            didSendDemoPrompt = false
            return false
        }

        if demoSessionStartedAt == nil {
            // Start the demo timer from the local measurement action. The real
            // session ID may become available a moment later for Watch push.
            demoPushSessionID = measurement.currentSessionID
            demoSessionStartedAt = now
            didSendDemoWatchPush = false
            didSendDemoPrompt = false
        } else if let sessionID = measurement.currentSessionID {
            // Prefer the real ID when it becomes available before the prompt.
            demoPushSessionID = sessionID
        }

        guard let startedAt = demoSessionStartedAt else { return false }
        let elapsed = now.timeIntervalSince(startedAt)

        // Send the Watch notification five seconds before the local overlay so
        // the staged demo timing accounts for cloud delivery latency.
        if elapsed >= 5,
           !didSendDemoWatchPush,
           let sessionID = measurement.currentSessionID ?? demoPushSessionID {
            didSendDemoWatchPush = true
            demoPushSessionID = sessionID
            WatchPushCloud.publishRestPrompt(sessionID: sessionID, level: .concerned)
            logger.info("Video demo Watch push sent five seconds after measurement started")
        }

        guard elapsed >= 10 else { return false }

        if !didSendDemoPrompt {
            didSendDemoPrompt = true
            pendingPrompt = .strong
            activePrompt = .strong
            show(.strong)
            logger.info("Video demo prompt sent after 10 seconds (simulated high fatigue)")
        }

        // Keep production evaluation from immediately replacing the staged prompt.
        return true
    }
    #endif

    private func evaluateAutomaticPrompt(mode: Mode) -> Prompt? {
        guard measurement.canEvaluateAutomaticNotifications,
              let fatigueLevel = measurement.fatigueLevel else { return nil }
        let isIdle = measurement.secondsSinceLastInput >= idleThresholdSeconds
        if !isIdle && !measurement.hasDetectedInputSinceStart { return nil }

        switch (isIdle, fatigueLevel, mode) {
        case (_, "低", _):
            return nil
        case (false, "中", .clear), (false, "高", .balanced), (false, "高", .clear):
            return .subtle
        case (false, _, _):
            return nil
        case (true, "中", .gentle):
            return nil
        case (true, "中", .balanced):
            return .subtle
        case (true, "中", .clear), (true, "高", _):
            return .strong
        default:
            return nil
        }
    }

    private func isInBreakCooldown(at now: Date, mode: Mode) -> Bool {
        guard let duration = measurement.lastBreakDuration, duration >= 20 else { return false }
        let elapsed = TimeInterval(max(0, measurement.secondsSinceMicroBreak))
        if duration < 10 * 60 { return elapsed < 20 * 60 }
        guard elapsed < 60 * 60 else { return false }
        if elapsed < 20 * 60 { return true }
        guard mode == .clear, elapsed >= 30 * 60 else { return true }
        return !didFatigueRiseBy20DuringExceptionWindow(at: now)
    }

    private func didFatigueRiseBy20DuringExceptionWindow(at now: Date) -> Bool {
        guard measurement.lastBreakDuration != nil else { return false }
        let resumeAt = now.addingTimeInterval(-TimeInterval(max(0, measurement.secondsSinceMicroBreak)))
        let windowStart = resumeAt.addingTimeInterval(20 * 60)
        let windowEnd = resumeAt.addingTimeInterval(30 * 60)
        guard now >= windowEnd,
              let baseline = nearestFatigueSample(to: windowStart),
              let endpoint = nearestFatigueSample(to: windowEnd) else { return false }
        return endpoint.score - baseline.score >= 20
    }

    private func appendFatigueSample(_ score: Double?, at now: Date) {
        fatigueSamples.removeAll { now.timeIntervalSince($0.at) > 65 * 60 }
        guard let score, score.isFinite else { return }
        if let last = fatigueSamples.last, last.at == now { return }
        fatigueSamples.append(FatigueSample(at: now, score: score))
    }

    private func nearestFatigueSample(to target: Date) -> FatigueSample? {
        fatigueSamples
            .filter { abs($0.at.timeIntervalSince(target)) <= 5 }
            .min { abs($0.at.timeIntervalSince(target)) < abs($1.at.timeIntervalSince(target)) }
    }

    private var fatigueDelta60s: Double? {
        guard let latest = fatigueSamples.last,
              let earlier = fatigueSamples.last(where: {
                  let age = latest.at.timeIntervalSince($0.at)
                  return age >= 55 && age <= 65
              }) else { return nil }
        return latest.score - earlier.score
    }

    private func show(_ prompt: Prompt) {
        let level: RestAlertLevel
        if snoozeCount >= snoozesBeforeUrgentLevel {
            level = .urgent
        } else {
            level = prompt == .subtle ? .gentle : .concerned
        }

        overlay.showPersistent(
            level,
            prompt: prompt.rawValue,
            canStartBreak: measurement.canEvaluateAutomaticNotifications,
            onRest: { [weak self] in self?.restFromPrompt() },
            onSnooze: { [weak self] reason in self?.snoozeFromPrompt(reason) },
            onNoResponse: { [weak self] in self?.noResponseToPrompt() }
        )
        ownsOverlay = true
    }

    private func restFromPrompt() {
        recordOutcome(.init(kind: .breakStarted, occurredAt: .now))
        clearActivePrompt()
        pendingPrompt = nil
        snoozeCount = 0
        snoozeUntil = nil
        overlay.dismiss()
        measurement.takeBreak()
    }

    private func snoozeFromPrompt(_ reason: SnoozeReason) {
        recordOutcome(.init(kind: .snoozed, occurredAt: .now, snoozeReason: reason))
        clearActivePrompt()
        pendingPrompt = nil
        snoozeCount += 1
        snoozeUntil = .now.addingTimeInterval(snoozeDuration)
        overlay.dismiss()
    }

    private func noResponseToPrompt() {
        recordOutcome(.init(kind: .noResponse, occurredAt: .now))
        clearActivePrompt()
        pendingPrompt = nil
        suppressingTimedOutPrompt = true
        overlay.dismiss()
    }

    private func clearActivePrompt() {
        activePrompt = nil
        activeNotificationRecordID = nil
        if ownsOverlay {
            overlay.dismiss()
            ownsOverlay = false
        }
    }

    private func createNotificationRecord(for prompt: Prompt, mode: Mode) -> UUID? {
        guard settings.isEnabled else { return nil }
        let id = UUID()
        let record = NotificationEventRecord(
            id: id,
            sessionID: measurement.currentSessionID,
            shownAt: .now,
            timeZoneIdentifier: TimeZone.current.identifier,
            mode: mode.rawValue,
            notificationType: prompt.storageCode,
            context: NotificationEventContext(
                fatigueScore: measurement.fatigueScore,
                fatigueDelta60s: fatigueDelta60s,
                continuousWorkSeconds: max(0, measurement.continuousWorkSecondsSinceLongBreak),
                secondsSinceLastInput: max(0, measurement.secondsSinceLastInput),
                secondsSinceLastNotification: nil,
                secondsSinceLastSnooze: nil,
                secondsSinceLastBreak: max(0, measurement.secondsSinceMicroBreak),
                snoozesThisEpisode: snoozeCount
            ),
            outcome: nil,
            feedback: nil
        )
        Task { @MainActor [weak self] in
            guard let self, self.settings.isEnabled else { return }
            do {
                try await NotificationEventStore.shared.append(record)
            } catch {
                self.logger.error("Could not save notification event: \(error.localizedDescription, privacy: .private)")
            }
        }
        return id
    }

    private func recordOutcome(_ outcome: NotificationEventOutcome) {
        guard settings.isEnabled, let id = activeNotificationRecordID else { return }
        Task { @MainActor [weak self] in
            guard let self, self.settings.isEnabled else { return }
            do {
                try await NotificationEventStore.shared.recordOutcome(outcome, for: id)
            } catch {
                self.logger.error("Could not save notification outcome: \(error.localizedDescription, privacy: .private)")
            }
        }
    }
}
#endif
