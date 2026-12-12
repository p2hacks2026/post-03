#if os(iOS) || os(macOS)
import FirebaseAuth
import FirebaseCore
import Foundation
import OSLog

@MainActor
enum WatchPushCloud {
    private static let logger = Logger(subsystem: "jp.p2hacks2026.blink.gonzo", category: "WatchPush")

    static func call(_ name: String, data: [String: String], user: User) async throws {
        guard FirebaseApp.app()?.options.projectID == "blink-11f1c",
              let url = URL(string: "https://us-central1-blink-11f1c.cloudfunctions.net/\(name)") else {
            throw URLError(.badURL)
        }
        let credential = try await user.getIDToken()
        try Task.checkCancellation()
        guard Auth.auth().currentUser?.uid == user.uid else { throw CancellationError() }

        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["data": data])
        let (_, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            logger.error("Watch push request \(name, privacy: .public) failed with HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0).")
            throw URLError(.badServerResponse)
        }
    }

    #if os(macOS)
    static func publishRestPrompt(sessionID: UUID, level: RestAlertLevel) {
        guard FirebaseApp.app() != nil, let user = Auth.auth().currentUser else { return }
        let event = [
            "id": UUID().uuidString,
            "sessionID": sessionID.uuidString,
            "level": String(level.rawValue),
            "shownAtMillis": String(Int(Date.now.timeIntervalSince1970 * 1_000))
        ]
        Task {
            try? await call("sendWatchRestPrompt", data: event, user: user)
        }
    }
    #endif
}

#if os(iOS)
@MainActor
final class WatchPushRegistration {
    static let shared = WatchPushRegistration()

    private var authListener: AuthStateDidChangeListenerHandle?
    private var upload: Task<Void, Never>?
    private var current: [String: String]?
    private var lastUpload: (account: String, data: [String: String], at: Date)?

    func start() {
        guard authListener == nil, FirebaseApp.app() != nil else { return }
        authListener = Auth.auth().addStateDidChangeListener { _, _ in
            Task { @MainActor in WatchPushRegistration.shared.refresh() }
        }
    }

    func update(installation: String, token: String, environment: String) {
        current = ["installation": installation, "token": token, "environment": environment]
        refresh()
    }

    private func refresh() {
        upload?.cancel()
        guard let current, FirebaseApp.app() != nil, let user = Auth.auth().currentUser else { return }
        if let lastUpload, lastUpload.account == user.uid, lastUpload.data == current,
           Date.now.timeIntervalSince(lastUpload.at) < 86_400 { return }

        upload = Task {
            do {
                try await WatchPushCloud.call("registerWatchPush", data: current, user: user)
                try Task.checkCancellation()
                lastUpload = (user.uid, current, .now)
            } catch {
                // Retry on the next context delivery or account activation.
            }
        }
    }

    func unregisterBeforeSignOut() async {
        upload?.cancel()
        // Wait for any in-flight registration so it cannot overwrite the removal.
        await upload?.value
        defer { lastUpload = nil }
        guard var current, FirebaseApp.app() != nil, let user = Auth.auth().currentUser else { return }
        current["token"] = ""
        try? await WatchPushCloud.call("registerWatchPush", data: current, user: user)
    }
}
#endif
#endif
