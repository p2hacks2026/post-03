//
//  EyeStrainRecoveryTracker.swift
//  Bl!nk — 「休みなしで作業し続けた場合（仮想）」と「休憩を取った場合（実測）」の比較
//          → 1日の負担軽減率（%）と、2本の時系列グラフデータ
//
//  依存: Foundation のみ。既存の EyeStrainEvaluator.swift は変更しない（ラップするだけ）。
//
//  ■ 本スコアおよび負担軽減率は医学的診断値ではありません。
//    行動・作業時間から推定する「シミュレーション比較値」です。
//
//  ■ 仕組み（要点）
//    1. 同じ EyeStrainEvaluator を2インスタンス並走させる（数式の二重管理なし）。
//         actualEvaluator  : 実測。入力をそのまま渡す。
//         noBreakEvaluator : 仮想（休みなし）。独立した作業時計で、常に isWorking = true として評価する。
//    2. 仮想側の作業時計（T, Tmicro, Ttotal）は、1日の最初の入力値で初期化した後、
//       実時間の経過分だけ加算し続ける（実測側の休憩によるリセット・停止には引きずられない）。
//    3. 休憩中の仮想側カメラ指標は「PC作業の平均値」（7回/分・8秒・48cm）を固定入力する。
//       → カメラ欠損（nil）にすると欠損時仕様（作業時計のみで上限約65点）により、
//         休憩に入った瞬間に仮想スコアが下がる逆転現象が起きるため。
//    4. 1Hz で 実測スコア Sa と仮想スコア Sn を累積し、
//         軽減率(%) = max(0, (ΣSn − ΣSa) / ΣSn × 100)
//    5. 日付が変わる（暦日が変わる／totalWorkMinutes が前回より減る）と、全状態を自動リセットする。
//
//  ■ 呼び出し規約: 単一のシリアルキューから 1Hz 前後で update を呼ぶ（スレッドセーフではない）。
//
import Foundation

// MARK: - 出力データ構造（Swift Charts でそのまま使える）

/// グラフ用の1点。2本の線（実測／休みなし）を同じ時刻で持つ。
struct ComparisonDataPoint: Codable, Identifiable, Sendable, Equatable {
    let timestamp: Date
    let actualScore: Double      // 休憩を取った場合（実測）の疲労度 0〜100
    let noBreakScore: Double     // 休みなしで作業し続けた場合（仮想）の疲労度 0〜100

    var id: Date { return timestamp }
}

/// 1日分の比較結果。
struct DailyRecoverySummary: Codable, Identifiable, Sendable, Equatable {
    let dayStart: Date                       // その日の 0:00（calendar 基準）
    let reductionPercentage: Double          // 1日の負担軽減率（0.0〜100.0 %）
    let history: [ComparisonDataPoint]       // グラフ描画用の時系列（間引き済み）

    var id: Date { return dayStart }
}

/// update(input:) の戻り値。
struct RecoveryUpdateResult: Sendable {
    var reductionPercentage: Double          // 現時点の1日の負担軽減率（%）
    var history: [ComparisonDataPoint]       // 現時点のグラフ用時系列（保存済みの点）
    var didSkipStep: Bool                    // 作業時計の不正値等で、累積・履歴保存をスキップした
    var didStartNewDay: Bool                 // この入力で日付の切り替わりを検出し、全状態をリセットした
    var finishedDaySummary: DailyRecoverySummary?   // 切り替わり時のみ: 直前の1日分（保存用）
}

/// 休憩中の仮想側に固定入力する「PC作業の平均的なカメラ指標」。
struct RestCameraProfile: Sendable, Equatable {
    var blinkRatePerMin: Double = 7.0        // [公的] PC注視時の瞬目 約7回/分
    var secondsSinceLastBlink: Double = 8.0  // [公的→仮説] 7回/分の平均間隔 約8.6秒
    var blinkConfidence: Double = 1.0
    var distanceCm: Double = 48.0            // [公的→仮説] 標準視距離50cm・下限40cmの間
    var distanceConfidence: Double = 1.0

    static let typicalPC = RestCameraProfile()
}

// MARK: - トラッカー本体

final class EyeStrainRecoveryTracker {

