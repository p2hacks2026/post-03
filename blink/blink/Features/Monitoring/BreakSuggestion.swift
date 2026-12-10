#if os(macOS)
import Foundation

struct BreakSuggestion: Identifiable, Equatable {
    enum Category {
        case eyes, body, weekend

        var title: String {
            switch self {
            case .eyes: "目を休める休憩"
            case .body: "体をほぐす休憩"
            case .weekend: "休日のリフレッシュ"
            }
        }
    }

    let id: String
    let category: Category
    let duration: String
    let action: String
    let note: String

    private static let previousIDKey = "lastBreakSuggestionID"

    static func shuffled(now: Date = .now) -> BreakSuggestion {
        let calendar = Calendar.current
        let weekday = calendar.component(.weekday, from: now)
        let source = (weekday == 1 || weekday == 7) ? weekendSuggestions : weekdaySuggestions
        let previousID = UserDefaults.standard.string(forKey: previousIDKey)
        let candidates = source.filter { $0.id != previousID }
        var suggestion = candidates.randomElement() ?? source[0]

        if suggestion.id == "close-eyes-random" {
            let seconds = Int.random(in: 7...20)
            suggestion = BreakSuggestion(
                id: suggestion.id,
                category: suggestion.category,
                duration: "\(seconds)秒",
                action: suggestion.action,
                note: suggestion.note
            )
        }

        UserDefaults.standard.set(suggestion.id, forKey: previousIDKey)
        return suggestion
    }

    private static let weekdaySuggestions: [BreakSuggestion] = [
        .init(id: "look-6m", category: .eyes, duration: "20秒", action: "6m先を見てみよう", note: "画面から目を離すだけでも立派な休息です。"),
        .init(id: "look-farthest", category: .eyes, duration: "20秒", action: "部屋で一番遠いものを見よう", note: "焦点を遠くへ移して、目の力を抜きましょう。"),
        .init(id: "near-far", category: .eyes, duration: "3セット", action: "近くを2秒、遠くを5秒見よう", note: "痛みや見えづらさが出たら、すぐに中止してください。"),
        .init(id: "slow-blinks", category: .eyes, duration: "5回", action: "ゆっくりまばたきをしよう", note: "まぶたを閉じて開く動きを意識してみましょう。"),
        .init(id: "close-eyes-random", category: .eyes, duration: "7秒", action: "目を閉じてみよう", note: "忙しいときは短めでも大丈夫です。"),
        .init(id: "close-breathe", category: .eyes, duration: "3回", action: "目を閉じて、ゆっくり息を吐こう", note: "吐く息と一緒に、目と肩の力を抜きましょう。"),
        .init(id: "eyes-horizontal", category: .eyes, duration: "3往復", action: "目を閉じて、左右に視線を動かそう", note: "痛み・めまい・不快感があれば中止してください。"),
        .init(id: "eyes-vertical", category: .eyes, duration: "3往復", action: "目を閉じて、上下に視線を動かそう", note: "痛み・めまい・不快感があれば中止してください。"),
        .init(id: "eyes-diagonal", category: .eyes, duration: "3往復", action: "目を閉じて、斜めに視線を動かそう", note: "視力回復ではなく、リフレッシュのための動きです。"),
        .init(id: "look-ceiling", category: .eyes, duration: "10秒", action: "天井を見つめよう", note: "首を反らしすぎず、楽な姿勢で大丈夫です。"),
        .init(id: "press-inner-eye", category: .eyes, duration: "3セット", action: "目頭のくぼみを5秒、優しく押そう", note: "強く押さず、心地よい範囲にしてください。"),
        .init(id: "drop-shoulders", category: .body, duration: "3回", action: "肩をすくめて、ストンと下ろそう", note: "息を吐きながら、肩の力を抜きましょう。"),
        .init(id: "shoulder-blades", category: .body, duration: "2セット", action: "肩甲骨を寄せて5秒保とう", note: "胸を軽く開く程度で大丈夫です。"),
        .init(id: "tilt-neck", category: .body, duration: "左右5秒ずつ", action: "首を左右にゆっくり傾けよう", note: "痛みが出ない範囲で、反動をつけずに行いましょう。"),
        .init(id: "stretch", category: .body, duration: "10秒", action: "座ったまま背伸びをしよう", note: "指先を上へ伸ばして、ゆっくり呼吸しましょう。"),
        .init(id: "hands", category: .body, duration: "10回", action: "手をグーパーしてみよう", note: "キーボードから手を離して、指も休ませましょう。"),
        .init(id: "ankles", category: .body, duration: "10回", action: "座ったまま足首を回そう", note: "左右とも、ゆっくり小さく回しましょう。"),
        .init(id: "march", category: .body, duration: "10歩", action: "立ち上がって足踏みしよう", note: "できる範囲で、少しだけ画面から離れましょう。")
    ]

    private static let weekendSuggestions: [BreakSuggestion] = [
        .init(id: "weekend-detox", category: .weekend, duration: "20分", action: "PCとスマホから離れよう", note: "飲み物だけ持って、画面のない時間を過ごしてみましょう。"),
        .init(id: "weekend-eye-mask", category: .weekend, duration: "15分", action: "ホットアイマスクで目を温めよう", note: "熱すぎない温度で、楽な姿勢で休みましょう。"),
        .init(id: "weekend-walk", category: .weekend, duration: "15分", action: "外の景色を見ながら散歩しよう", note: "スマホを見ず、遠くの景色へ自然に目を向けましょう。"),
        .init(id: "weekend-rest", category: .weekend, duration: "10分", action: "目を閉じて横になろう", note: "眠らなくても大丈夫。画面から完全に離れましょう。"),
        .init(id: "weekend-tea", category: .weekend, duration: "15分", action: "温かい飲み物をゆっくり飲もう", note: "PCのない場所へ移動して、ひと息つきましょう。")
    ]
}
#endif
