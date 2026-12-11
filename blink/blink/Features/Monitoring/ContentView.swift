// Macの仮画面。アプリが保持する計測処理を呼び、現在の状態と保存結果を表示する。
import SwiftUI

struct ContentView: View {
    #if os(macOS)
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @ObservedObject var measurement: MeasurementController
    @ObservedObject var meerkatOverlay: MeerkatOverlayManager
    @AppStorage("hasCompletedMacOnboardingV1") private var hasCompletedMacOnboarding = false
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
                    Text("作業区間：\(seconds / 60)分 \(seconds % 60)秒")
                    Text(String(format: "分換算：%.2f分", Double(seconds) / 60))
                }
                .monospacedDigit()
            }
            if measurement.hasSession {
                let dailySeconds = measurement.todayCumulativeWorkSeconds
                let longRestSeconds = measurement.continuousWorkSecondsSinceLongBreak
                let microBreakSeconds = measurement.secondsSinceMicroBreak
                VStack(spacing: 6) {
                    HStack(spacing: 16) {
                        Text("当日累計作業：\(dailySeconds / 60)分 \(dailySeconds % 60)秒")
                        Text("長休憩から：\(longRestSeconds / 60)分 \(longRestSeconds % 60)秒")
                    }
                    HStack(spacing: 16) {
                        Text("小休憩から：\(microBreakSeconds / 60)分 \(microBreakSeconds % 60)秒")
                        Text(measurement.fatigueSummary)
                    }
                }
                .monospacedDigit()
            }
            if measurement.capture != nil {
                Text("最後の操作から：\(measurement.secondsSinceLastInput)秒")
                    .monospacedDigit()
            }
            if measurement.capture != nil {
                if let result = measurement.eyeDetection {
                    Text(result.contours.count == 2 ? "目の検出：2 / 2" : "未計測：両目の検出を待っています")
                    if let interval = result.interval {
                        Text("直近の間隔：\(interval.formatted(.number.precision(.fractionLength(2)))) 秒")
                    }
                } else {
                    Text("未計測：MediaPipeの結果を待っています")
                }
            }
            Text("瞬き：\(measurement.blinkCount) 回")
            if measurement.capture != nil {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    HStack(spacing: 16) {
                        Text("直近60秒の瞬き：\(measurement.blinksInLastMinute)回")
                        Text(measurement.secondsSinceLastBlink.map {
                            "最後の瞬きから：\($0)秒"
                        } ?? "最後の瞬きから：--")
                    }
                    .monospacedDigit()
                }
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
                Text(measurement.proximity.ratio.map { String(format: "基準比：%.2f倍", $0) } ?? "基準比：--")
                    .monospacedDigit()
                Text(measurement.faceDistanceCm.map {
                    String(format: "顔と画面との距離の目安：約%.0fcm", $0)
                } ?? "顔と画面との距離の目安：--")
                    .monospacedDigit()
                Button("基準を記録し直す", action: measurement.recalibrateProximity)
            }
            if let latest = measurement.latestRecord {
                let count = latest.events.count(where: { $0.kind == .blink })
                let date = DisplayDateFormat.fullDate.string(from: latest.startedAt)
                let time = DisplayDateFormat.time.string(from: latest.startedAt)
                Text("直近の保存記録：\(date) \(time)、瞬き \(count) 回")
            }
            if let breakSummary = measurement.latestBreakSummary {
                Text(breakSummary)
                    .monospacedDigit()
            }
            if let syncStatus = measurement.syncStatus {
                Text(syncStatus)
                    .font(.caption)
                    .textSelection(.enabled)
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
                fatigueLevel: measurement.fatigueLevel,
                fatigueScore: measurement.fatigueScore,
                sessionID: measurement.currentSessionID,
                continuousWorkSeconds: measurement.continuousWorkSecondsSinceLongBreak,
                secondsSinceLastBreak: measurement.secondsSinceMicroBreak,
                lastBreakDuration: measurement.lastBreakDuration,
                onTakeBreak: measurement.takeBreak
            )
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("ミーアキャット開発プレビュー")
                    .font(.headline)
                Picker("カラー", selection: $meerkatColor.selection) {
                    ForEach(MeerkatColor.allCases) { color in
                        Text(color.characterName).tag(color)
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

            Button("オンボーディングをもう一度見る") {
                hasCompletedMacOnboarding = false
            }
            .buttonStyle(.link)
            .font(.caption)
            .foregroundStyle(.secondary)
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