    struct Configuration {
        /// グラフ用の保存間隔（秒）。nil ならモード既定（本番 900秒＝15分 / デモ 1秒）。
        /// init の historyInterval 引数でも指定できる（引数が優先）。
        var historyInterval: TimeInterval? = nil
        /// 1ステップとして積分に使う実時間の上限（秒）。これを超える間隔は「未計測区間」として積分しない。
        var maxStepSeconds: TimeInterval = 5
        /// 未計測区間で仮想側を1秒刻みで追従させる上限（秒）。
        var maxCatchUpSeconds: TimeInterval = 6 * 3600
        /// totalWorkMinutes の減少を「日付切替」と見なすときの許容差（分）。0 なら厳密に「減少」で判定。
        var totalWorkDecreaseToleranceMinutes: Double = 0
        /// 履歴の最大点数（超えたら古いものから捨てる）。
        var maxHistoryCount: Int = 20_000
        var restProfile = RestCameraProfile.typicalPC
    }

    // MARK: 公開プロパティ

    let isDemoMode: Bool
    let demoTimeScale: Double
    let scalesInputClocks: Bool
    let calendar: Calendar
    let configuration: Configuration
    let historyInterval: TimeInterval

    /// グラフ用の保存済み時系列
    private(set) var history: [ComparisonDataPoint] = []

    /// 現時点の1日の負担軽減率（%）
    var reductionPercentage: Double {
        return EyeStrainRecoveryTracker.reduction(sumNoBreak: sumNoBreak, sumActual: sumActual)
    }

    /// 直近1ステップの値（保存間隔に関係なく更新される。ライブ表示用）
    private(set) var latestPoint: ComparisonDataPoint?

    // MARK: 内部状態

    private let actualEvaluator: EyeStrainEvaluator
    private let noBreakEvaluator: EyeStrainEvaluator

    private var sumActual: Double = 0
    private var sumNoBreak: Double = 0

    private var isSeeded = false
    private var dayStart: Date?
    private var lastInputTimestamp: Date?
    private var lastTotalWorkMinutes: Double?
    private var nextSaveAt: Date?

    // 仮想側（休みなし）の独立した作業時計。単位は「入力の作業時計と同じ分」。
    private var virtualContinuousMinutes: Double = 0
    private var virtualMicroMinutes: Double = 0
    private var virtualTotalMinutes: Double = 0

    // MARK: 初期化

    /// - Parameters:
    ///   - isDemoMode: true で 2つの評価器とも demoTimeScale 倍速（時間軸を完全に一致させる）。保存間隔の既定は1秒。
    ///   - demoTimeScale: デモの倍率（既定20）。
    ///   - scalesInputClocks: EyeStrainEvaluator の同名フラグ。true なら入力の作業時計（実時間の分）を評価器が圧縮する。
    ///                        false なら、入力の作業時計は別モジュールがすでに圧縮済みの値。
    ///   - historyInterval: グラフ用の保存間隔（秒）。nil ならモード既定（本番15分／デモ1秒）。
    ///   - calendar: 日付切替の判定に使う。
    init(isDemoMode: Bool = false,
         demoTimeScale: Double = 20,
         scalesInputClocks: Bool = true,
         historyInterval: TimeInterval? = nil,
         calendar: Calendar = Calendar.current,
         evaluatorParams: EyeStrainEvaluator.Params = EyeStrainEvaluator.Params(),
         configuration: Configuration = Configuration()) {
        self.isDemoMode = isDemoMode
        self.demoTimeScale = max(1, demoTimeScale)
        self.scalesInputClocks = scalesInputClocks
        self.calendar = calendar
        self.configuration = configuration

        let requested = historyInterval ?? configuration.historyInterval ?? (isDemoMode ? 1.0 : 900.0)
        self.historyInterval = max(0.001, requested)

        // 実測用と仮想用で、モード・倍率・パラメータを完全に一致させる
        self.actualEvaluator = EyeStrainRecoveryTracker.makeEvaluator(
            isDemoMode: isDemoMode, demoTimeScale: max(1, demoTimeScale),
            scalesInputClocks: scalesInputClocks, params: evaluatorParams)
        self.noBreakEvaluator = EyeStrainRecoveryTracker.makeEvaluator(
            isDemoMode: isDemoMode, demoTimeScale: max(1, demoTimeScale),
            scalesInputClocks: scalesInputClocks, params: evaluatorParams)
    }

