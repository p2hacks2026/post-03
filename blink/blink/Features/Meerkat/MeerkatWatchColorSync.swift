import Foundation

#if os(iOS) || os(watchOS)
import Combine
import OSLog
import WatchConnectivity
#if os(iOS)
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
#endif

@MainActor
final class MeerkatWatchColorSync: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = MeerkatWatchColorSync()

    #if os(iOS)
    @Published private(set) var isWatchLinked: Bool?

    private let logger = Logger(subsystem: "jp.p2hacks2026.blink.gonzo", category: "WatchColor")
    private var selection: MeerkatColor?
    private var fatigueLevel: WatchFatigueLevel?
    #else
    @Published private(set) var fatigueLevel: WatchFatigueLevel?
    private var pushContext: [String: String]?
    #endif

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
            session.activate()
        }
        #if os(iOS)
        refreshLinkState()
        #endif
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        #if os(watchOS)
        let context = session.receivedApplicationContext
        let receivedColor = context[MeerkatColorPreference.key] as? String
        let receivedFatigue = context[WatchFatigueLevel.contextKey] as? String
        #endif
        let isActivated = activationState == .activated
        Task { @MainActor in
            #if os(iOS)
            refreshLinkState()
            if isActivated {
                publishContext()
                receivePushContext(WCSession.default.receivedApplicationContext)
            }
            #else
            if isActivated {
                apply(color: receivedColor, fatigue: receivedFatigue)
                sendPushContext()
            }
            #endif
        }
    }

    #if os(iOS)
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let values = applicationContext.compactMapValues { $0 as? String }
        Task { @MainActor in receivePushContext(values) }
    }

    private func receivePushContext(_ context: [String: Any]) {
        guard let installation = context["watchPushInstallation"] as? String,
              let token = context["watchPushToken"] as? String,
              let environment = context["watchPushEnvironment"] as? String else { return }
        WatchPushRegistration.shared.update(installation: installation, token: token, environment: environment)
    }

    nonisolated func session(
        _ session: WCSession,
        didReceiveMessageData messageData: Data,
        replyHandler: @escaping (Data) -> Void
    ) {
        Task { @MainActor in
            let reply = await Self.forwardWorkCommand(messageData)
            replyHandler((try? JSONEncoder().encode(reply)) ?? Data())
        }
    }

    private static func forwardWorkCommand(_ data: Data) async -> WatchWorkReply {
        let decoder = JSONDecoder()
        let notification = try? decoder.decode(WatchRestAction.self, from: data)
        let action = notification == nil ? (try? decoder.decode(WatchWorkCommand.self, from: data)) : .pause
        guard let command = action else {
            return .failure("操作を読み取れませんでした。")
        }
        guard FirebaseApp.app() != nil, let uid = Auth.auth().currentUser?.uid else {
            return .failure("iPhoneのBl!nkにログインしてください。")
        }
        let now = Date.now
        let deadline = min(now.addingTimeInterval(8), notification?.expiresAt ?? .distantFuture)
        guard deadline > now else { return .failure("この休憩通知の有効期限が切れました。") }
        let requests = Firestore.firestore().collection("users").document(uid).collection("watchWorkRequests")
        let request = requests.document()
        do {
            var fields: [String: Any] = [
                "action": command.rawValue,
                "state": "requested",
                "expiresAt": Timestamp(date: deadline)
            ]
            if let notification {
                fields["expectedSessionID"] = notification.sessionID.uuidString
                fields["promptShownAt"] = Timestamp(date: notification.shownAt)
            }
            try await request.setData(fields)
            while Date.now < deadline.addingTimeInterval(4), Auth.auth().currentUser?.uid == uid {
                let snapshot = try await request.getDocument(source: .server)
                if let payload = snapshot.data()?["reply"] as? String,
                   let replyData = Data(base64Encoded: payload) {
                    return try JSONDecoder().decode(WatchWorkReply.self, from: replyData)
                }
                try await Task.sleep(for: .milliseconds(400))
            }
            return .failure("Macの応答を確認できませんでした。")
        } catch {
            return .failure("Macと通信できませんでした。")
        }
    }

    func send(_ color: MeerkatColor) {
        selection = color
        activate()
        publishContext()
    }

    func sendFatigueLevel(_ level: WatchFatigueLevel?) {
        fatigueLevel = level
        activate()
        publishContext()
    }

    private func refreshLinkState() {
        guard WCSession.isSupported() else {
            isWatchLinked = false
            return
        }
        let session = WCSession.default
        let linked = session.activationState == .activated
            ? session.isPaired && session.isWatchAppInstalled
            : nil
        if isWatchLinked != linked { isWatchLinked = linked }
    }

    private func publishContext() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        var context = session.applicationContext
        let color = selection?.rawValue ?? context[MeerkatColorPreference.key] as? String
        let fatigue = fatigueLevel?.rawValue ?? ""
        guard (context[MeerkatColorPreference.key] as? String) != color
                || (context[WatchFatigueLevel.contextKey] as? String) != fatigue else { return }

        context[MeerkatColorPreference.key] = color
        context[WatchFatigueLevel.contextKey] = fatigue
        do {
            try session.updateApplicationContext(context)
        } catch {
            logger.error("Could not send application context to Apple Watch: \(error.localizedDescription, privacy: .private)")
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {
        Task { @MainActor in refreshLinkState() }
    }

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        Task { @MainActor in refreshLinkState() }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            refreshLinkState()
            publishContext()
        }
    }
    #else
    func publishPushToken(_ token: String, environment: String) {
        let defaults = UserDefaults.standard
        let key = "watchRestPushInstallation"
        let installation = defaults.string(forKey: key) ?? UUID().uuidString
        defaults.set(installation, forKey: key)
        pushContext = [
            "watchPushInstallation": installation,
            "watchPushToken": token,
            "watchPushEnvironment": environment
        ]
        activate()
        sendPushContext()
    }

    private func sendPushContext() {
        guard WCSession.isSupported(), let pushContext else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }

        var context = session.applicationContext
        guard pushContext.contains(where: { (context[$0.key] as? String) != $0.value }) else { return }
        pushContext.forEach { context[$0.key] = $0.value }
        try? session.updateApplicationContext(context)
    }

    func sendWorkCommand(_ command: WatchWorkCommand, notification: WatchRestAction? = nil) async -> WatchWorkReply {
        activate()
        if notification != nil, WCSession.isSupported() {
            // A notification action may have just launched the Watch app.
            for _ in 0..<10 {
                if WCSession.default.activationState == .activated, WCSession.default.isReachable { break }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              WCSession.default.isReachable else {
            return .failure("iPhoneのBl!nkに接続できません。")
        }
        let encoder = JSONEncoder()
        let data: Data?
        if let notification {
            data = try? encoder.encode(notification)
        } else {
            data = try? encoder.encode(command)
        }
        guard let commandData = data else {
            return .failure("操作を送信できませんでした。")
        }
        return await withCheckedContinuation { continuation in
            WCSession.default.sendMessageData(commandData, replyHandler: { replyData in
                let reply = try? JSONDecoder().decode(WatchWorkReply.self, from: replyData)
                continuation.resume(returning: reply ?? .failure("Macの応答を読み取れませんでした。"))
            }, errorHandler: { _ in
                continuation.resume(returning: .failure("iPhoneから応答がありませんでした。"))
            })
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let receivedColor = applicationContext[MeerkatColorPreference.key] as? String
        let receivedFatigue = applicationContext[WatchFatigueLevel.contextKey] as? String
        Task { @MainActor in apply(color: receivedColor, fatigue: receivedFatigue) }
    }

    private func apply(color: String?, fatigue: String?) {
        if let color, MeerkatColor(rawValue: color) != nil {
            UserDefaults.standard.set(color, forKey: MeerkatColorPreference.key)
        }
        fatigueLevel = fatigue.flatMap(WatchFatigueLevel.init(rawValue:))
    }
    #endif
}
#endif
#if os(iOS) || os(watchOS) || os(macOS)
enum WatchFatigueLevel: String, Sendable {
    case low = "低"
    case medium = "中"
    case high = "高"

    nonisolated static let contextKey = "watchFatigueLevel"
}

struct WatchRestAction: Codable, Equatable, Sendable {
    let sessionID: UUID
    let shownAt: Date
    let expiresAt: Date
}

enum WatchWorkCommand: String, Codable, Sendable {
    case start, pause, resume, stop
}

struct WatchWorkReply: Codable, Sendable {
    enum Phase: String, Codable, Sendable {
        case idle, working, resting
    }

    let phase: Phase?
    let startedAt: Date?
    let completedSeconds: TimeInterval
    let error: String?

    static func failure(_ message: String) -> Self {
        Self(phase: nil, startedAt: nil, completedSeconds: 0, error: message)
    }
}
#endif
