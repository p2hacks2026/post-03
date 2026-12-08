
//
//  EyeStrainEvaluator.swift
//  Bl!nk — 目の疲労度（負担リスク）総合スコア（0〜100）
//
//  依存: Foundation のみ
//
//  ■ 責務
//    1Hz で計測データを受け取り、内部で「重みの動的再正規化・相乗リスク補正・疲労ストックの蓄積/回復・平滑化」を
//    行い、**総合スコア（Double?: 0.0〜100.0）だけ**を返す。
//    個別スコア・原因フラグは外に出さない。
//
//  ■ このクラスがやらないこと（別モジュールの責務）
//    PC操作の監視と在席/離席の判定（結果が isWorking として渡される）、通知タイミング制御、
//    集中モード判定、クールダウン、ヒステリシス、Mac画面調整コマンドの生成。
//
//  ■ 本スコアは医学的な診断値ではなく、行動・環境に基づくリスク推定値です。
//
//  ■ 根拠区分:  [公的] 公的基準に根拠 / [公的→仮説] 公的基準を点数へ写像 / [仮説] プロダクト初期値（要調整）
//
//  ■ 呼び出し規約: 単一のシリアルキューから 1Hz 前後で evaluate を呼ぶ（スレッドセーフではない）。
//
import Foundation

// MARK: - 入力

struct EyeMetricsInput {
    /// 計測時刻。dt の算出に使う。
    var timestamp: Date = Date()

    /// 別モジュールの在席判定。true=作業中 / false=休憩中（離席）。
    /// ※ true のままカメラ指標だけ欠損する場合は「別画面視聴・よそ見」として扱う（休憩とは見なさない）。
    var isWorking: Bool = true

    // --- カメラ由来（欠損は nil または低信頼度で渡す）---
    var blinkRatePerMin: Double? = nil          // 直近60秒窓の瞬目回数
    var secondsSinceLastBlink: Double? = nil    // 無瞬目時間（秒）
    var blinkConfidence: Double = 1.0           // 0...1

    var distanceCm: Double? = nil               // 顔と画面の推定距離（cm）
    var distanceConfidence: Double = 1.0        // 0...1

    // --- 作業時計（別モジュール管理。分）---
    var continuousWorkMinutes: Double = 0       // T      : 連続作業（10〜15分の作業休止でリセット）
    var minutesSinceMicroBreak: Double = 0      // Tmicro : 小休止（20秒以上）からの経過
    var totalWorkMinutes: Double = 0            // Ttotal : その日の累積作業時間（休憩ではリセットしない）
}

// MARK: - 評価クラス

final class EyeStrainEvaluator {

    // ─────────────────────────────────────────────
    // MARK: 実行モード
    // ─────────────────────────────────────────────

    /// true: 時間圧縮デモ。疲労ストックの蓄積/回復と休憩経過を demoTimeScale 倍速で進める。
    /// また scalesInputClocks == true の間は、入力の作業時計（T, Tmicro, Ttotal）も demoTimeScale 倍して評価する。
    /// （別モジュール側がすでにデモ用に時計を圧縮している場合は scalesInputClocks = false にすること）
    var isDemoMode: Bool
    var demoTimeScale: Double = 20
    var scalesInputClocks: Bool = true

    // ─────────────────────────────────────────────
    // MARK: パラメータ
    // ─────────────────────────────────────────────

    struct Params {
        // 重み（合計1。カメラ欠損時は有効な指標だけで再正規化）
        var weightBlink = 0.35                  // [仮説]
        var weightDistance = 0.25               // [仮説]
        var weightTime = 0.25                   // [仮説] 連続作業＋小休止
        var weightDaily = 0.15                  // [仮説] 1日の総作業時間

        // 瞬き
        var rateNormal = 15.0                   // [公的→仮説] 通常10〜20回/分 → 15回/分以上は0点
        var rateTypicalPC = 7.0                 // [公的] PC注視時 約7回/分 → 0.5
        var rateSevere = 3.0                    // [仮説] → 0.9
        var gapStart = 6.0                      // [公的→仮説] 7回/分の平均間隔8.6秒。6秒から立ち上がり
        var gapFull = 12.0                      // [公的→仮説] 10秒前後で角膜光学歪みが増大 → 12秒で最大
        var blinkRateMix = 0.6                  // [仮説]
        var blinkGapMix = 0.4                   // [仮説]