    private static func makeEvaluator(isDemoMode: Bool, demoTimeScale: Double,
                                      scalesInputClocks: Bool,
                                      params: EyeStrainEvaluator.Params) -> EyeStrainEvaluator {
        let e = EyeStrainEvaluator(isDemoMode: isDemoMode)
        e.demoTimeScale = demoTimeScale
        e.scalesInputClocks = scalesInputClocks
        e.params = params
        return e
    }

    // MARK: 公開API

    /// 1Hz で呼ぶ。
    @discardableResult
    func update(input: EyeMetricsInput) -> RecoveryUpdateResult {
        var finishedDay: DailyRecoverySummary? = nil
        var startedNewDay = false

        // ── ① 日付の切り替わり検出 → 自動リセット ──
        if isSeeded, let previous = lastInputTimestamp {
            let sameDay = calendar.isDate(input.timestamp, inSameDayAs: previous)
            var totalDecreased = false
            if input.totalWorkMinutes.isFinite, let lastTotal = lastTotalWorkMinutes {
                totalDecreased = input.totalWorkMinutes < lastTotal - configuration.totalWorkDecreaseToleranceMinutes
            }
            if !sameDay || totalDecreased {
                finishedDay = makeSummary(includingLatestPoint: true)
                resetDay()
                startedNewDay = true
            }
        }

        // ── ② 仮想側の作業時計を用意（初回は入力値で初期化、以降は実時間ぶん加算）──
        let clocksValid = EyeStrainRecoveryTracker.areValid(input)
        var elapsed: TimeInterval = 0
        var isFirstSampleOfDay = false

        if !isSeeded {
            guard clocksValid else {
                return makeResult(skipped: true, startedNewDay: startedNewDay, finishedDay: finishedDay)
            }
            virtualContinuousMinutes = input.continuousWorkMinutes
            virtualMicroMinutes = input.minutesSinceMicroBreak
            virtualTotalMinutes = input.totalWorkMinutes
            dayStart = calendar.startOfDay(for: input.timestamp)
            isSeeded = true
            isFirstSampleOfDay = true
        } else {
            elapsed = advanceVirtualClocks(to: input.timestamp)
        }
        lastInputTimestamp = input.timestamp
        if clocksValid { lastTotalWorkMinutes = input.totalWorkMinutes }

        // ── ③ 実測と仮想を同じ数式（同じクラス）で評価 ──
        let actual = actualEvaluator.evaluate(input: input)
        let virtualInput = makeVirtualInput(timestamp: input.timestamp,
                                            actualInput: input,
                                            continuous: virtualContinuousMinutes,
                                            micro: virtualMicroMinutes,
                                            total: virtualTotalMinutes)
        let noBreak = noBreakEvaluator.evaluate(input: virtualInput)   // 欠損時も評価器の時間軸を止めないため常に評価

        // 作業時計の不正値などで実測・仮想のどちらかが nil → 累積・履歴保存をスキップ
        guard let a = actual, let n = noBreak, a.isFinite, n.isFinite else {
            return makeResult(skipped: true, startedNewDay: startedNewDay, finishedDay: finishedDay)
        }

        // ── ④ 1Hz の累積加算（内部計算は常に毎ステップ）──
        // 重みは実時間の経過秒（通常 1.0）。初回と未計測区間後の1点は 1.0 として扱い、未計測区間は積分しない。
        let weight: Double
        if isFirstSampleOfDay || elapsed > configuration.maxStepSeconds {
            weight = 1.0
        } else {
            weight = max(0, elapsed)
        }
        sumActual += a * weight
        sumNoBreak += n * weight

        // ── ⑤ グラフ用の間引き保存（初回＋保存間隔ごと）──
        let point = ComparisonDataPoint(timestamp: input.timestamp, actualScore: a, noBreakScore: n)
        latestPoint = point
        if shouldSave(at: input.timestamp) {
            history.append(point)
            if history.count > configuration.maxHistoryCount {
                history.removeFirst(history.count - configuration.maxHistoryCount)
            }
            advanceNextSave(after: input.timestamp)
        }

        return makeResult(skipped: false, startedNewDay: startedNewDay, finishedDay: finishedDay)
    }

