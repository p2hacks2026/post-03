import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

/// iPhoneRootViewが1つ保持し、ホームとレポートで取得結果を共有する。
/// 前回比はFirestoreに書き込まず、最新2件を読み込んだ時点で計算する。
@MainActor
final class SessionHistory: ObservableObject {
    /// 読み込み状態。loadedには最新の記録と、2件そろった場合の前回比が入る。
    @Published private(set) var state: LoadState = .loading
    /// iPhoneRootViewの読み込みタスクを再実行するための値。画面からはreload()を呼ぶ。
    @Published private(set) var reloadCount = 0

    enum LoadState {
        case loading
        case signedOut
        case empty
        case failed
        case loaded(latest: Session, comparison: Comparison?)
    }

    /// ホームとレポートが参照する共通の前回比。比較できる2件がそろうまではnil。
    var comparison: Comparison? {
        guard case .loaded(_, let comparison) = state else { return nil }
        return comparison
    }

    /// 手動更新やエラー時の再試行から呼ぶ。取得はiPhoneRootViewのタスクが行う。
    func reload() {
        reloadCount += 1
    }

    /// 終了日時が新しい2セッションについて「今回 − 前回」を項目ごとに保持する。
    struct Comparison {
        let blinkRate: Change
        let proximity: Change
        /// セッション内の最長連続作業時間の差。個々の休憩間の作業区間はまだ比較していない。
        let continuousWork: Change

        init(latest: Session, previous: Session) {
            blinkRate = Change(latest: latest.blinksPerMinute, previous: previous.blinksPerMinute,
                               unit: "回/分", digits: 1)
            proximity = Change(latest: latest.averageProximityRatio, previous: previous.averageProximityRatio,
                               unit: "倍", digits: 2)
            continuousWork = Change(latest: latest.longestWorkMinutes, previous: previous.longestWorkMinutes,
                                    unit: "分", digits: 1)
        }
    }

    struct Change {
        private let value: Double?
        private let unit: String
        private let digits: Int

        init(latest: Double?, previous: Double?, unit: String, digits: Int) {
            self.unit = unit
            self.digits = digits
            if let latest, let previous {
                let scale = pow(10.0, Double(digits))
                value = ((latest - previous) * scale).rounded() / scale
            } else {
                value = nil
            }
        }

        /// ホームの矢印に使うSF Symbol名。表示上の差がゼロ、または比較できなければminus。
        var arrow: String {
            guard let value, value != 0 else { return "minus" }
            return value > 0 ? "arrow.up" : "arrow.down"
        }

        /// 矢印と並べるための符号なしの値と単位。比較できなければ「—」。
        var magnitude: String {
            guard let value else { return "—" }
            let number = abs(value).formatted(.number.precision(.fractionLength(0...digits)))
            return "\(number) \(unit)"
        }

        /// レポートのテキスト用に、増減の符号と単位を含めた表示。
        var signedText: String {
            guard let value, value != 0 else { return magnitude }
            return (value > 0 ? "+" : "−") + magnitude
        }
    }

    /// FirestoreのsessionSummariesから読み込む1セッション分の集計値。
    struct Session {
        let endedAt: Date
        let blinkCount: Int
        /// 休憩を除いた作業時間の合計（秒）。
        let workSeconds: Int
        /// 基準姿勢の顔の幅に対する平均倍率。距離のcm値は保持していない。
        let averageProximityRatio: Double?
        let longestWorkSeconds: Int?

        /// 瞬きの総数を作業時間で割った回/分。作業時間が0秒ならnil。
        var blinksPerMinute: Double? {
            guard workSeconds > 0 else { return nil }
            return Double(blinkCount) * 60 / Double(workSeconds)
        }

        /// セッション内で最も長い連続作業区間を分に換算する。
        var longestWorkMinutes: Double? {
            longestWorkSeconds.map { Double($0) / 60 }
        }

        init?(data: [String: Any]) {
            guard data["isTest"] as? Bool != true,
                  let endedAt = data["endedAt"] as? Timestamp,
                  let blinkCount = data["blinkCount"] as? Int,
                  let workSeconds = data["totalWorkSeconds"] as? Int else { return nil }
            self.endedAt = endedAt.dateValue()
            self.blinkCount = blinkCount
            self.workSeconds = workSeconds
            let ratio = (data["proximity"] as? [String: Any])?["averageRatio"] as? Double
            averageProximityRatio = ratio.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            longestWorkSeconds = data["longestContinuousWorkSeconds"] as? Int
        }
    }

    /// ログイン中のUID配下から、テスト記録を除いた最新2件を終了日時順で取得する。
    /// テスト記録などで2件そろわなければ、次のページも確認する。
    func loadLatest() async {
        guard FirebaseApp.app() != nil else {
            state = .failed
            return
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            state = .signedOut
            return
        }

        state = .loading
        let query = Firestore.firestore()
            .collection("users").document(uid)
            .collection("sessionSummaries")
            .order(by: "endedAt", descending: true)
            .limit(to: 20)
        var page = query
        var sessions: [Session] = []

        do {
            while !Task.isCancelled {
                let snapshot = try await page.getDocuments()
                guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
                sessions.append(contentsOf: snapshot.documents.lazy.compactMap { Session(data: $0.data()) }
                    .prefix(2 - sessions.count))
                if sessions.count == 2 {
                    state = .loaded(latest: sessions[0], comparison: Comparison(latest: sessions[0], previous: sessions[1]))
                    return
                }
                guard snapshot.documents.count == 20, let last = snapshot.documents.last else {
                    state = sessions.first.map { .loaded(latest: $0, comparison: nil) } ?? .empty
                    return
                }
                page = query.start(afterDocument: last)
            }
        } catch {
            guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
            state = .failed
        }
    }
}