        // 距離
        var distanceStandard = 50.0             // [公的] 標準視距離50cm（最適60cm）
        var distanceLimit = 40.0                // [公的] 下限40cm（厚労省2019）
        var scoreAtLimit = 0.35                 // [仮説]
        var saturationCm = 6.0                  // [仮説] 40cm未満の急上昇の速さ
        var distanceDwellSeconds = 3.0          // [仮説] 40cm未満が3秒続いてから反映

        // 連続作業・小休止
        var contSoft = 20.0                     // [公的] 20-20-20ルール
        var contLimit = 60.0                    // [公的] 一連続作業は1時間以内（厚労省2019）
        var contHard = 90.0                     // [仮説]
        var contAtSoft = 0.1                    // [仮説]
        var contAtLimit = 0.8                   // [仮説]
        var microStart = 15.0                   // [公的→仮説] 20分間隔の手前から立ち上がり
        var microFull = 30.0                    // [公的] 連続注視は30分が限度
        var timeContMix = 0.6                   // [仮説]
        var timeMicroMix = 0.4                  // [仮説]

        // 1日の総作業時間 [分, 点] の折れ線
        //   120分:0.10 / 240分:0.45 / 300分:0.65 / 360分:0.78 / 480分:1.0
        //   [公的] 4〜5時間超で疲労が急増、1日300分以内が望ましい（厚労省ガイドライン解説）
        //   [公的] 平日8時間以上のデジタル視聴で眼症状の悪化が顕著（ロート製薬2026）
        var dailyPoints: [(Double, Double)] = [(0, 0), (120, 0.10), (240, 0.45), (300, 0.65), (360, 0.78), (480, 1.0)]

        // 相乗リスク補正  R = base × (1 + Σ k·Si·Sj)  [仮説]
        var synBlinkDistance = 0.35             // 「近づいて凝視」が最大
        var synBlinkTime = 0.20
        var synDistanceTime = 0.10
        var synTimeDaily = 0.15                 // 長い連続作業 × 長い1日

        // カメラ指標の欠損フェード（実秒）。欠損は即除外せず、30秒かけて重みを0にする（一瞬のよそ見で値が跳ねない）
        var fadeInSeconds = 3.0                 // [仮説]
        var fadeOutSeconds = 30.0               // [仮説]（0にすると即時除外）
        var minConfidence = 0.5                 // [仮説] 未満は「欠損」扱い

        // 平滑化・疲労ストック
        var loadTau = 10.0                      // [仮説] 瞬時負担 R の EMA 時定数（実秒）
        var loadTauDemo = 3.0
        var fatigueRiseTau = 360.0              // [仮説] 上昇の時定数 6分 / g（g = 1 + Sdaily。総作業が長いほど立ち上がりが早い）
        var fatigueFallTau = 1200.0             // [仮説] 作業中の下降（姿勢・瞬きの改善）20分
        var outputWeightLoad = 0.35             // [仮説] 出力 = 0.35·R + 0.65·F（即時性と蓄積のバランス）
        var outputWeightFatigue = 0.65

        // 休憩中の回復（isWorking == false）
        var microBreakSeconds = 20.0            // [公的] 20秒の小休止
        var microBreakRelief = 3.0              // [仮説] −3点（一回）
        var longBreakSeconds = 600.0            // [公的] 10〜15分の作業休止の下限
        var longBreakRelief = 8.0               // [仮説] −8点（一回）
        var restFatigueTau = 900.0              // [仮説] 疲労ストックの指数減衰 15分
        var restLoadTau = 45.0                  // [仮説] 瞬時負担は休憩に入ると急速に消える

        var maxWorkDt = 5.0                     // 作業中の dt 上限（tick欠落の丸め）
        var maxRestDt = 3600.0                  // 休憩中の dt 上限（スリープ復帰等で長い休憩を許容）
    }

    var params = Params()

    // ─────────────────────────────────────────────
    // MARK: 内部状態
    // ─────────────────────────────────────────────

    private var lastTimestamp: Date?
    private var smoothedLoad: Double?           // R の EMA（0〜100）
    private var fatigue: Double = 0             // 疲労ストック F（0〜100）

    private var isInWorkState = true
    private var restSeconds: Double = 0         // 行動時間軸（デモ時は圧縮）
    private var microReliefApplied = false
    private var longReliefApplied = false

    private var fadeBlink: Double = 0           // 0...1（1 = 完全に有効、0 = 除外）
    private var fadeDistance: Double = 0
    private var heldBlinkScore: Double = 0      // 欠損フェード中に使う直近の有効値
    private var heldDistanceScore: Double = 0

    private var rateWindow: [Double] = []       // 瞬目回数の中央値フィルタ(3)
    private var distanceWindow: [Double] = []   // 距離の中央値フィルタ(5)
    private var distanceEMA: Double?
    private var closeSince: Date?