    /// 現時点の1日分のサマリー。includingLatestPoint が true なら、グラフが「いま」まで届くよう
    /// 最新の1点（まだ保存間隔に達していないもの）を末尾に足す。
    func currentSummary(includingLatestPoint: Bool = true) -> DailyRecoverySummary {
        return makeSummary(includingLatestPoint: includingLatestPoint)
    }

    /// 全状態を破棄する（日付切替時にも内部で呼ばれる）。
    func reset() {
        resetDay()
    }

    // MARK: 内部: 仮想側

    /// 実時間の経過 1 秒あたりに仮想の作業時計へ加える量（入力の作業時計と同じ単位＝分）。
    /// ・通常／デモで scalesInputClocks == true : 実時間の分。圧縮は評価器内部が行う（ここで掛けると二重掛けになる）。
    /// ・デモで scalesInputClocks == false      : 入力の時計は別モジュールが圧縮済みなので、同じ倍率で加算して揃える。
    private var clockMinutesPerRealSecond: Double {
        let compress = (isDemoMode && !scalesInputClocks) ? demoTimeScale : 1.0
        return compress / 60.0
    }

    /// 前回入力からの経過ぶん、仮想の作業時計を進める。戻り値は経過実秒。
    private func advanceVirtualClocks(to now: Date) -> TimeInterval {
        guard let previous = lastInputTimestamp else { return 0 }
        let elapsed = max(0, now.timeIntervalSince(previous))
        let perSecond = clockMinutesPerRealSecond

        // 入力が途切れた区間（スリープ等）: 仮想側だけを1秒刻みで追従させ、疲労ストックが時計に遅れないようにする。
        // この区間は積分（ΣSa・ΣSn）には加えない（実測側のスコアが無いため）。
        if elapsed > configuration.maxStepSeconds {
            let steps = Int(min(elapsed, configuration.maxCatchUpSeconds))
            if steps > 1 {
                let c0 = virtualContinuousMinutes
                let m0 = virtualMicroMinutes
                let t0 = virtualTotalMinutes
                for k in 1..<steps {
                    let dtk = Double(k)
                    var gap = EyeMetricsInput()
                    gap.timestamp = previous.addingTimeInterval(dtk)
                    gap.isWorking = true
                    applyProfile(configuration.restProfile, to: &gap)
                    gap.continuousWorkMinutes = c0 + dtk * perSecond
                    gap.minutesSinceMicroBreak = m0 + dtk * perSecond
                    gap.totalWorkMinutes = t0 + dtk * perSecond
                    _ = noBreakEvaluator.evaluate(input: gap)
                }
            }
        }

        virtualContinuousMinutes += elapsed * perSecond
        virtualMicroMinutes += elapsed * perSecond
        virtualTotalMinutes += elapsed * perSecond
        return elapsed
    }

    /// 仮想側の入力を作る。
    ///  ・常に isWorking = true（休みなし）
    ///  ・作業中: カメラ指標は実測と同じ値（欠損・低信頼度もそのまま）
    ///  ・休憩中: カメラ指標は PC作業の平均値を固定入力
    private func makeVirtualInput(timestamp: Date, actualInput: EyeMetricsInput,
                                  continuous: Double, micro: Double, total: Double) -> EyeMetricsInput {
        var v = EyeMetricsInput()
        v.timestamp = timestamp
        v.isWorking = true
        if actualInput.isWorking {
            v.blinkRatePerMin = actualInput.blinkRatePerMin
            v.secondsSinceLastBlink = actualInput.secondsSinceLastBlink
            v.blinkConfidence = actualInput.blinkConfidence
            v.distanceCm = actualInput.distanceCm
            v.distanceConfidence = actualInput.distanceConfidence
        } else {
            applyProfile(configuration.restProfile, to: &v)
        }
        v.continuousWorkMinutes = continuous
        v.minutesSinceMicroBreak = micro
        v.totalWorkMinutes = total
        return v
    }

    private func applyProfile(_ p: RestCameraProfile, to input: inout EyeMetricsInput) {
        input.blinkRatePerMin = p.blinkRatePerMin
        input.secondsSinceLastBlink = p.secondsSinceLastBlink
        input.blinkConfidence = p.blinkConfidence
        input.distanceCm = p.distanceCm
        input.distanceConfidence = p.distanceConfidence
    }

