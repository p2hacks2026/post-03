#if os(macOS)
import Foundation

struct BreakSuggestion: Identifiable, Equatable {
    enum Category {
        case eyes, body, weekend

        var title: String {
            switch self {
            case .eyes: "目を休める休憩"
            case .body: "体を動かす休憩"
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
        .init(id: "seated-twist", category: .body, duration: "左右2回ずつ", action: "座ったまま上体を左右にねじろう", note: "背すじを楽に伸ばし、痛みのない範囲でゆっくり動きましょう。"),
        .init(id: "drop-shoulders", category: .body, duration: "3回", action: "肩をすくめて、ストンと下ろそう", note: "息を吐きながら、肩の力を抜きましょう。"),
        .init(id: "shoulder-blades", category: .body, duration: "2セット", action: "肩甲骨を寄せて5秒保とう", note: "胸を軽く開く程度で大丈夫です。"),
        .init(id: "tilt-neck", category: .body, duration: "左右5秒ずつ", action: "首を左右にゆっくり傾けよう", note: "痛みが出ない範囲で、反動をつけずに行いましょう。"),
        .init(id: "stretch", category: .body, duration: "10秒", action: "座ったまま背伸びをしよう", note: "指先を上へ伸ばして、ゆっくり呼吸しましょう。"),
        .init(id: "hands", category: .body, duration: "10回", action: "手をグーパーしてみよう", note: "キーボードから手を離して、指も休ませましょう。"),
        .init(id: "ankles", category: .body, duration: "10回", action: "座ったまま足首を回そう", note: "左右とも、ゆっくり小さく回しましょう。"),
        .init(id: "march", category: .body, duration: "10歩", action: "立ち上がって足踏みしよう", note: "できる範囲で、少しだけ画面から離れましょう。"),
        .init(id: "seated-calf-raise", category: .body, duration: "10回", action: "座ったまま、かかとを上げ下げしよう", note: "足裏を床につけた姿勢から、ゆっくり動かしましょう。"),
        .init(id: "standing-calf-raise", category: .body, duration: "10回", action: "立ち上がって、かかとを上げ下げしよう", note: "机や壁に手を添えて、安全に行いましょう。")
    ]

    private static let weekendSuggestions: [BreakSuggestion] = [
        .init(id: "weekend-look-outside", category: .eyes, duration: "2分", action: "窓の外にある物を1つ決めて眺めよう", note: "遠くへ自然にピントを合わせて、目の緊張をほどきましょう。"),
        .init(id: "weekend-look-cloud", category: .eyes, duration: "2分", action: "空にある雲を1つ決めて眺めよう", note: "ゆっくり動く雲を目で追い、画面から意識を離しましょう。"),
        .init(id: "weekend-look-tree", category: .eyes, duration: "2分", action: "窓の外にある木を1つ決めて眺めよう", note: "枝や葉をぼんやり眺めるだけで大丈夫です。"),
        .init(id: "weekend-near-far", category: .eyes, duration: "3セット", action: "近くを7秒、遠くを10秒見よう", note: "痛みや見えづらさが出たら、すぐに中止してください。"),
        .init(id: "weekend-slow-blinks", category: .eyes, duration: "5回", action: "ゆっくりまばたきをしよう", note: "まぶたを閉じて開く動きを意識してみましょう。"),
        .init(id: "weekend-close-eyes", category: .eyes, duration: "1分", action: "目を閉じてみよう", note: "画面から完全に目を離し、楽に呼吸しましょう。"),
        .init(id: "weekend-farthest", category: .eyes, duration: "1分", action: "部屋で一番遠いものを見よう", note: "細部を見ようとせず、力を抜いて眺めましょう。"),
        .init(id: "weekend-eyes-horizontal", category: .eyes, duration: "5往復", action: "目を閉じて、左右に視線を動かそう", note: "痛み・めまい・不快感があれば中止してください。"),
        .init(id: "weekend-eyes-vertical", category: .eyes, duration: "5往復", action: "目を閉じて、上下に視線を動かそう", note: "視力回復ではなく、リフレッシュのための動きです。"),
        .init(id: "weekend-eyes-diagonal", category: .eyes, duration: "5往復", action: "目を閉じて、斜めに視線を動かそう", note: "痛み・めまい・不快感があれば中止してください。"),
        .init(id: "weekend-ceiling", category: .eyes, duration: "1分", action: "天井を見つめよう", note: "首を反らしすぎず、楽な姿勢で眺めましょう。"),
        .init(id: "weekend-one-leg", category: .body, duration: "左右30秒ずつ", action: "左右で片足立ちしてみよう", note: "机や壁の近くで、転倒に気をつけて行いましょう。"),
        .init(id: "weekend-seated-twist", category: .body, duration: "左右4回ずつ", action: "座ったまま上体を左右にねじろう", note: "背すじを楽に伸ばし、呼吸を止めずゆっくり動きましょう。"),
        .init(id: "weekend-room-walk", category: .body, duration: "2分", action: "部屋の中を歩こう", note: "画面から離れて、ゆっくり歩くだけで大丈夫です。"),
        .init(id: "weekend-chair-stand", category: .body, duration: "5回", action: "椅子からゆっくり立って座ろう", note: "反動をつけず、安定した椅子で行いましょう。"),
        .init(id: "weekend-calf", category: .body, duration: "左右20秒ずつ", action: "左右のふくらはぎを伸ばそう", note: "痛みが出ない範囲で、かかとを床につけましょう。"),
        .init(id: "weekend-standing-stretch", category: .body, duration: "2回", action: "立って背伸びをしよう", note: "息を止めず、ゆっくり上へ伸びましょう。"),
        .init(id: "weekend-neck", category: .body, duration: "3セット", action: "左右に首を10秒ずつ傾けよう", note: "反動をつけず、痛みのない範囲で行いましょう。"),
        .init(id: "weekend-listen", category: .body, duration: "1分", action: "目を閉じて音に意識を向けよう", note: "聞こえる音を追いかけず、そのまま受け止めてみましょう。"),
        .init(id: "weekend-shoulders", category: .body, duration: "5回", action: "肩をすくめて、ストンと下ろそう", note: "息を吐きながら、肩の力を抜きましょう。"),
        .init(id: "weekend-hands", category: .body, duration: "20回", action: "手をグーパーしてみよう", note: "キーボードから手を離して、指を大きく動かしましょう。"),
        .init(id: "weekend-ankles", category: .body, duration: "15回", action: "座ったまま足首を回そう", note: "左右とも、ゆっくり回しましょう。"),
        .init(id: "weekend-march", category: .body, duration: "30歩", action: "立ち上がって足踏みしよう", note: "姿勢を起こして、無理のない速さで行いましょう。"),
        .init(id: "weekend-calf-raise", category: .body, duration: "2セット", action: "立って、かかとを10回上げ下げしよう", note: "机や壁に手を添えて、安全に行いましょう。")
    ]
}
#endif
