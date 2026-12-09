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
    @Published private(set) var secondsSinceLastInput = 0
    @Published private(set) var hasDetectedInputSinceStart = false
    @Published private(set) var latestRecord: MeasurementSession?
    @Published private(set) var storageError: String?
    @Published private(set) var syncStatus: String?
    @Published private(set) var status = "停止中"
    @Published private(set) var isChanging = false

    private var session: MeasurementSession?
    private var runID: UUID?
    private var runBlinkCount = 0
    private var blinkTimestamps: [Date] = []
    private var faceDistanceEstimator = FaceDistanceEstimator()
    private var lastProximitySampleTime: TimeInterval?
    private let proximitySampleInterval: TimeInterval = 5
    private var isTracking = false
    private var inputActivityTracker = InputActivityTracker()
    private var inputActivityTask: Task<Void, Never>?
    private var workStartedAt: ContinuousClock.Instant?
    private var previousWorkDuration: Duration = .zero
    private var checkpoint: Task<Void, Never>?
    private let store = MeasurementStore()

    var hasSession: Bool { session != nil }
    var isOnBreak: Bool { hasSession && workStartedAt == nil }
    var canEvaluateAutomaticNotifications: Bool {
        hasSession && workStartedAt != nil
    }
    var workSeconds: Int {
        let duration = workStartedAt.map { $0.duration(to: .now) } ?? previousWorkDuration
        return Int(duration.components.seconds)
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

    func loadLatest() async {
        do {
            let record = try await store.latest()
            if latestRecord == nil { latestRecord = record }
        } catch {
            storageError = "記録を読み込めませんでした：\(error.localizedDescription)"
        }
    }

    func start() {
        guard !hasSession, !isChanging else { return }
        blinkCount = 0
        blinkTimestamps.removeAll()
        lastProximitySampleTime = nil
        frameCount = 0
        previousWorkDuration = .zero
        startCapture()
    }

    func recalibrateProximity() {
        proximity = ProximityDetector()
    }

    func resume() {
        guard isOnBreak, !isChanging else { return }
        startCapture()
    }

    func takeBreak() {
        guard let start = workStartedAt, !isChanging else { return }
        previousWorkDuration = start.duration(to: .now)
        workStartedAt = nil
        session?.events.append(.init(occurredAt: .now, kind: .breakStarted))
        finishCapture(endingSession: false)
    }

    func stop() {
        guard hasSession, !isChanging else { return }
        let now = Date()
        if let workStartedAt {
            previousWorkDuration = workStartedAt.duration(to: .now)
        } else {
            session?.events.append(.init(occurredAt: now, kind: .breakEnded))
        }
        workStartedAt = nil
        session?.endedAt = now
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

    private func startCapture() {
        isChanging = true
        status = "カメラの許可を確認中"
        Task {
            defer { isChanging = false }
            guard await authorizeCamera() else {
                status = "システム設定でカメラを許可してください"
                return
            }

            // 再開時は新しい解析器を使い、休憩前後を1回の瞬きとして扱わない。
            let detector = MediaPipeBlinkDetector()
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
                return
            }

            let now = Date()
            if hasSession {
                session?.events.append(.init(occurredAt: now, kind: .breakEnded))
            } else {
                session = MeasurementSession(id: id, startedAt: now, timeZoneID: TimeZone.current.identifier)
            }
            recalibrateProximity()
            faceDistanceEstimator.reset()
            faceDistanceCm = nil
            runBlinkCount = 0
            isTracking = false
            eyeDetection = nil
            runID = id
            capture = camera
            workStartedAt = .now
            startInputActivityTracking()
            status = "計測中"
            startCheckpointing()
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
        for event in record.events {
            switch event.kind {
            case .proximitySample:
                if let ratio = event.proximityRatio, ratio.isFinite, ratio > 0 {
                    proximitySampleCount += 1
                    averageProximityRatio += (ratio - averageProximityRatio) / Double(proximitySampleCount)
                    maxProximityRatio = max(maxProximityRatio, ratio)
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
        if proximitySampleCount > 0 {
            summary["proximity"] = [
                "sampleCount": proximitySampleCount,
                "averageRatio": averageProximityRatio,
                "maxRatio": maxProximityRatio,
            ]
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
