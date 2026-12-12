// Macの計測、休憩、保存を管理する。画面を閉じてもアプリが動いている間は計測を続ける。
#if os(macOS)
import AppKit
import AVFoundation
import Combine
import Foundation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore

@MainActor
final class MeasurementController: ObservableObject {
    @Published private(set) var capture: CameraCapture?
    @Published private(set) var eyeDetection: MediaPipeBlinkResult?
    @Published private(set) var proximity = ProximityDetector()
    @Published private(set) var faceDistanceCm: Double?
    @Published private(set) var frameCount = 0
    @Published private(set) var blinkCount = 0
    @Published private(set) var fatigueScore: Double?
    @Published private(set) var recoverySummary: DailyRecoverySummary?
    @Published private(set) var todayCumulativeWorkSeconds = 0
    @Published private(set) var continuousWorkSecondsSinceLongBreak = 0
    @Published private(set) var secondsSinceMicroBreak = 0
    @Published private(set) var secondsSinceLastInput = 0
    @Published private(set) var restNotificationCooldown: RestNotificationCooldown?
    @Published private(set) var hasDetectedInputSinceStart = false
    @Published private(set) var latestRecord: MeasurementSession?
    @Published private(set) var storageError: String?
    @Published private(set) var syncStatus: String?
    @Published private(set) var status = "停止中"
    @Published private(set) var isChanging = false

    private let mediaPipe = MediaPipeService()
    private var session: MeasurementSession?
    private var runID: UUID?
    private var runBlinkCount = 0
    private var blinkTimestamps: [Date] = []
    private var faceDistanceEstimator = FaceDistanceEstimator()
    private var lastProximitySampleTime: TimeInterval?
    private let proximitySampleInterval: TimeInterval = 5
    private var isTracking = false
    private var lastEyeResultAt: Date?
    private var inputActivityTracker = InputActivityTracker()
    private var inputActivityTask: Task<Void, Never>?
    private var workStartedAt: ContinuousClock.Instant?
    private var previousWorkDuration: Duration = .zero
    private var workSegmentStartedAt: Date?
    private var activeBreak: (startedAt: Date, startedFromMac: Bool)?
    private var dailyWorkDayKey: String?
    private var dailyWorkCompletedSeconds = 0
    private var continuousWorkCompletedSeconds = 0
    private var lastQualifyingBreakEndedAt: Date?
    private var checkpoint: Task<Void, Never>?
    private var fatigueEvaluationTask: Task<Void, Never>?
#if DEBUG
    private var recoveryDemoTask: Task<Void, Never>?
#endif
    private let eyeStrainEvaluator = EyeStrainEvaluator(isDemoMode: false)
    private var recoveryTracker = EyeStrainRecoveryTracker(isDemoMode: false)
    private let store = MeasurementStore()
    private var watchAuthListener: AuthStateDidChangeListenerHandle?
    private var watchCommandListener: ListenerRegistration?

    var hasSession: Bool { session != nil }
    var currentSessionID: UUID? { session?.id }
    var isOnBreak: Bool { hasSession && workStartedAt == nil }
    var canEvaluateAutomaticNotifications: Bool {
        hasSession && workStartedAt != nil
    }
    var workSeconds: Int {
        let duration = workStartedAt.map { $0.duration(to: .now) } ?? previousWorkDuration
        return Int(duration.components.seconds)
    }
    var fatigueLevel: String? { measuredFatigueLevel?.rawValue }

