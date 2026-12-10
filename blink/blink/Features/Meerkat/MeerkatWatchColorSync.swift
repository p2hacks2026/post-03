#if os(iOS) || os(watchOS)
import Combine
import Foundation
import OSLog
import WatchConnectivity

@MainActor
final class MeerkatWatchColorSync: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = MeerkatWatchColorSync()

    #if os(iOS)
    @Published private(set) var isWatchLinked: Bool?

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
        let receivedColor = session.receivedApplicationContext[MeerkatColorPreference.key] as? String
        #endif
        let isActivated = activationState == .activated
        Task { @MainActor in
            #if os(iOS)
            refreshLinkState()
            if isActivated { publishSelection() }
            #else
            if isActivated { apply(receivedColor) }
            #endif
        }
    }

    #if os(iOS)
    func send(_ color: MeerkatColor) {
        selection = color
        activate()
        publishSelection()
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
            publishSelection()
        }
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
