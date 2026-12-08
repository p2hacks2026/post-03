// Macの仮画面。アプリが保持する計測処理を呼び、現在の状態と保存結果を表示する。
import SwiftUI

struct ContentView: View {
    #if os(macOS)
    @ObservedObject var measurement: MeasurementController
    @ObservedObject var meerkatOverlay: MeerkatOverlayManager
    @AppStorage("manualDailyWorkMinutes") private var manualDailyWorkMinutes = 0.0
    @AppStorage("faceDistanceCalibrationInputCm") private var faceDistanceCalibrationCm = 50.0
    #if DEBUG
    @State private var showsMeerkatAudit = false
    #endif

    var body: some View {
        VStack(spacing: 16) {
            Text("カメラ動作確認")
                .font(.title2)
            ZStack {
                Color.black
                if let capture = measurement.capture {
                    CameraPreview(capture: capture, eyeContours: measurement.eyeDetection?.contours ?? [])
                } else {
                    Text(measurement.isOnBreak ? "休憩中はカメラを停止しています" : "開始するとカメラ映像が表示されます")
                        .foregroundStyle(.white)
                }
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .frame(maxWidth: 640)
            .clipShape(.rect(cornerRadius: 12))

            Text(measurement.status)
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let seconds = measurement.workSeconds
                HStack(spacing: 16) {
                    Text("連続作業：\(seconds)秒")
                    Text(String(format: "分換算：%.2f分", Double(seconds) / 60))
                }
                .monospacedDigit()
            }
            HStack(spacing: 8) {
                Text("当日の累計作業時間")
                TextField(
                    "分",
                    value: Binding(
                        get: { manualDailyWorkMinutes },
                        set: { manualDailyWorkMinutes = max(0, $0) }
                    ),
                    format: .number
                )
                .frame(width: 100)
                Text("分")
            }
            if measurement.capture != nil {
                Text("最後の操作から：\(measurement.secondsSinceLastInput)秒")
                    .monospacedDigit()
            }
            if measurement.capture != nil {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    HStack(spacing: 16) {
                        Text("直近60秒の瞬き：\(measurement.blinksInLastMinute)回")
                        Text(measurement.secondsSinceLastBlink.map { "最後の瞬きから：\($0)秒" } ?? "最後の瞬きから：--")
                    }
                    .monospacedDigit()
                }
            }
            if measurement.capture != nil {
                HStack(spacing: 16) {
                    if let result = measurement.eyeDetection {
                        Text(result.contours.count == 2 ? "目の検出：2 / 2" : "目の検出：未計測")
                        Text(result.interval.map {
                            "直近の間隔：\($0.formatted(.number.precision(.fractionLength(2))))秒"
                        } ?? "直近の間隔：--")
                    } else {
                        Text("目の検出：MediaPipeの結果待ち")
                        Text("直近の間隔：--")
                    }
                    Text("瞬き：\(measurement.blinkCount)回")
                }
                .monospacedDigit()
            }
            Text("受信フレーム数：\(measurement.frameCount)")
                .monospacedDigit()
            if measurement.capture != nil {
                switch measurement.proximity.state {
                case .calibrating:
                    ProgressView("普段の姿勢で画面を見てください",
                                 value: measurement.proximity.calibrationProgress)
                case .normal:
                    Text("普段の位置")
                case .near:
                    Text("！近づいています")
                        .font(.title)
                        .foregroundStyle(.red)
                }
                HStack(spacing: 12) {
                    Text(measurement.proximity.ratio.map { String(format: "基準比：%.2f倍", $0) } ?? "基準比：--")
                        .monospacedDigit()
                    Button("基準を記録し直す", action: measurement.recalibrateProximity)
                }
                HStack(spacing: 12) {
                    Text(measurement.faceDistanceCm.map { String(format: "画面との距離：約%.0fcm", $0) } ?? "画面との距離：--")
                        .monospacedDigit()
                    Text(measurement.hasFaceDistanceCalibration ? "補正済み" : "未補正の概算")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 8) {
                    TextField("補正距離", value: $faceDistanceCalibrationCm, format: .number)
                        .frame(width: 90)
                    Text("cm")
                    Button("この距離で補正") {
                        measurement.calibrateFaceDistance(to: faceDistanceCalibrationCm)
                    }
                    .disabled(measurement.eyeDetection?.irisDiameterPixels == nil || faceDistanceCalibrationCm <= 0)
                    Button("補正をリセット", action: measurement.resetFaceDistanceCalibration)
                        .disabled(!measurement.hasFaceDistanceCalibration)
                }
                .controlSize(.small)
                Text("補正値はこのMacに保存され、次回以降も使われます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let latest = measurement.latestRecord {
                let count = latest.events.count(where: { $0.kind == .blink })
                Text("直近の保存記録：\(latest.startedAt.formatted(date: .abbreviated, time: .shortened))、瞬き \(count) 回")
            }
            if let error = measurement.storageError {
                Text(error).foregroundStyle(.red)
            }
            HStack {
                Button("開始", action: measurement.start)
                    .disabled(measurement.hasSession || measurement.isChanging)
                if measurement.isOnBreak {
                    Button("再開", action: measurement.resume)
                        .disabled(measurement.isChanging)
                } else {
                    Button("休憩", action: measurement.takeBreak)
                        .disabled(!measurement.hasSession || measurement.isChanging)
                }
                Button("停止", action: measurement.stop)
                    .disabled(!measurement.hasSession || measurement.isChanging)
            }

            #if DEBUG
            Divider()
            NotificationDemoView(
                meerkatOverlay: meerkatOverlay,
                secondsSinceLastInput: measurement.secondsSinceLastInput,
                hasDetectedInputSinceStart: measurement.hasDetectedInputSinceStart,
                canStartBreak: measurement.hasSession && !measurement.isOnBreak && !measurement.isChanging,
                canEvaluateAutomaticNotifications: measurement.canEvaluateAutomaticNotifications,
                onTakeBreak: measurement.takeBreak
            )
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("ミーアキャット開発プレビュー")
                    .font(.headline)
                Picker("カラー", selection: $meerkatOverlay.selectedColor) {
                    ForEach(MeerkatColor.allCases) { color in
                        Text(color.label).tag(color)
                    }
                }
                .pickerStyle(.segmented)
                HStack {
                    ForEach(RestAlertLevel.allCases) { level in
                        Button("Level \(level.rawValue)") {
                            meerkatOverlay.show(level)
                        }
                        .disabled(meerkatOverlay.isShowing)
                    }
                    Button("閉じる", action: meerkatOverlay.dismiss)
                        .disabled(!meerkatOverlay.isShowing)
                    Button("全色を確認") {
                        showsMeerkatAudit = true
                    }
                }
                Text("右下から全身がせり上がります。キャラクターをクリックすると休憩を開始します。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            #endif
        }
        .padding(24)
        .frame(minWidth: 340, minHeight: 180)
        .task { await measurement.loadLatest() }
        .onAppear {
            meerkatOverlay.onBreakStarted = { measurement.takeBreak() }
        }
        #if DEBUG
        .sheet(isPresented: $showsMeerkatAudit) {
            MeerkatAssetAuditView()
        }
        #endif
    }
    #else
    var body: some View {
        Text("カメラの動作確認はMacで実行してください")
            .padding()
    }
    #endif
}

#if DEBUG
private struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        #if os(macOS)
        ContentView(measurement: MeasurementController(), meerkatOverlay: MeerkatOverlayManager())
        #else
        ContentView()
        #endif
    }
}
#endif