    private var measuredFatigueLevel: WatchFatigueLevel? {
        guard let fatigueScore else { return nil }
        if fatigueScore >= 60 { return .high }
        if fatigueScore >= 30 { return .medium }
        return .low
    }
    var fatigueSummary: String {
        guard let fatigueScore else { return "疲労度：計算中" }
        let displayedScore = floor(fatigueScore * 10) / 10
        return String(format: "疲労度：%.1f / 100（%@）", displayedScore, fatigueLevel ?? "--")
    }
    var blinksInLastMinute: Int {
        let cutoff = Date.now.addingTimeInterval(-60)
        return blinkTimestamps.count { $0 >= cutoff }
    }
    var secondsSinceLastBlink: Int? {
        guard let lastBlink = blinkTimestamps.last else { return nil }
        return max(0, Int(Date.now.timeIntervalSince(lastBlink)))
    }
    var latestBreakSummary: String? {
        guard let events = (session ?? latestRecord)?.events else { return nil }
        var breakStartedAt: Date?
        var latestSummary: String?

        for event in events {
            switch event.kind {
            case .breakStarted:
                breakStartedAt = event.occurredAt
            case .breakEnded:
                guard let start = breakStartedAt else { continue }
                let duration = max(0, event.occurredAt.timeIntervalSince(start))
                let category: String
                if duration < 20 {
                    category = "判定対象外"
                } else if duration < 10 * 60 {
                    category = "小休憩"
                } else {
                    category = "長休憩"
                }

                latestSummary = "休憩時間：\(Self.formatBreakDuration(duration))、判定：\(category)"
                breakStartedAt = nil
            default:
                break
            }
        }
        return latestSummary
    }

    private static func formatBreakDuration(_ duration: TimeInterval) -> String {
        let totalSeconds = max(0, Int(duration))
        guard totalSeconds >= 60 else { return "\(totalSeconds)秒" }
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return seconds == 0 ? "\(minutes)分" : "\(minutes)分\(seconds)秒"
    }

    private func prepareForNewSession(at now: Date, timeZoneID: String) async {
        restNotificationCooldown = nil
        let timeZone = TimeZone(identifier: timeZoneID) ?? .current
        let todayKey = Self.dayKey(for: now, in: timeZone)
        dailyWorkDayKey = todayKey

        let previous: MeasurementSession?
        do {
            previous = try await store.latest()
        } catch {
            previous = nil
            storageError = "前回の累計作業時間を読み込めませんでした：\(error.localizedDescription)"
        }

        let previousBelongsToToday = previous?.dailyCumulativeWorkDayKey == todayKey
            && previous?.timeZoneID == timeZoneID
        if let previous, previousBelongsToToday {
            // 新方式のJSONだけを引き継ぐ。旧形式の記録は今回の累計に含めない。
            dailyWorkCompletedSeconds = max(0, previous.dailyCumulativeWorkSeconds ?? 0)
        } else {
            dailyWorkCompletedSeconds = 0
        }

        let previousActivityAt = previous?.endedAt
            ?? previous?.events.last?.occurredAt
            ?? previous?.startedAt
        let gap = previousActivityAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        if let previousSeconds = previous?.continuousWorkSecondsSinceLongBreak {
            continuousWorkCompletedSeconds = gap >= 10 * 60 ? 0 : max(0, previousSeconds)
        } else {
            continuousWorkCompletedSeconds = 0
        }

        if let previous, gap < 20, let previousBreakEnd = previous.lastQualifyingBreakEndedAt {
            lastQualifyingBreakEndedAt = previousBreakEnd
        } else {
            // 前回セッションとの間に20秒以上の停止があれば、新しい休止として扱う。
            lastQualifyingBreakEndedAt = now
        }

        workSegmentStartedAt = nil
        activeBreak = nil
        refreshTimeDisplays(at: now)
    }

