// Macの計測画面。カメラ操作とMediaPipeの検出・集計結果を表示する。

import SwiftUI
#if os(macOS)
import AVFoundation
#endif

struct ContentView: View {
    #if os(macOS)
    @State private var capture: CameraCapture?
    @State private var frameCount = 0
    @State private var eyeDetection: MediaPipeBlinkResult?
    @State private var measurementID: UUID?
    @State private var status = "停止中"
    @State private var isChanging = false
    @State private var store = MeasurementStore()
    @State private var session: MeasurementSession?
    @State private var checkpoint: Task<Void, Never>?
    @State private var latestRecord: MeasurementSession?
    @State private var storageError: String?
    @State private var lastBlinkCount = 0
    @State private var isTracking = false

    var body: some View {
        VStack(spacing: 16) {
            Text("カメラ動作確認")
                .font(.title2)
            ZStack {
                Color.black
                if let capture, status == "計測中" {
                    CameraPreview(capture: capture, eyeContours: eyeDetection?.contours ?? [])
                } else {
                    Text("開始するとカメラ映像が表示されます")
                        .foregroundStyle(.white)
                }
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .frame(maxWidth: 640)
            .clipShape(.rect(cornerRadius: 12))
            Text(status)
            if status == "計測中" {
                if let eyeDetection {
                    Text(eyeDetection.hasFace ? "顔：検出" : "顔：未検出")
                    Text("目の検出：\(eyeDetection.contours.count) / 2")
                    Text("瞬き：\(eyeDetection.count) 回")
                    if let interval = eyeDetection.interval {
                        Text("直近の間隔：\(interval.formatted(.number.precision(.fractionLength(2)))) 秒")
                    }
                } else {
                    Text("MediaPipeの結果を待っています。ローカル計測サービスを起動してください。")
                }
            }
            Text("受信フレーム数：\(frameCount)")
                .monospacedDigit()
            if let latestRecord {
                let count = latestRecord.events.count(where: { $0.kind == .blink })
                Text("直近の保存記録：\(latestRecord.startedAt.formatted(date: .abbreviated, time: .shortened))、瞬き \(count) 回")
            }
            if let storageError {
                Text(storageError).foregroundStyle(.red)
            }
            HStack {
                Button("開始", action: start)
                    .disabled(capture != nil || isChanging)
                Button("停止", action: stop)
                    .disabled(capture == nil || isChanging)
            }
        }
        .padding(24)
        .frame(minWidth: 340, minHeight: 180)
        .task {
            do {
                latestRecord = try await store.latest()
            } catch {
                storageError = "記録を読み込めませんでした：\(error.localizedDescription)"
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        isChanging = true
        status = "カメラの許可を確認中"
        Task {
            defer { isChanging = false }
            guard await AVCaptureDevice.requestAccess(for: .video) else {
                status = "システム設定でカメラを許可してください"
                return
            }

            frameCount = 0
            eyeDetection = nil
            lastBlinkCount = 0
            isTracking = false
            let eyeDetector = MediaPipeBlinkDetector()
            measurementID = eyeDetector.id
            let camera = CameraCapture(
                onFrameCount: { count in
                    Task { @MainActor in frameCount = count }
                },
                onFrame: { frame in
                    let receivedAt = Date()
                    eyeDetector.submit(frame) { result in
                        Task { @MainActor in
                            guard measurementID == eyeDetector.id else { return }
                            eyeDetection = result
                            recordResult(result, at: receivedAt)
                        }
                    }
                }
            )
            capture = camera
            status = "カメラを起動中"
            let started = await camera.start()
            guard capture === camera else { return }
            status = started ? "計測中" : "カメラを開始できませんでした"
            if started {
                let record = MeasurementSession(
                    id: eyeDetector.id, startedAt: Date(), timeZoneID: TimeZone.current.identifier
                )
                session = record
                startCheckpointing()
            } else {
                capture = nil
                measurementID = nil
            }
        }
    }

    private func stop() {
        guard let camera = capture else { return }
        capture = nil
        measurementID = nil
        isChanging = true
        session?.endedAt = Date()
        let finalRecord = session
        let pendingCheckpoint = checkpoint
        checkpoint = nil
        pendingCheckpoint?.cancel()
        Task {
            await camera.stop()
            // 書き込み中の途中記録が終了済みの記録を上書きしないよう、完了を待つ。
            await pendingCheckpoint?.value
            if let finalRecord, await save(finalRecord) {
                latestRecord = finalRecord
            }
            session = nil
            status = "停止中"
            isChanging = false
        }
    }

    private func recordResult(_ result: MediaPipeBlinkResult?, at time: Date) {
        guard session != nil else { return }
        let tracking = result?.contours.count == 2
        if tracking != isTracking {
            session?.events.append(.init(occurredAt: time, kind: tracking ? .trackingRestored : .trackingLost))
            isTracking = tracking
        }

        if let count = result?.count, count > lastBlinkCount {
            // 応答が欠けたときは個々の時刻が分からないため、最新の瞬きだけを記録する。
            session?.events.append(.init(occurredAt: time, kind: .blink))
            lastBlinkCount = count
        }
    }

    private func startCheckpointing() {
        checkpoint = Task {
            while !Task.isCancelled, let session {
                _ = await save(session)
                do {
                    try await Task.sleep(for: .seconds(5))
                } catch {
                    return
                }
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
    #else
    var body: some View {
        Text("カメラの動作確認はMacで実行してください")
            .padding()
    }
    #endif
}

#Preview {
    ContentView()
}

