import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import OSLog

/// Stores the opt-in locally and synchronizes it between the user's iPhone and Mac.
@MainActor
final class NotificationPersonalizationSettingsStore: ObservableObject {
    static let shared = NotificationPersonalizationSettingsStore()
    static let localKey = "notificationPersonalizationEnabled"
    static let firestoreField = "personalizationEnabled"
    static let defaultIsEnabled = false

    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            UserDefaults.standard.set(isEnabled, forKey: Self.localKey)
            guard !isApplyingRemoteValue else { return }
            writePreference()
        }
    }

    @Published private(set) var isSignedIn = false
    @Published private(set) var syncError: String?

    private var authListener: AuthStateDidChangeListenerHandle?
    private var preferenceListener: ListenerRegistration?
    private var accountID: String?
    private var isApplyingRemoteValue = false
    private let logger = Logger(
        subsystem: "jp.p2hacks2026.blink.gonzo",
        category: "NotificationPersonalization"
    )

    private init() {
        isEnabled = UserDefaults.standard.object(forKey: Self.localKey) as? Bool ?? Self.defaultIsEnabled
    }

    func start() {
        guard authListener == nil, FirebaseApp.app() != nil else { return }
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                self?.listen(for: user?.uid)
            }
        }
    }

    private func listen(for accountID: String?) {
        guard self.accountID != accountID else { return }
        preferenceListener?.remove()
        preferenceListener = nil
        self.accountID = accountID
        isSignedIn = accountID != nil
        syncError = nil
        guard let accountID else { return }

        preferenceListener = preferenceDocument(for: accountID).addSnapshotListener(
            includeMetadataChanges: true
        ) { [weak self] snapshot, error in
            let errorDescription = error?.localizedDescription
            let hasRemoteValue = snapshot?.data()?[Self.firestoreField] as? Bool
            Task { @MainActor in
                guard let self, self.accountID == accountID else { return }
                if let errorDescription {
                    self.syncError = "Firestoreから設定を読み込めませんでした：\(errorDescription)"
                    self.logger.error("Could not read notification preference: \(errorDescription, privacy: .private)")
                    return
                }
                guard let snapshot else { return }
                guard !snapshot.metadata.isFromCache, !snapshot.metadata.hasPendingWrites else { return }
                if let hasRemoteValue {
                    self.isApplyingRemoteValue = true
                    self.isEnabled = hasRemoteValue
                    UserDefaults.standard.set(hasRemoteValue, forKey: Self.localKey)
                    self.isApplyingRemoteValue = false
                    self.syncError = nil
                } else {
                    // Preserve a local choice made before sign-in and seed it for this account.
                    self.writePreference()
                }
            }
        }
    }

    private func writePreference() {
        guard FirebaseApp.app() != nil, let accountID else { return }
        let value = isEnabled
        let logger = logger
        preferenceDocument(for: accountID).setData(
            [Self.firestoreField: value],
            merge: true
        ) { [weak self] error in
            Task { @MainActor in
                guard let self, self.accountID == accountID else { return }
                self.syncError = error.map { "Firestoreへ設定を保存できませんでした：\($0.localizedDescription)" }
                if let error {
                    logger.error("Could not save notification preference: \(error.localizedDescription, privacy: .private)")
                }
            }
        }
    }

    private func preferenceDocument(for accountID: String) -> DocumentReference {
        Firestore.firestore()
            .collection("users").document(accountID)
            .collection("preferences").document("notification")
    }
}