    private static func dayKey(for date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func currentTimeZone() -> TimeZone {
        TimeZone(identifier: session?.timeZoneID ?? TimeZone.current.identifier) ?? .current
    }

    private func refreshDailyBoundary(at now: Date) {
        let key = Self.dayKey(for: now, in: currentTimeZone())
        guard dailyWorkDayKey != key else { return }
        dailyWorkDayKey = key
        dailyWorkCompletedSeconds = 0
    }

    private func activeWorkSecondsToday(at now: Date) -> Int {
        guard let workSegmentStartedAt else { return 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = currentTimeZone()
        let dayStart = calendar.startOfDay(for: now)
        let countedStart = max(workSegmentStartedAt, dayStart)
        return max(0, Int(now.timeIntervalSince(countedStart)))
    }

    private func activeWorkSecondsSinceLongBreak(at now: Date) -> Int {
        guard let workSegmentStartedAt else { return 0 }
        return max(0, Int(now.timeIntervalSince(workSegmentStartedAt)))
    }

    private func refreshTimeDisplays(at now: Date) {
        refreshDailyBoundary(at: now)
        todayCumulativeWorkSeconds = max(0, dailyWorkCompletedSeconds + activeWorkSecondsToday(at: now))
        continuousWorkSecondsSinceLongBreak = max(
            0,
            continuousWorkCompletedSeconds + activeWorkSecondsSinceLongBreak(at: now)
        )
        let microBreakAnchor = lastQualifyingBreakEndedAt ?? session?.startedAt ?? now
        secondsSinceMicroBreak = max(0, Int(now.timeIntervalSince(microBreakAnchor)))
        saveTimeSnapshot()
    }

    private func saveTimeSnapshot() {
        guard var currentSession = session else { return }
        currentSession.dailyCumulativeWorkDayKey = dailyWorkDayKey
        currentSession.dailyCumulativeWorkSeconds = todayCumulativeWorkSeconds
        currentSession.continuousWorkSecondsSinceLongBreak = continuousWorkSecondsSinceLongBreak
        currentSession.lastQualifyingBreakEndedAt = lastQualifyingBreakEndedAt
        session = currentSession
    }

    private func completeCurrentWorkSegment(at now: Date) {
        refreshDailyBoundary(at: now)
        guard let start = workSegmentStartedAt else { return }
        dailyWorkCompletedSeconds += activeWorkSecondsToday(at: now)
        continuousWorkCompletedSeconds += max(0, Int(now.timeIntervalSince(start)))
        workSegmentStartedAt = nil
        previousWorkDuration = workStartedAt?.duration(to: .now) ?? previousWorkDuration
        refreshTimeDisplays(at: now)
    }

    private func completeBreak(at now: Date, resumingWork: Bool) {
        guard let activeBreak else { return }
        let duration = max(0, now.timeIntervalSince(activeBreak.startedAt))
        restNotificationCooldown = resumingWork
            ? RestNotificationCooldown(breakDuration: duration, resumedAt: now, startedFromMac: activeBreak.startedFromMac)
            : nil
        session?.events.append(.init(occurredAt: now, kind: .breakEnded))
        if duration >= 20 {
            lastQualifyingBreakEndedAt = now
        }
        if duration >= 10 * 60 {
            continuousWorkCompletedSeconds = 0
        }
        self.activeBreak = nil
    }

    private func updateFatigue(at now: Date) {
        refreshTimeDisplays(at: now)
        let hasValidFaceTracking = isTracking
            && lastEyeResultAt.map { now.timeIntervalSince($0) >= 0 && now.timeIntervalSince($0) <= 3 } == true
        let secondsSinceBlink = secondsSinceLastBlink
        let blinkDataIsValid = hasValidFaceTracking && secondsSinceBlink != nil
        let distanceIsValid = hasValidFaceTracking
            && faceDistanceCm.map { $0.isFinite && $0 > 0 } == true
        let input = EyeMetricsInput(
            timestamp: now,
            isWorking: canEvaluateAutomaticNotifications,
            blinkRatePerMin: blinkDataIsValid ? Double(blinksInLastMinute) : nil,
            secondsSinceLastBlink: secondsSinceBlink.map { Double($0) },
            blinkConfidence: blinkDataIsValid ? 1 : 0,
            distanceCm: distanceIsValid ? faceDistanceCm : nil,
            distanceConfidence: distanceIsValid ? 1 : 0,
            continuousWorkMinutes: Double(continuousWorkSecondsSinceLongBreak) / 60,
            minutesSinceMicroBreak: Double(secondsSinceMicroBreak) / 60,
            totalWorkMinutes: Double(todayCumulativeWorkSeconds) / 60
        )
        fatigueScore = eyeStrainEvaluator.evaluate(input: input)
        WatchFatigueSync.shared.update(hasSession ? measuredFatigueLevel : nil)
        _ = recoveryTracker.update(input: input)
        recoverySummary = recoveryTracker.currentSummary()
        saveTimeSnapshot()
    }

    private func startFatigueEvaluation() {
        fatigueEvaluationTask?.cancel()
        fatigueEvaluationTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(1))
                } catch {
                    return
                }
                guard let self, self.hasSession else { return }
                self.updateFatigue(at: Date())
            }
        }
    }

    private func stopFatigueEvaluation() {
        fatigueEvaluationTask?.cancel()
        fatigueEvaluationTask = nil
    }

