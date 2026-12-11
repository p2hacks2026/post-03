// Macで計測した瞬きや休憩を、あとから保存・集計できる形にまとめる。
import Foundation

/// 「開始」から「停止」までの1回分の計測。途中で休憩しても同じセッションを使う。
nonisolated struct MeasurementSession: Codable, Sendable {
    /// 計測開始時に発行するID。同じ日の複数回の計測を区別する。
    let id: UUID

    /// 「開始」を押して計測が始まった日時。
    let startedAt: Date

    /// 計測開始時のタイムゾーン。日付や15分枠の境界を決めるときに使う。
    let timeZoneID: String

    /// 「停止」で計測が終わった日時。計測中や休憩中は nil。
    var endedAt: Date? = nil

    /// このセッション終了時点の、指定日の累計実作業秒数。旧JSONでは nil。
    var dailyCumulativeWorkDayKey: String? = nil
    var dailyCumulativeWorkSeconds: Int? = nil

    /// 最後の10分以上の休憩以降に積算した実作業秒数。旧JSONでは nil。
    var continuousWorkSecondsSinceLongBreak: Int? = nil

    /// 最後に20秒以上の休憩を終えた時刻。
    var lastQualifyingBreakEndedAt: Date? = nil

    /// セッション中の出来事。例として、10:01の瞬き、10:10の休憩開始、10:15の再開を入れる。
    var events: [MeasurementEvent] = []
}

nonisolated struct MeasurementEvent: Codable, Sendable {
    /// 出来事が起きた日時。瞬きの回数を日別や15分ごとに数えるときに使う。
    let occurredAt: Date

    /// 何が起きたか。下の MeasurementEventKind で表す。
    let kind: MeasurementEventKind

    /// 顔の幅を基準姿勢での幅で割った倍率。基準比のサンプルにだけ入る。
    var proximityRatio: Double? = nil

    /// 顔と画面との距離の目安（cm）。距離計算ができないサンプルでは nil。
    var proximityDistanceCm: Double? = nil
}

nonisolated enum MeasurementEventKind: String, Codable, Sendable {
    /// 瞬きが1回確定した。
    case blink
    /// 「休憩」を押した。
    case breakStarted
    /// 「再開」を押した。休憩中に計測を停止したときも、その時刻で休憩を閉じる。
    case breakEnded

    /// 両目を初めて検出した、または未計測のあとに両目を再検出した。
    case trackingRestored
    /// 両目を検出できなくなった。ここから再検出までは未計測の区間になる。
    case trackingLost

    /// 計測中に取得した、基準姿勢に対する顔の幅の倍率。
    case proximitySample
    /// 距離計測側で、顔が画面に近づいたと判定した。
    case proximityStarted
    /// 距離計測側で、顔が基準の位置に戻ったと判定した。
    case proximityEnded
}

nonisolated struct NotificationEventRecord: Codable, Identifiable, Sendable {
    let id: UUID
    let sessionID: UUID?
    let shownAt: Date
    let timeZoneIdentifier: String
    let mode: String
    let notificationType: String
    var context: NotificationEventContext
    var outcome: NotificationEventOutcome?
    var feedback: NotificationTimingFeedback?
}

nonisolated struct NotificationEventContext: Codable, Sendable {
    var fatigueScore: Double?
    var fatigueDelta60s: Double?
    var continuousWorkSeconds: Int
    var secondsSinceLastInput: Int
    var secondsSinceLastNotification: Int?
    var secondsSinceLastSnooze: Int?
    var secondsSinceLastBreak: Int
    var snoozesThisEpisode: Int
}

nonisolated struct NotificationEventOutcome: Codable, Sendable {
    let kind: Kind
    let occurredAt: Date
    var snoozeReason: SnoozeReason?

    enum Kind: String, Codable, Sendable {
        case breakStarted = "break_started"
        case snoozed
        case noResponse = "no_response"
    }
}

nonisolated struct NotificationTimingFeedback: Codable, Sendable {
    let rating: Rating
    let occurredAt: Date

    enum Rating: String, Codable, Sendable {
        case justRight = "just_right"
        case tooEarly = "too_early"
        case tooLate = "too_late"
    }
}
