#if os(iOS) || os(macOS)
import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import OSLog

@MainActor
final class MacConnectionStatus: ObservableObject {
    static let shared = MacConnectionStatus()

    @Published private(set) var isConnected = false

    private static let timeout: TimeInterval = 75
    private var authListener: AuthStateDidChangeListenerHandle?
    private var accountID: String?

    #if os(macOS)
    private var heartbeat: Task<Void, Never>?
    private let logger = Logger(subsystem: "jp.p2hacks2026.blink.gonzo", category: "MacConnection")
    #else
    private var listener: ListenerRegistration?
    private var expiry: Task<Void, Never>?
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

    private func changeAccount(to uid: String?) {
        guard accountID != uid else { return }
        accountID = uid

        #if os(macOS)
        heartbeat?.cancel()
        heartbeat = nil
        guard let uid else { return }
        let document = document(for: uid)
        heartbeat = Task { [weak self] in
            while !Task.isCancelled && Auth.auth().currentUser?.uid == uid {
                do {
                    try await document.setData(["lastSeenAt": FieldValue.serverTimestamp()], merge: true)
                } catch {
                    self?.logger.error("Mac heartbeat failed: \(error.localizedDescription, privacy: .private)")
                }
                do {
                    try await Task.sleep(for: .seconds(30))
                } catch {
                    return
                }
            }
        }
        #else
        listener?.remove()
        listener = nil
        updateStatus(lastSeen: nil)
        guard let uid else { return }
        listener = document(for: uid).addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, _ in
            let lastSeen: Date?
            if let snapshot, !snapshot.metadata.isFromCache, !snapshot.metadata.hasPendingWrites {
                lastSeen = (snapshot.get("lastSeenAt") as? Timestamp)?.dateValue()
            } else {
                lastSeen = nil
            }
            Task { @MainActor in
                guard let self, self.accountID == uid else { return }
                self.updateStatus(lastSeen: lastSeen)
            }
        }
        #endif
    }

    #if os(iOS)
    private func updateStatus(lastSeen: Date?) {
        expiry?.cancel()
        expiry = nil
        let age = lastSeen.map { Date.now.timeIntervalSince($0) } ?? .infinity
        let remaining = Self.timeout - max(0, age)
        isConnected = remaining > 0
        guard isConnected else { return }

        expiry = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(remaining))
            } catch {
                return
            }
            guard !Task.isCancelled else { return }
            self?.isConnected = false
        }
    }
    #endif

    private func document(for uid: String) -> DocumentReference {
        Firestore.firestore().collection("users").document(uid)
            .collection("preferences").document("macPresence")
    }
}
#endif