#if DEBUG
    func playRecoveryBenefitDemo() {
        recoveryDemoTask?.cancel()
        recoveryDemoTask = Task { @MainActor [weak self] in
            let start = Calendar.current.startOfDay(for: Date())
            let noBreakScores: [Double] = [12, 17, 23, 30, 38, 47, 56, 65, 73, 80, 86, 91]
            let actualScores: [Double] = [12, 17, 23, 30, 37, 43, 39, 35, 38, 42, 46, 50]

            for count in 1...noBreakScores.count {
                guard !Task.isCancelled else { return }
                let points = (0..<count).map { index in
                    ComparisonDataPoint(
                        timestamp: start.addingTimeInterval(Double(index) * 15 * 60),
                        actualScore: actualScores[index],
                        noBreakScore: noBreakScores[index]
                    )
                }
                let totalActual = points.reduce(0) { $0 + $1.actualScore }
                let totalNoBreak = points.reduce(0) { $0 + $1.noBreakScore }
                let reduction = totalNoBreak > 0
                    ? max(0, (totalNoBreak - totalActual) / totalNoBreak * 100)
                    : 0
                self?.recoverySummary = DailyRecoverySummary(
                    dayStart: start,
                    reductionPercentage: reduction,
                    history: points
                )
                try? await Task.sleep(for: .milliseconds(380))
            }
        }
    }
