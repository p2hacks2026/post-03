import Foundation

nonisolated enum MeerkatColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case brown, orange, pink, green, blue, purple

    var id: String { rawValue }

    var characterName: String {
        switch self {
        case .brown: "みたらし"
        case .orange: "きなこ"
        case .pink: "さくら"
        case .green: "ずんだ"
        case .blue: "ラムネ"
        case .purple: "あずき"
        }
    }

    func assetName(_ part: String, crouched: Bool) -> String {
        crouched ? "\(rawValue)_crouch_\(part)" : "\(rawValue)_\(part)"
    }
}

nonisolated enum MeerkatColorPreference {
    static let key = "selectedMeerkatColor"
    static let appGroup = "group.jp.p2hacks2026.blink.gonzo"
    static let widgetKind = "MeYasumeWidget"

    static func read(from defaults: UserDefaults?) -> MeerkatColor {
        defaults?.string(forKey: key).flatMap(MeerkatColor.init(rawValue:)) ?? .brown
    }
}
