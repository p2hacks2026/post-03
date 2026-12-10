#if os(iOS) || os(watchOS)
import Foundation
import OSLog
import WatchConnectivity

@MainActor
final class MeerkatWatchColorSync: NSObject, WCSessionDelegate {
    static let shared = MeerkatWatchColorSync()

    #if os(iOS)
    private let logger = Logger(subsystem: "jp.p2hacks2026.blink.gonzo", category: "WatchColor")
    private var selection: MeerkatColor?
    #endif

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        if session.delegate == nil {
            session.delegate = self
            session.activate()
        }
    }

    nonisolated func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        #if os(watchOS)
        let receivedColor = session.receivedApplicationContext[MeerkatColorPreference.key] as? String
        #endif
        let isActivated = activationState == .activated
        Task { @MainActor in
            guard isActivated else { return }
            #if os(iOS)
            publishSelection()
            #else
            apply(receivedColor)
            #endif
        }
    }

    #if os(iOS)
    func send(_ color: MeerkatColor) {
        selection = color
        activate()
        publishSelection()
    }

    private func publishSelection() {
        guard WCSession.isSupported(), let selection else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        guard session.applicationContext[MeerkatColorPreference.key] as? String != selection.rawValue else { return }
        do {
            try session.updateApplicationContext([MeerkatColorPreference.key: selection.rawValue])
        } catch {
            logger.error("Could not send color to Apple Watch: \(error.localizedDescription, privacy: .private)")
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in publishSelection() }
    }
    #else
    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let receivedColor = applicationContext[MeerkatColorPreference.key] as? String
        Task { @MainActor in apply(receivedColor) }
    }

    private func apply(_ value: String?) {
        guard let value, MeerkatColor(rawValue: value) != nil else { return }
        UserDefaults.standard.set(value, forKey: MeerkatColorPreference.key)
    }
    #endif
}
#endif