#endif

    func loadLatest() async {
        do {
            let record = try await store.latest()
            if latestRecord == nil { latestRecord = record }
        } catch {
            storageError = "記録を読み込めませんでした：\(error.localizedDescription)"
        }
    }

    func start() {
        _ = beginSession()
    }

    func listenForWatchWorkCommands() {
        guard watchAuthListener == nil, FirebaseApp.app() != nil else { return }
        watchAuthListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            Task { @MainActor [weak self] in self?.observeWatchWorkCommands(for: uid) }
        }
    }

    private func observeWatchWorkCommands(for uid: String?) {
        watchCommandListener?.remove()
        watchCommandListener = nil
        guard let uid else { return }
        watchCommandListener = Firestore.firestore().collection("users").document(uid)
            .collection("watchWorkRequests").whereField("state", isEqualTo: "requested")
            .addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, _ in
                guard let snapshot, !snapshot.metadata.isFromCache else { return }
                for document in snapshot.documents {
                    guard let deadline = (document.data()["expiresAt"] as? Timestamp)?.dateValue(),
                          deadline > .now,
                          let rawAction = document.data()["action"] as? String,
                          let action = WatchWorkCommand(rawValue: rawAction) else { continue }
                    let expectedSessionID = (document.data()["expectedSessionID"] as? String).flatMap(UUID.init(uuidString:))
                    let shownAt = (document.data()["promptShownAt"] as? Timestamp)?.dateValue()
                    Task { @MainActor [weak self] in
                        await self?.handleWatchWorkCommand(
                            action, request: document.reference, uid: uid, deadline: deadline,
                            expectedSessionID: expectedSessionID, promptShownAt: shownAt
                        )
                    }
                }
            }
    }

    private func handleWatchWorkCommand(
        _ action: WatchWorkCommand, request: DocumentReference, uid: String, deadline: Date,
        expectedSessionID: UUID?, promptShownAt: Date?
    ) async {
        guard Auth.auth().currentUser?.uid == uid, deadline > .now else { return }
        do {
            let claim = try await Firestore.firestore().runTransaction { transaction, errorPointer in
                do {
                    let current = try transaction.getDocument(request)
                    guard current.data()?["state"] as? String == "requested", deadline > .now else { return false }
                    transaction.updateData(["state": "processing"], forDocument: request)
                    return true
                } catch let error as NSError {
                    errorPointer?.pointee = error
                    return nil
                }
            }
            guard claim as? Bool == true, Auth.auth().currentUser?.uid == uid else { return }
            let result: WatchWorkReply
            if let expectedSessionID,
               currentSessionID != expectedSessionID ||
                   (promptShownAt.map { (workSegmentStartedAt ?? .distantPast) > $0 } ?? false) {
                result = .failure("この休憩通知は現在の作業には使えません。")
            } else if deadline > .now {
                result = await applyWatchWorkCommand(action, deadline: deadline)
            } else {
                result = .failure("操作の有効期限が切れました。")
            }
            let payload = try JSONEncoder().encode(result).base64EncodedString()
            try await request.updateData(["state": "finished", "reply": payload])
        } catch {
            // The iPhone reports a timeout if it cannot read a reply.
        }
    }

    private func applyWatchWorkCommand(_ action: WatchWorkCommand, deadline: Date) async -> WatchWorkReply {
        guard !isChanging else { return .failure("Macで別の操作を処理中です。") }
        switch action {
        case .start:
            if !hasSession, await startFromWatch() == nil {
                return .failure("Macで計測を開始できませんでした。カメラの許可を確認してください。")
            }
        case .pause:
            takeBreak(startedFromMac: false)
        case .resume:
            if isOnBreak {
                guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
                      await startCapture().value != nil else {
                    return .failure("Macで計測を再開できませんでした。")
                }
            }
        case .stop:
            stop()
        }

        while isChanging {
            guard Date.now < deadline.addingTimeInterval(3) else {
                return .failure("Macの操作がまだ完了していません。")
            }
            try? await Task.sleep(for: .milliseconds(50))
        }

        guard let session else {
            return WatchWorkReply(phase: .idle, startedAt: nil, completedSeconds: 0, error: nil)
        }
        var completedSeconds: TimeInterval = 0
        var segmentStart = session.startedAt
        for event in session.events {
            if event.kind == .breakStarted {
                completedSeconds += max(0, event.occurredAt.timeIntervalSince(segmentStart))
            } else if event.kind == .breakEnded {
                segmentStart = event.occurredAt
            }
        }
        return WatchWorkReply(
            phase: isOnBreak ? .resting : .working,
            startedAt: workSegmentStartedAt,
            completedSeconds: completedSeconds,
            error: nil
        )
    }

    func startFromWatch() async -> Date? {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              let startTask = beginSession() else { return nil }
        return await startTask.value
    }

    private func beginSession() -> Task<Date?, Never>? {
        guard !hasSession, !isChanging else { return nil }
        blinkCount = 0
        blinkTimestamps.removeAll()
        lastProximitySampleTime = nil
        frameCount = 0
        previousWorkDuration = .zero
        return startCapture()
    }

    func prepareMeasurementEngine() async {
        // The usual Start action retries and reports an error if preparation fails.
        _ = try? await mediaPipe.start()
    }

    func recalibrateProximity() {
        proximity = ProximityDetector()
    }

    func resume() {
        guard isOnBreak, !isChanging else { return }
        startCapture()
    }

    func takeBreak() {
        takeBreak(startedFromMac: true)
    }

    private func takeBreak(startedFromMac: Bool) {
        guard let start = workStartedAt, !isChanging else { return }
        let now = Date()
        previousWorkDuration = start.duration(to: .now)
        completeCurrentWorkSegment(at: now)
        workStartedAt = nil
        activeBreak = (startedAt: now, startedFromMac: startedFromMac)
        session?.events.append(.init(occurredAt: now, kind: .breakStarted))
        updateFatigue(at: now)
        finishCapture(endingSession: false)
    }

    func stop() {
        guard hasSession, !isChanging else { return }
        let now = Date()
        if let workStartedAt {
            previousWorkDuration = workStartedAt.duration(to: .now)
            updateFatigue(at: now)
            completeCurrentWorkSegment(at: now)
        } else {
            completeBreak(at: now, resumingWork: false)
        }
        workStartedAt = nil
        session?.endedAt = now
        refreshTimeDisplays(at: now)
        stopFatigueEvaluation()
        WatchFatigueSync.shared.update(nil)
        finishCapture(endingSession: true)
    }

    private func authorizeCamera() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            return true
        case .notDetermined:
            // メニューバーから開始したときも、許可ダイアログを前面で確認できるようにする。
            NSApp.activate()
            return await AVCaptureDevice.requestAccess(for: .video)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    @discardableResult
    private func startCapture() -> Task<Date?, Never> {
        isChanging = true
        status = "カメラの許可を確認中"
        return Task {
            defer { isChanging = false }
            guard await authorizeCamera() else {
                status = "システム設定でカメラを許可してください"
                return nil
            }

            // 再開時は新しい解析器を使い、休憩前後を1回の瞬きとして扱わない。
            status = "計測エンジンを起動中"
            let endpoint: URL
            do {
                endpoint = try await mediaPipe.start()
            } catch {
                status = error.localizedDescription
                return nil
            }
            let detector = MediaPipeBlinkDetector(url: endpoint)
            let id = detector.id
            let priorFrames = frameCount
            let camera = CameraCapture(
                onFrameCount: { [weak self] count in
                    Task { @MainActor in
                        guard self?.runID == id else { return }
                        self?.frameCount = priorFrames + count
                    }
                },
                onFrame: { [weak self] frame in
                    let receivedAt = Date()
                    detector.submit(frame) { [weak self] result in
                        Task { @MainActor in
                            guard self?.runID == id else { return }
                            self?.recordResult(result, at: receivedAt)
                        }
                    }
                },
                onFaceWidth: { [weak self] width, time in
                    Task { @MainActor [weak self] in
                        guard let self, self.runID == id else { return }
                        self.recordProximity(faceWidth: width, at: time)
                    }
                }
            )
            status = "カメラを起動中"
            guard await camera.start() else {
                status = "カメラを開始できませんでした"
                return nil
            }

            let now = Date()
            if hasSession {
                completeBreak(at: now, resumingWork: true)
            } else {
                await prepareForNewSession(at: now, timeZoneID: TimeZone.current.identifier)
                // 停止中の時間も休憩として評価器へ反映してから、新しい作業を始める。
                updateFatigue(at: now)
                session = MeasurementSession(id: id, startedAt: now, timeZoneID: TimeZone.current.identifier)
            }
            recalibrateProximity()
            faceDistanceEstimator.reset()
            faceDistanceCm = nil
            runBlinkCount = 0
            isTracking = false
            lastEyeResultAt = nil
            eyeDetection = nil
            runID = id
            capture = camera
            workStartedAt = .now
            workSegmentStartedAt = now
            startInputActivityTracking()
            status = "計測中"
            refreshTimeDisplays(at: now)
            updateFatigue(at: now)
            startFatigueEvaluation()
            startCheckpointing()
            return now
        }
    }

    private func finishCapture(endingSession: Bool) {
        stopInputActivityTracking()
        isChanging = true
        status = endingSession ? "保存中" : "休憩中"
        let camera = capture
        let pendingCheckpoint = checkpoint
        let record = session
        let sessionBlinkCount = blinkCount
        capture = nil
        runID = nil
        eyeDetection = nil
        checkpoint = nil
        pendingCheckpoint?.cancel()

        Task {
            await camera?.stop()
            // 保存中の途中記録が、休憩または終了を含む記録を上書きしないようにする。
            await pendingCheckpoint?.value
            if let record, await save(record) {
                latestRecord = record
                if endingSession {
                    Task { await upload(record, blinkCount: sessionBlinkCount) }
                }
            }
            if endingSession {
                session = nil
                status = "停止中"
            }
            isChanging = false
        }
    }

    private func startInputActivityTracking() {
        stopInputActivityTracking()
        inputActivityTracker.start()
        secondsSinceLastInput = 0
        hasDetectedInputSinceStart = false
        inputActivityTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let seconds = self.inputActivityTracker.secondsSinceLastInput()
                if self.secondsSinceLastInput != seconds {
                    self.secondsSinceLastInput = seconds
                }
                self.hasDetectedInputSinceStart = self.inputActivityTracker.hasDetectedInputSinceStart
                do {
                    try await Task.sleep(for: .milliseconds(200))
                } catch {
                    return
                }
            }
        }
    }

    private func stopInputActivityTracking() {
        inputActivityTask?.cancel()
        inputActivityTask = nil
        inputActivityTracker = InputActivityTracker()
        secondsSinceLastInput = 0
        hasDetectedInputSinceStart = false
    }

    private func recordProximity(faceWidth: Double?, at time: TimeInterval) {
        proximity.update(faceWidth: faceWidth, at: time)
        guard let ratio = proximity.ratio, ratio.isFinite, ratio > 0 else { return }
        if let lastProximitySampleTime, time - lastProximitySampleTime < proximitySampleInterval {
            return
        }

        lastProximitySampleTime = time
        session?.events.append(.init(
            occurredAt: .now,
            kind: .proximitySample,
            proximityRatio: ratio,
            proximityDistanceCm: faceDistanceCm
        ))
    }

    private func recordResult(_ result: MediaPipeBlinkResult?, at time: Date) {
        eyeDetection = result
        lastEyeResultAt = time
        faceDistanceCm = faceDistanceEstimator.update(
            irisDiameterPixels: result?.irisDiameterPixels,
            imageWidth: result?.imageWidth
        )
        let tracking = result?.contours.count == 2
        if tracking != isTracking {
            session?.events.append(.init(occurredAt: time, kind: tracking ? .trackingRestored : .trackingLost))
            isTracking = tracking
        }

        if let count = result?.count, count > runBlinkCount {
            let newlyDetectedBlinks = count - runBlinkCount
            blinkCount += newlyDetectedBlinks
            runBlinkCount = count
            blinkTimestamps.append(contentsOf: repeatElement(time, count: newlyDetectedBlinks))
            let cutoff = time.addingTimeInterval(-60)
            blinkTimestamps.removeAll { $0 < cutoff }
            // 応答が欠けた場合、時刻が特定できる最新の瞬きだけを記録する。
            session?.events.append(.init(occurredAt: time, kind: .blink))
        }
    }

    private func startCheckpointing() {
        checkpoint = Task { [weak self] in
            while !Task.isCancelled, let record = self?.session {
                _ = await self?.save(record)
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
            }
        }
    }

    private func upload(_ record: MeasurementSession, blinkCount: Int) async {
        guard let endedAt = record.endedAt else { return }
        guard FirebaseApp.app() != nil, let user = Auth.auth().currentUser else {
            syncStatus = "Macに保存済み。同期するにはログインしてください。"
            return
        }

        var workStart: Date? = record.startedAt
        var totalWorkSeconds: TimeInterval = 0
        var longestWorkSeconds: TimeInterval = 0
        var workIntervalCount = 0
        var proximitySampleCount = 0
        var averageProximityRatio = 0.0
        var maxProximityRatio = 0.0
        var proximityDistanceSampleCount = 0
        var averageProximityDistanceCm = 0.0
        var maxProximityDistanceCm = 0.0
        for event in record.events {
            switch event.kind {
            case .proximitySample:
                if let ratio = event.proximityRatio, ratio.isFinite, ratio > 0 {
                    proximitySampleCount += 1
                    averageProximityRatio += (ratio - averageProximityRatio) / Double(proximitySampleCount)
                    maxProximityRatio = max(maxProximityRatio, ratio)
                }
                if let distanceCm = event.proximityDistanceCm, distanceCm.isFinite, distanceCm > 0 {
                    proximityDistanceSampleCount += 1
                    averageProximityDistanceCm += (distanceCm - averageProximityDistanceCm)
                        / Double(proximityDistanceSampleCount)
                    maxProximityDistanceCm = max(maxProximityDistanceCm, distanceCm)
                }
            case .breakStarted:
                if let start = workStart {
                    let duration = max(0, event.occurredAt.timeIntervalSince(start))
                    if duration > 0 { workIntervalCount += 1 }
                    totalWorkSeconds += duration
                    longestWorkSeconds = max(longestWorkSeconds, duration)
                    workStart = nil
                }
            case .breakEnded:
                workStart = event.occurredAt
            default:
                break
            }
        }
        if let start = workStart {
            let duration = max(0, endedAt.timeIntervalSince(start))
            if duration > 0 { workIntervalCount += 1 }
            totalWorkSeconds += duration
            longestWorkSeconds = max(longestWorkSeconds, duration)
        }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: record.timeZoneID) ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        let sessionID = record.id.uuidString
        let reference = Firestore.firestore()
            .collection("users").document(user.uid)
            .collection("sessionSummaries").document(sessionID)

        var summary: [String: Any] = [
            "sessionId": sessionID,
            "startedAt": Timestamp(date: record.startedAt),
            "endedAt": Timestamp(date: endedAt),
            "timeZoneID": record.timeZoneID,
            "dayKey": formatter.string(from: record.startedAt),
            "blinkCount": blinkCount,
            "totalWorkSeconds": Int(totalWorkSeconds),
            "workIntervalCount": workIntervalCount,
            "longestContinuousWorkSeconds": Int(longestWorkSeconds),
            "schemaVersion": 1,
            "isTest": false,
        ]
                // iPhoneの日レポートはこの15分集計を使う。顔の近さと作業区間数はセッション単位。
        summary["buckets"] = BlinkTimeBucket.collect(from: record, through: endedAt).map { bucket in
            [
                "startedAt": Timestamp(date: bucket.startedAt),
                "blinkCount": bucket.blinkCount,
                "measuredSeconds": bucket.measuredSeconds,
            ] as [String: Any]
        }
        if proximitySampleCount > 0 || proximityDistanceSampleCount > 0 {
            var proximitySummary: [String: Any] = [:]
            if proximitySampleCount > 0 {
                proximitySummary["sampleCount"] = proximitySampleCount
                proximitySummary["averageRatio"] = averageProximityRatio
                proximitySummary["maxRatio"] = maxProximityRatio
            }
            if proximityDistanceSampleCount > 0 {
                proximitySummary["distanceSampleCount"] = proximityDistanceSampleCount
                proximitySummary["averageDistanceCm"] = averageProximityDistanceCm
                proximitySummary["maxDistanceCm"] = maxProximityDistanceCm
            }
            summary["proximity"] = proximitySummary
        }

        syncStatus = "Macに保存済み。Firestoreに送信中…"
        do {
            try await reference.setData(summary)
            if latestRecord?.id == record.id {
                syncStatus = "Firestoreに保存しました。"
            }
        } catch {
            if latestRecord?.id == record.id {
                syncStatus = "Macに保存済み。Firestoreへの送信に失敗しました：\(error.localizedDescription)"
            }
        }
    }

    private func save(_ record: MeasurementSession) async -> Bool {
        do {
            try await store.save(record)
            storageError = nil
            return true
        } catch {
            storageError = "記録を保存できませんでした：\(error.localizedDescription)"
            return false
        }
    }
}
#endif