    // MARK: 内部: 履歴・集計・リセット

    private func shouldSave(at timestamp: Date) -> Bool {
        guard let next = nextSaveAt else { return true }        // 初回ステップ
        return timestamp.timeIntervalSince(next) >= -1e-6
    }

    /// 保存時刻のずれが積み上がらないよう、前回の予定時刻に間隔を足して次回を決める。
    private func advanceNextSave(after timestamp: Date) {
        var next = nextSaveAt ?? timestamp
        repeat {
            next = next.addingTimeInterval(historyInterval)
        } while next.timeIntervalSince(timestamp) < -1e-6 || next <= timestamp
        nextSaveAt = next
    }

    private func makeSummary(includingLatestPoint: Bool) -> DailyRecoverySummary {
        var points = history
        if includingLatestPoint, let latest = latestPoint, points.last?.timestamp != latest.timestamp {
            points.append(latest)
        }
        let start = dayStart ?? calendar.startOfDay(for: latestPoint?.timestamp ?? Date())
        return DailyRecoverySummary(dayStart: start, reductionPercentage: reductionPercentage, history: points)
    }

    private func makeResult(skipped: Bool, startedNewDay: Bool,
                            finishedDay: DailyRecoverySummary?) -> RecoveryUpdateResult {
        return RecoveryUpdateResult(reductionPercentage: reductionPercentage,
                                    history: history,
                                    didSkipStep: skipped,
                                    didStartNewDay: startedNewDay,
                                    finishedDaySummary: finishedDay)
    }

    private func resetDay() {
        actualEvaluator.reset()
        noBreakEvaluator.reset()
        sumActual = 0
        sumNoBreak = 0
        history.removeAll()
        latestPoint = nil
        isSeeded = false
        dayStart = nil
        lastInputTimestamp = nil
        lastTotalWorkMinutes = nil
        nextSaveAt = nil
        virtualContinuousMinutes = 0
        virtualMicroMinutes = 0
        virtualTotalMinutes = 0
    }

    private static func areValid(_ input: EyeMetricsInput) -> Bool {
        let clocks = [input.continuousWorkMinutes, input.minutesSinceMicroBreak, input.totalWorkMinutes]
        return clocks.allSatisfy { $0.isFinite && $0 >= 0 }
    }

    /// 軽減率 = max(0, (ΣSn − ΣSa) / ΣSn × 100)。ΣSn が0以下、差が負のときは 0。上限100。
    static func reduction(sumNoBreak: Double, sumActual: Double) -> Double {
        guard sumNoBreak > 0, sumNoBreak.isFinite, sumActual.isFinite else { return 0 }
        let r = (sumNoBreak - sumActual) / sumNoBreak * 100
        guard r.isFinite else { return 0 }
        return min(100, max(0, r))
    }
}

// MARK: - 動作確認用テスト（DEBUG ビルドのみ）

#if DEBUG

/// 使い方: アプリ起動時などに `_ = EyeStrainRecoverySelfTest.runAll()` を1回呼び、コンソールを確認する。
enum EyeStrainRecoverySelfTest {

    private final class Reporter {
        var passed = 0
        var failed = 0
        func check(_ condition: Bool, _ message: String) {
            if condition {
                passed += 1
                print("  ✅ \(message)")
            } else {
                failed += 1
                print("  ❌ \(message)")
            }
        }
    }

    private typealias Camera = (rate: Double, gap: Double, cm: Double)

