import Foundation

enum RestAlertLevel: Int, CaseIterable, Identifiable, Codable, Sendable {
    case gentle = 1, concerned, urgent

    var id: Int { rawValue }
    var title: String { "Lv.\(rawValue)" }
    var duration: TimeInterval { [5, 8, 10][rawValue - 1] }
    var entryDuration: TimeInterval { [1.25, 0.9, 0.62][rawValue - 1] }
    var exitDuration: TimeInterval { 0.75 }
}

@available(*, deprecated, renamed: "RestAlertLevel")
typealias ReminderLevel = RestAlertLevel

enum MeerkatAnimationState: Equatable, Sendable {
    case enteringCrouched(progress: Double)
    case crouched
    case rising(progress: Double)
    case presenting
    case crouching(progress: Double)
    case exiting(progress: Double)

    var standingAmount: Double {
        switch self {
        case .rising(let progress): progress
        case .presenting: 1
        case .crouching(let progress): 1 - progress
        default: 0
        }
    }
}

enum MeerkatColor: String, CaseIterable, Identifiable, Codable, Sendable {
    case brown, orange, pink, green, blue, purple

    var id: String { rawValue }
    var label: String {
        switch self {
        case .brown: "ブラウン"
        case .orange: "オレンジ"
        case .pink: "ピンク"
        case .green: "グリーン"
        case .blue: "ちょこみ"
        case .purple: "パープル"
        }
    }

    init(label: String) {
        let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "brown", "ブラウン", "茶", "ちゃ": self = .brown
        case "orange", "オレンジ", "橙", "だいだい": self = .orange
        case "pink", "ピンク", "桃", "もも": self = .pink
        case "green", "グリーン", "緑", "みどり": self = .green
        case "blue", "ブルー", "青", "あお", "ちょこみ": self = .blue
        case "purple", "パープル", "紫", "むらさき": self = .purple
        default: self = .brown
        }
    }

    func assetName(for part: MeerkatPart, crouched: Bool) -> String {
        crouched ? "\(rawValue)_crouch_\(part.rawValue)" : "\(rawValue)_\(part.rawValue)"
    }
}

enum MeerkatPose: String, CaseIterable, Codable, Sendable {
    case seated
    case gentle
    case sign
    case angry
    case resting

    static func alert(_ level: RestAlertLevel) -> MeerkatPose {
        switch level { case .gentle: .gentle; case .concerned: .sign; case .urgent: .angry }
    }
}

struct RestAlertSnapshot: Codable, Equatable, Sendable {
    var level: RestAlertLevel?
    var color: MeerkatColor
    var pose: MeerkatPose
    var isResting: Bool
    var updatedAt: Date

    static let idle = RestAlertSnapshot(level: nil, color: .brown, pose: .seated, isResting: false, updatedAt: .now)
}

enum MeerkatPart: String, CaseIterable {
    case headBase = "head_base", eyesOpen = "eyes_open", eyesBlink = "eyes_blink"
    case body, armL = "arm_L", armR = "arm_R", footL = "foot_L", footR = "foot_R", tail
}

struct PartGeometry {
    let origin: CGPoint
    let size: CGSize
    let pivot: CGPoint

    static let all: [MeerkatPart: PartGeometry] = [
        .headBase: .init(origin: .init(x: 122, y: 38), size: .init(width: 256, height: 168), pivot: .init(x: 128, y: 162)),
        .eyesOpen: .init(origin: .init(x: 124, y: 40), size: .init(width: 252, height: 164), pivot: .init(x: 126, y: 160)),
        .eyesBlink: .init(origin: .init(x: 124, y: 40), size: .init(width: 252, height: 164), pivot: .init(x: 126, y: 160)),
        .body: .init(origin: .init(x: 162, y: 193), size: .init(width: 176, height: 391), pivot: .init(x: 88, y: 387)),
        .armL: .init(origin: .init(x: 182, y: 293), size: .init(width: 57, height: 118), pivot: .init(x: 23, y: 6)),
        .armR: .init(origin: .init(x: 261, y: 293), size: .init(width: 58, height: 118), pivot: .init(x: 34, y: 6)),
        .footL: .init(origin: .init(x: 163, y: 562), size: .init(width: 65, height: 34), pivot: .init(x: 32, y: 6)),
        .footR: .init(origin: .init(x: 272, y: 562), size: .init(width: 66, height: 34), pivot: .init(x: 33, y: 6)),
        .tail: .init(origin: .init(x: 273, y: 508), size: .init(width: 179, height: 83), pivot: .init(x: 27, y: 32))
    ]

    // Figma 160:1399. These are dedicated crouch assets, not distorted
    // standing parts. Both poses share the same 500×650 canvas/baseline.
    static let crouched: [MeerkatPart: PartGeometry] = [
        .headBase: .init(origin: .init(x: 74, y: 205), size: .init(width: 256, height: 169), pivot: .init(x: 128, y: 163)),
        .eyesOpen: .init(origin: .init(x: 76, y: 207), size: .init(width: 252, height: 164), pivot: .init(x: 126, y: 160)),
        .eyesBlink: .init(origin: .init(x: 76, y: 207), size: .init(width: 252, height: 164), pivot: .init(x: 126, y: 160)),
        .body: .init(origin: .init(x: 105, y: 286), size: .init(width: 260, height: 310), pivot: .init(x: 130, y: 306)),
        .armL: .init(origin: .init(x: 161, y: 428), size: .init(width: 48, height: 94), pivot: .init(x: 20, y: 5)),
        .armR: .init(origin: .init(x: 209, y: 430), size: .init(width: 48, height: 94), pivot: .init(x: 28, y: 5)),
        .footL: .init(origin: .init(x: 120, y: 562), size: .init(width: 65, height: 34), pivot: .init(x: 32, y: 6)),
        .footR: .init(origin: .init(x: 191, y: 562), size: .init(width: 66, height: 34), pivot: .init(x: 33, y: 6)),
        .tail: .init(origin: .init(x: 298, y: 510), size: .init(width: 155, height: 83), pivot: .init(x: 24, y: 32))
    ]
}