    init(isDemoMode: Bool = false) {
        self.isDemoMode = isDemoMode
    }

    func reset() {
        lastTimestamp = nil
        smoothedLoad = nil
        fatigue = 0
        isInWorkState = true
        restSeconds = 0
        microReliefApplied = false
        longReliefApplied = false
        fadeBlink = 0
        fadeDistance = 0
        heldBlinkScore = 0
        heldDistanceScore = 0
        rateWindow.removeAll()
        resetDistanceFilter()
    }

    // ─────────────────────────────────────────────
    // MARK: 公開API
    // ─────────────────────────────────────────────

    /// 疲れの総合スコア（0.0〜100.0）。
    /// 作業時計の入力が不正（NaN・負値）で計算できないときだけ nil（状態は更新しない）。
    func evaluate(input: EyeMetricsInput) -> Double? {
        let clocks = [input.continuousWorkMinutes, input.minutesSinceMicroBreak, input.totalWorkMinutes]
        guard clocks.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }

        let rawDt: Double
        if let last = lastTimestamp {
            rawDt = max(0, input.timestamp.timeIntervalSince(last))
        } else {
            rawDt = 0
        }
        lastTimestamp = input.timestamp
        let scale = isDemoMode ? max(1, demoTimeScale) : 1

        if input.isWorking {
            return stepWorking(input, dt: min(rawDt, params.maxWorkDt), scale: scale)
        } else {
            return stepResting(dt: min(rawDt, params.maxRestDt), scale: scale)
        }
    }

    // ─────────────────────────────────────────────
    // MARK: 休憩中（isWorking == false）
    // ─────────────────────────────────────────────

    private func stepResting(dt: Double, scale: Double) -> Double {
        let p = params
        if isInWorkState {
            isInWorkState = false
            restSeconds = 0
            microReliefApplied = false
            longReliefApplied = false
        }
        let dtSim = dt * scale
        restSeconds += dtSim

        // 休憩経過時間に応じた回復
        if !microReliefApplied && restSeconds >= p.microBreakSeconds {
            microReliefApplied = true
            fatigue = max(0, fatigue - p.microBreakRelief)
        }
        if !longReliefApplied && restSeconds >= p.longBreakSeconds {
            longReliefApplied = true
            fatigue = max(0, fatigue - p.longBreakRelief)
        }
        fatigue *= exp(-dtSim / p.restFatigueTau)
        if let r = smoothedLoad { smoothedLoad = r * exp(-dtSim / p.restLoadTau) }

        // 復帰後はカメラ指標を再度フェードインさせ、距離フィルタも作り直す
        fadeBlink = 0
        fadeDistance = 0
        rateWindow.removeAll()
        resetDistanceFilter()

        return output()
    }

    // ─────────────────────────────────────────────
    // MARK: 作業中（isWorking == true）
    // ─────────────────────────────────────────────

    private func stepWorking(_ input: EyeMetricsInput, dt: Double, scale: Double) -> Double {
        let p = params
        if !isInWorkState {
            isInWorkState = true
            restSeconds = 0
        }

        // 作業時計（デモ時は圧縮）
        let clockScale = (isDemoMode && scalesInputClocks) ? scale : 1
        let contMin = input.continuousWorkMinutes * clockScale
        let microMin = input.minutesSinceMicroBreak * clockScale
        let totalMin = input.totalWorkMinutes * clockScale

        // --- カメラ指標の有効性。欠損は「休憩」とも「0点」とも見なさず、重みを除外へ向けてフェードする ---
        var blinkValid = false
        if let rate = input.blinkRatePerMin, let gap = input.secondsSinceLastBlink,
           rate.isFinite, gap.isFinite, rate >= 0, gap >= 0,
           input.blinkConfidence >= p.minConfidence {
            blinkValid = true
            let smoothedRate = medianPush(&rateWindow, rate, limit: 3)
            heldBlinkScore = blinkScore(rate: smoothedRate, gap: gap)
        }
        var distanceValid = false
        if let d = input.distanceCm, d.isFinite, d > 0, input.distanceConfidence >= p.minConfidence {
            distanceValid = true
            heldDistanceScore = distanceScore(smoothDistance(d, now: input.timestamp))
        }
        fadeBlink = stepFade(fadeBlink, valid: blinkValid, dt: dt)
        fadeDistance = stepFade(fadeDistance, valid: distanceValid, dt: dt)

        // --- 指標スコア（0...1）---
        let sBlink = heldBlinkScore * fadeBlink
        let sDistance = heldDistanceScore * fadeDistance
        let sTime = timeScore(contMin: contMin, microMin: microMin)
        let sDaily = dailyScore(totalMin: totalMin)

        // --- 動的重み再正規化（欠損指標の重み = 0 → 残りで正規化）---
        let wB = p.weightBlink * fadeBlink
        let wD = p.weightDistance * fadeDistance
        let wT = p.weightTime
        let wL = p.weightDaily
        let wSum = wB + wD + wT + wL                    // wT + wL > 0 なので常に正
        let base = 100 * (wB * heldBlinkScore + wD * heldDistanceScore + wT * sTime + wL * sDaily) / wSum

        // --- 相乗リスク補正（有効な指標どうしの組み合わせのみ効く）---
        let synergy = 1
            + p.synBlinkDistance * sBlink * sDistance
            + p.synBlinkTime * sBlink * sTime
            + p.synDistanceTime * sDistance * sTime
            + p.synTimeDaily * sTime * sDaily
        let load = min(100, base * synergy)

        // --- 平滑化（瞬時負担 R の EMA）---
        let tau = isDemoMode ? p.loadTauDemo : p.loadTau
        if let prev = smoothedLoad {
            let a = 1 - exp(-dt / max(0.5, tau))
            smoothedLoad = prev + a * (load - prev)
        } else {
            smoothedLoad = load
        }
        let rs = smoothedLoad ?? load

        // --- 疲労ストック F: R に向かう非対称の一次遅れ。
        //     上昇は速く（総作業時間が長いほどさらに速く）、下降は遅い ---
        let g = 1 + sDaily
        let dtSim = dt * scale
        let tauF = (rs > fatigue) ? p.fatigueRiseTau / g : p.fatigueFallTau
        fatigue += (rs - fatigue) * (1 - exp(-dtSim / tauF))
        fatigue = BlinkClamp.clamp(fatigue, 0, 100)

        return output()
    }

    // ─────────────────────────────────────────────
    // MARK: 出力
    // ─────────────────────────────────────────────

    private func output() -> Double {
        let p = params
        return BlinkClamp.clamp(p.outputWeightLoad * (smoothedLoad ?? 0) + p.outputWeightFatigue * fatigue, 0, 100)
    }

    // ─────────────────────────────────────────────
    // MARK: 指標スコア
    // ─────────────────────────────────────────────

    /// 瞬き: 0.6·Srate + 0.4·Sgap
    ///   Srate: 15回/分以上=0 → 7回/分=0.5 → 3回/分=0.9 → それ未満=1.0
    ///   Sgap : 6秒=0 → 12秒=1.0（線形）
    private func blinkScore(rate: Double, gap: Double) -> Double {
        let p = params
        let sRate: Double
        if rate >= p.rateNormal {
            sRate = 0
        } else if rate >= p.rateTypicalPC {
            sRate = BlinkClamp.lerp(rate, p.rateNormal, p.rateTypicalPC, 0, 0.5)
        } else if rate >= p.rateSevere {
            sRate = BlinkClamp.lerp(rate, p.rateTypicalPC, p.rateSevere, 0.5, 0.9)
        } else {
            sRate = 1.0
        }
        let sGap = BlinkClamp.clamp((gap - p.gapStart) / (p.gapFull - p.gapStart), 0, 1)
        return p.blinkRateMix * sRate + p.blinkGapMix * sGap
    }

    /// 距離: 50cm以上=0 → 40cm=0.35 → 40cm未満は指数飽和（35cm:0.72 / 30cm:0.88 / 25cm:0.95）
    private func distanceScore(_ d: Double) -> Double {
        let p = params
        if d >= p.distanceStandard { return 0 }
        if d > p.distanceLimit {
            return BlinkClamp.lerp(d, p.distanceStandard, p.distanceLimit, 0, p.scoreAtLimit)
        }
        return p.scoreAtLimit + (1 - p.scoreAtLimit) * (1 - exp(-(p.distanceLimit - d) / p.saturationCm))
    }

    /// 連続作業・小休止: 0.6·Scont + 0.4·Smicro
    ///   Scont : 20分=0.1 → 60分=0.8 → 90分=1.0
    ///   Smicro: 15分で立ち上がり、30分で1.0（20-20-20の目安を過ぎるほど上昇）
    private func timeScore(contMin: Double, microMin: Double) -> Double {
        let p = params
        let sCont: Double
        if contMin <= p.contSoft {
            sCont = p.contAtSoft * contMin / p.contSoft
        } else if contMin <= p.contLimit {
            sCont = BlinkClamp.lerp(contMin, p.contSoft, p.contLimit, p.contAtSoft, p.contAtLimit)
        } else if contMin <= p.contHard {
            sCont = BlinkClamp.lerp(contMin, p.contLimit, p.contHard, p.contAtLimit, 1.0)
        } else {
            sCont = 1.0
        }
        let sMicro = BlinkClamp.clamp((microMin - p.microStart) / (p.microFull - p.microStart), 0, 1)
        return p.timeContMix * sCont + p.timeMicroMix * sMicro
    }

    /// 1日の総作業時間: 折れ線補間（0,0)→(120,0.10)→(240,0.45)→(300,0.65)→(360,0.78)→(480,1.0)
    private func dailyScore(totalMin: Double) -> Double {
        let pts = params.dailyPoints
        guard let first = pts.first, let last = pts.last else { return 0 }
        if totalMin <= first.0 { return first.1 }
        if totalMin >= last.0 { return last.1 }
        for i in 1..<pts.count where totalMin <= pts[i].0 {
            return BlinkClamp.lerp(totalMin, pts[i - 1].0, pts[i].0, pts[i - 1].1, pts[i].1)
        }
        return last.1
    }

    // ─────────────────────────────────────────────
    // MARK: 前処理
    // ─────────────────────────────────────────────

    private func stepFade(_ fade: Double, valid: Bool, dt: Double) -> Double {
        let p = params
        if valid {
            return min(1, fade + (p.fadeInSeconds > 0 ? dt / p.fadeInSeconds : 1))
        }
        return max(0, fade - (p.fadeOutSeconds > 0 ? dt / p.fadeOutSeconds : 1))
    }

    private func medianPush(_ window: inout [Double], _ value: Double, limit: Int) -> Double {
        window.append(value)
        if window.count > limit { window.removeFirst() }
        return window.sorted()[window.count / 2]
    }

    /// 距離: 中央値(5) → EMA(0.15) → 40cm未満が3秒続くまでは 40cm として扱う（一瞬の前のめり対策）。回復側は即時。
    private func smoothDistance(_ raw: Double, now: Date) -> Double {
        let p = params
        let median = medianPush(&distanceWindow, raw, limit: 5)
        let d: Double
        if let prev = distanceEMA { d = 0.15 * median + 0.85 * prev } else { d = median }
        distanceEMA = d
        if d < p.distanceLimit {
            if closeSince == nil { closeSince = now }
            if let since = closeSince, now.timeIntervalSince(since) < p.distanceDwellSeconds {
                return p.distanceLimit
            }
        } else {
            closeSince = nil
        }
        return d
    }

    private func resetDistanceFilter() {
        distanceWindow.removeAll()
        distanceEMA = nil
        closeSince = nil
    }
}

