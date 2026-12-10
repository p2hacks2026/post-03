import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation
import OSLog
#if os(iOS)
import WidgetKit
#endif

@MainActor
final class MeerkatColorStore: ObservableObject {
    static let shared = MeerkatColorStore()

    @Published var selection = MeerkatColorPreference.read(from: .standard) {
        didSet {
            guard selection != oldValue else { return }
            publishSelection()
            if !isApplyingSyncedColor {
                writeSelection()
            }
        }
    }

    private var authListener: AuthStateDidChangeListenerHandle?
    private var colorListener: ListenerRegistration?
    private var accountID: String?
    private var isApplyingSyncedColor = false
    private let logger = Logger(subsystem: "jp.p2hacks2026.blink.gonzo", category: "MeerkatColor")

    private init() {}

    func start() {
        publishSelection()
        guard authListener == nil, FirebaseApp.app() != nil else { return }
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, _ in
            Task { @MainActor in
                self?.listen(for: Auth.auth().currentUser?.uid)
            }
        }
    }

    private func publishSelection() {
        let value = selection.rawValue
        UserDefaults.standard.set(value, forKey: MeerkatColorPreference.key)

        #if os(iOS)
        let sharedDefaults = UserDefaults(suiteName: MeerkatColorPreference.appGroup)
        if sharedDefaults?.string(forKey: MeerkatColorPreference.key) != value {
            sharedDefaults?.set(value, forKey: MeerkatColorPreference.key)
            WidgetCenter.shared.reloadTimelines(ofKind: MeerkatColorPreference.widgetKind)
        }
        MeerkatWatchColorSync.shared.send(selection)
        #endif
    }

    private func listen(for accountID: String?) {
        guard self.accountID != accountID else { return }
        colorListener?.remove()
        colorListener = nil
        self.accountID = accountID
        guard let accountID else { return }

        colorListener = colorDocument(for: accountID).addSnapshotListener(includeMetadataChanges: true) { [weak self] snapshot, error in
            let errorDescription = error?.localizedDescription
            let isCurrent = snapshot.map { !$0.metadata.isFromCache && !$0.metadata.hasPendingWrites } ?? false
            let value = snapshot?.get(MeerkatColorPreference.key) as? String
            Task { @MainActor in
                guard let self, self.accountID == accountID else { return }
                if let errorDescription {
                    self.logger.error("Could not read color preference: \(errorDescription, privacy: .private)")
                }
                guard isCurrent, let value, let color = MeerkatColor(rawValue: value) else { return }
                self.isApplyingSyncedColor = true
                self.selection = color
                self.isApplyingSyncedColor = false
            }
        }
    }

    private func writeSelection() {
        guard FirebaseApp.app() != nil, let accountID = Auth.auth().currentUser?.uid else { return }
        let logger = logger
        colorDocument(for: accountID).setData([MeerkatColorPreference.key: selection.rawValue], merge: true) { error in
            if let error {
                logger.error("Could not save color preference: \(error.localizedDescription, privacy: .private)")
            }
        }
    }

    private func colorDocument(for accountID: String) -> DocumentReference {
        Firestore.firestore()
            .collection("users").document(accountID)
            .collection("preferences").document("meerkat")
    }
}