    private static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC") ?? TimeZone.current
        return c
    }()

    /// 2023-11-15 09:00:00 UTC（日付の途中で切り替わらない基準時刻）
    private static let base = Date(timeIntervalSince1970: 1_700_038_800)

    @discardableResult
    static func runAll() -> Bool {
        let r = Reporter()
        print("── EyeStrainRecoveryTracker self test ──")
        testProductionMode(r)
        testDayRollover(r)
        testDemoMode(scalesInputClocks: true, r)
        testDemoMode(scalesInputClocks: false, r)
        print("結果: \(r.passed) passed / \(r.failed) failed")
        return r.failed == 0
    }

    // 入力生成ヘルパ
    private static func makeInput(at seconds: TimeInterval, day: TimeInterval = 0, working: Bool,
                                  camera: Camera?,
                                  continuous: Double, micro: Double, total: Double) -> EyeMetricsInput {
        var i = EyeMetricsInput()
        i.timestamp = base.addingTimeInterval(day + seconds)
        i.isWorking = working
        if let c = camera {
            i.blinkRatePerMin = c.rate
            i.secondsSinceLastBlink = c.gap
            i.distanceCm = c.cm
        }
        i.continuousWorkMinutes = continuous
        i.minutesSinceMicroBreak = micro
        i.totalWorkMinutes = total
        return i
    }

    // ── 本番モード: 2時間 ──
    //   0〜50分: 瞬き少なめ・やや近い姿勢で作業（20分ごとに20秒の小休止）
    //   50〜65分: 15分の作業休止
    //   65〜120分: 同じ姿勢で作業
    private static func testProductionMode(_ r: Reporter) {
        print("[本番モード] 15分間隔保存")
        let tracker = EyeStrainRecoveryTracker(isDemoMode: false, calendar: utc)
        var T = 0.0, Tm = 0.0, total = 0.0
        var last: RecoveryUpdateResult?
        for s in 0..<7200 {
            let t = Double(s)
            let inLongRest = (t >= 3000 && t < 3900)
            let inMicroRest = (t < 3000 && t.truncatingRemainder(dividingBy: 1200) >= 1180)
            let working = !(inLongRest || inMicroRest)
            if inLongRest { T = 0; Tm = 0 }
            else if inMicroRest { Tm = 0 }
            else { T += 1.0 / 60; Tm += 1.0 / 60; total += 1.0 / 60 }
            let cam: Camera? = working ? Camera(rate: 6, gap: 9, cm: 42) : nil
            let input = makeInput(at: t, working: working, camera: cam,
                                  continuous: T, micro: Tm, total: total)
            last = tracker.update(input: input)
        }
        let reduction = last?.reductionPercentage ?? -1
        print("  軽減率 = \(String(format: "%.1f", reduction))%（参考: Python試算 約35%）")
        r.check(tracker.history.count == 8, "履歴は15分間隔で8点（0,15,…,105分）: \(tracker.history.count)")
        r.check(reduction > 10 && reduction < 70, "軽減率が妥当な範囲（10〜70%）")
        if let p = tracker.latestPoint {
            r.check(p.noBreakScore > p.actualScore, "終了時点で 休みなし > 実測")
        }
        if let first = tracker.history.first, let lastPoint = tracker.history.last {
            r.check(abs(first.actualScore - first.noBreakScore) < 1e-9, "休憩前は2本の線が一致")
            r.check(lastPoint.noBreakScore - lastPoint.actualScore > 5, "休憩後は2本の線が乖離")
        }
    }

    // ── 日付切替 ──
    private static func testDayRollover(_ r: Reporter) {
        print("[日付切替] 暦日の変化 / totalWorkMinutes の減少 / 不正値のスキップ")
        let tracker = EyeStrainRecoveryTracker(isDemoMode: false, calendar: utc)
        let dayCam = Camera(rate: 8, gap: 7, cm: 46)
        let freshCam = Camera(rate: 14, gap: 3, cm: 55)
        for s in 0..<1800 {
            let m = Double(s) / 60
            tracker.update(input: makeInput(at: Double(s), working: true, camera: dayCam,
                                            continuous: m, micro: m, total: m))
        }
        r.check(tracker.history.count == 2, "30分で履歴2点（0分・15分）: \(tracker.history.count)")

        // 不正値（NaN）→ スキップ
        let before = tracker.history.count
        let bad = tracker.update(input: makeInput(at: 1800, working: true, camera: dayCam,
                                                  continuous: Double.nan, micro: 0, total: 30))
        r.check(bad.didSkipStep && tracker.history.count == before, "作業時計がNaNのステップは累積・保存をスキップ")

        // 翌日の最初の入力 → 暦日が変わった
        let next = tracker.update(input: makeInput(at: 0, day: 86_400, working: true, camera: freshCam,
                                                   continuous: 0, micro: 0, total: 0))
        r.check(next.didStartNewDay, "暦日が変わると新しい日を開始")
        r.check((next.finishedDaySummary?.history.count ?? 0) >= 2, "前日分のサマリーが返る")
        r.check(tracker.history.count == 1 && tracker.reductionPercentage == 0, "履歴・累積がリセットされ、初回ステップのみ保存")

        // 同じ日の中で totalWorkMinutes が減少
        for s in 1..<60 {
            tracker.update(input: makeInput(at: Double(s), day: 86_400, working: true, camera: freshCam,
                                            continuous: Double(s) / 60, micro: Double(s) / 60, total: 100))
        }
        let dec = tracker.update(input: makeInput(at: 60, day: 86_400, working: true, camera: freshCam,
                                                  continuous: 1, micro: 1, total: 50))
        r.check(dec.didStartNewDay, "totalWorkMinutes が前回より減少したら新しい日として扱う")
    }

    // ── デモモード（20倍速）: 複合悪化 → 休憩 → 良い姿勢で復帰 ──
    //   0〜60秒 : 4回/分・無瞬目11秒・34cm（複合悪化）
    //   60〜90秒: 休憩（isWorking = false）
    //   90〜150秒: 12回/分・4秒・56cm で復帰
    //   scalesInputClocks == false の場合は、別モジュールが圧縮済みの時計（×20）を渡す想定で検証する。
    private static func testDemoMode(scalesInputClocks: Bool, _ r: Reporter) {
        print("[デモモード] scalesInputClocks = \(scalesInputClocks)（1秒間隔保存・時間軸の一致）")
        let k = scalesInputClocks ? 1.0 : 20.0
        let tracker = EyeStrainRecoveryTracker(isDemoMode: true, scalesInputClocks: scalesInputClocks, calendar: utc)

        // 参照: 仮想入力を手で組み立てて、単体の評価器に流す（二重掛け・ズレの検出用）
        let reference = EyeStrainEvaluator(isDemoMode: true)
        reference.scalesInputClocks = scalesInputClocks

        var totalReal = 0.0
        var referenceScore = 0.0
        for s in 0..<150 {
            let t = Double(s)
            let working = !(t >= 60 && t < 90)
            var cam: Camera? = nil
            if t < 60 {
                cam = Camera(rate: 4, gap: 11, cm: 34)
            } else if working {
                cam = Camera(rate: 12, gap: 4, cm: 56)
            }
            let clock: Double = (t < 60) ? t / 60 : (t < 90 ? 0 : (t - 90) / 60)
            if working { totalReal += 1.0 / 60 }

            tracker.update(input: makeInput(at: t, working: working, camera: cam,
                                            continuous: clock * k, micro: clock * k, total: totalReal * k))

            var ref = EyeMetricsInput()
            ref.timestamp = base.addingTimeInterval(t)
            ref.isWorking = true
            if working, let c = cam {
                ref.blinkRatePerMin = c.rate; ref.secondsSinceLastBlink = c.gap; ref.distanceCm = c.cm
            } else {
                ref.blinkRatePerMin = 7; ref.secondsSinceLastBlink = 8; ref.distanceCm = 48     // 休憩中は平均値
            }
            let elapsedMinutes = t / 60 * k                       // 休みなし＝経過時間をそのまま作業時間に
            ref.continuousWorkMinutes = elapsedMinutes
            ref.minutesSinceMicroBreak = elapsedMinutes
            ref.totalWorkMinutes = elapsedMinutes
            referenceScore = reference.evaluate(input: ref) ?? -1
        }

        let reduction = tracker.reductionPercentage
        print("  軽減率 = \(String(format: "%.1f", reduction))%（参考: Python試算 約29%）")
        r.check(tracker.history.count == 150, "履歴は1秒間隔で150点: \(tracker.history.count)")
        r.check(reduction > 10 && reduction < 60, "軽減率が妥当な範囲（10〜60%）")
        if let p = tracker.latestPoint {
            r.check(abs(p.noBreakScore - referenceScore) < 1e-9,
                    "仮想ラインが参照評価器と一致（時間軸の二重掛けなし）")
            r.check(p.actualScore < p.noBreakScore, "休憩＋良姿勢で 実測 < 休みなし")
        }
        if tracker.history.count > 75 {
            let during = tracker.history[75]
            r.check(during.noBreakScore > 25, "休憩中も仮想ラインは下がらない（平均値入力＋作業時計の加算）")
        }
    }
}

#endif
