import Foundation

struct RestNotificationCooldown {
    private let breakDuration: TimeInterval
    private let resumedAt: Date

    init?(breakDuration: TimeInterval, resumedAt: Date, startedFromMac: Bool) {
        guard startedFromMac || breakDuration >= 20 else { return nil }
        self.breakDuration = breakDuration
        self.resumedAt = resumedAt
    }

    func isActive(at now: Date, allowsEarlyEnd: Bool, fatigueScoreNear: (Date) -> Double?) -> Bool {
        let elapsed = now.timeIntervalSince(resumedAt)
        if breakDuration < 10 * 60 { return elapsed < 20 * 60 }
        guard elapsed < 60 * 60 else { return false }
        guard allowsEarlyEnd, elapsed >= 30 * 60,
              let baseline = fatigueScoreNear(resumedAt.addingTimeInterval(20 * 60)),
              let endpoint = fatigueScoreNear(resumedAt.addingTimeInterval(30 * 60)) else { return true }
        return endpoint - baseline < 20
    }
}