// MARK: - 数学ユーティリティ（他ファイルとの名前衝突を避けるため専用 enum）

private enum BlinkClamp {
    static func clamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
        return min(max(x, lo), hi)
    }

    /// 区分線形補間。x0 > x1 でも可。範囲外は端点に飽和。
    static func lerp(_ x: Double, _ x0: Double, _ x1: Double, _ y0: Double, _ y1: Double) -> Double {
        guard x1 != x0 else { return y0 }
        let t = clamp((x - x0) / (x1 - x0), 0, 1)
        return y0 + (y1 - y0) * t
    }
}

// MARK: - 使用例
//
//  let evaluator = EyeStrainEvaluator(isDemoMode: false)      // ステージでは true
//
//  // 毎秒
//  let input = EyeMetricsInput(timestamp: Date(),
//                              isWorking: activity.isWorking,                       // 別モジュールの在席判定
//                              blinkRatePerMin: blink.rate, secondsSinceLastBlink: blink.gap,
//                              blinkConfidence: blink.confidence,
//                              distanceCm: prox.cm, distanceConfidence: prox.confidence,
//                              continuousWorkMinutes: session.continuous,
//                              minutesSinceMicroBreak: session.sinceMicro,
//                              totalWorkMinutes: session.totalToday)
//  if let score = evaluator.evaluate(input: input) { /* 0.0〜100.0 */ }
//
//  // 別画面視聴（操作は続いているがカメラが顔を捉えられない）:
//  //   isWorking = true のまま blinkRatePerMin / distanceCm を nil（または信頼度<0.5）で渡すだけでよい。
//  //   30秒かけて瞬き・距離の重みが0になり、連続作業・小休止・1日の総作業時間だけで再正規化されて算出が続く。
