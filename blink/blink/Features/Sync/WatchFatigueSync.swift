#if os(iOS) || os(macOS)
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import OSLog

@MainActor
final class WatchFatigueSync {
    static let shared = WatchFatigueSync()

    private var authListener: AuthStateDidChangeListenerHandle?
    private var accountID: String?
    private let logger = Logger(subsystem: "jp.p2hacks2026.blink.gonzo", category: "WatchFatigue")

    #if os(macOS)
    private var currentLevel: WatchFatigueLevel?
    private var lastPublishedValue: String?
    #else
    private var listener: ListenerRegistration?
    #endif

    private init() {}

    func start() {
        guard authListener == nil, FirebaseApp.app() != nil else { return }
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, _ in
            Task { @MainActor in
                self?.changeAccount(to: Auth.auth().currentUser?.uid)
            }
        }
    }

    private func changeAccount(to accountID: String?) {
        guard self.accountID != accountID else { return }
        self.accountID = accountID
        #if os(macOS)
        lastPublishedValue = nil
        publish()
        #else
        listener?.remove()
        listener = nil
        MeerkatWatchColorSync.shared.sendFatigueLevel(nil)
        guard let accountID else { return }

        listener = document(for: accountID).addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
            let isCurrent = snapshot.map { !$0.metadata.isFromCache && !$0.metadata.hasPendingWrites } ?? false
            let rawLevel = snapshot?.get(WatchFatigueLevel.contextKey) as? String
            let errorDescription = error?.localizedDescription
            Task { @MainActor in
                guard let self, self.accountID == accountID else { return }
                if let errorDescription {
                    self.logger.error("Could not read Watch fatigue: \(errorDescription, privacy: .private)")
                }
                guard isCurrent else { return }
                MeerkatWatchColorSync.shared.sendFatigueLevel(rawLevel.flatMap(WatchFatigueLevel.init(rawValue:)))
            }
        }
        #endif
    }

    #if os(macOS)
    func update(_ level: WatchFatigueLevel?) {
        currentLevel = level
        publish()
    }

    private func publish() {
        guard let accountID else { return }
        let value = currentLevel?.rawValue ?? ""
        guard lastPublishedValue != value else { return }
        lastPublishedValue = value

        document(for: accountID).setData([WatchFatigueLevel.contextKey: value], merge: true) { [weak self] error in
            guard let description = error?.localizedDescription else { return }
            Task { @MainActor in
                self?.logger.error("Could not write Watch fatigue: \(description, privacy: .private)")
            }
        }
    }
    #endif

    private func document(for accountID: String) -> DocumentReference {
        Firestore.firestore().collection("users").document(accountID)
            .collection("preferences").document("watchFatigue")
    }
}
#endif
