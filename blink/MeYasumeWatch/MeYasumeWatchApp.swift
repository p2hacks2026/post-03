import SwiftUI
import UserNotifications
import WatchKit

@main
struct MeYasumeWatchApp: App {
    @WKApplicationDelegateAdaptor private var appDelegate: WatchRestNotificationDelegate
    @Environment(\.scenePhase) private var scenePhase

    init() {
        MeerkatWatchColorSync.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
                .environmentObject(appDelegate)
                .task(id: scenePhase) {
                    guard scenePhase == .active else { return }
                    await appDelegate.refreshRemoteRegistration()
                }
        }
        WKNotificationScene(controller: WatchRestNotificationController.self, category: WatchRestNotificationDelegate.category)
    }
}

@MainActor
final class WatchRestNotificationDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    nonisolated static let category = "watch-rest-prompt"
    private nonisolated static let restAction = "watch-rest-start"
    @Published private(set) var pendingAction: WatchRestAction?
    private var isRegistering = false

    #if DEBUG
    @Published private(set) var previewActionID: UUID?
    #endif

    func applicationDidFinishLaunching() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.category,
                actions: [UNNotificationAction(identifier: Self.restAction, title: "休憩", options: .foreground)],
                intentIdentifiers: []
            )
        ])
    }

    func refreshRemoteRegistration() async {
        #if !targetEnvironment(simulator)
        guard !isRegistering else { return }
        isRegistering = true
        defer { isRegistering = false }
        let center = UNUserNotificationCenter.current()
        switch (await center.notificationSettings()).authorizationStatus {
        case .notDetermined:
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
                publishRemoteToken("")
                return
            }
        case .denied:
            publishRemoteToken("")
            return
        default:
            break
        }
        WKApplication.shared().registerForRemoteNotifications()
        #endif
    }

    func didRegisterForRemoteNotifications(withDeviceToken token: Data) {
        publishRemoteToken(token.map { String(format: "%02x", $0) }.joined())
    }

    private func publishRemoteToken(_ token: String) {
        #if DEBUG
        let environment = "sandbox"
        #else
        let environment = "production"
        #endif
        MeerkatWatchColorSync.shared.publishPushToken(token, environment: environment)
    }

    func takePendingAction() -> WatchRestAction? {
        defer { pendingAction = nil }
        return pendingAction
    }

    #if DEBUG
    func schedulePreview() async throws {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else {
            throw PreviewError.notificationsDisabled
        }

        let content = UNMutableNotificationContent()
        content.title = "休憩の時間です"
        content.body = "少し画面から目を離しましょう。"
        content.sound = .default
        content.categoryIdentifier = Self.category
        content.userInfo = ["isRestPreview": true]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)
        try await center.add(UNNotificationRequest(identifier: "rest-notification-preview", content: content, trigger: trigger))
    }

    private enum PreviewError: LocalizedError {
        case notificationsDisabled

        var errorDescription: String? { "WatchのBl!nkの通知を許可してください。" }
    }
    #endif

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        let content = response.notification.request.content
        guard response.actionIdentifier == Self.restAction,
              content.categoryIdentifier == Self.category else { return }
        #if DEBUG
        if content.userInfo["isRestPreview"] as? Bool == true {
            await MainActor.run { previewActionID = UUID() }
            return
        }
        #endif
        guard let sessionID = (content.userInfo["sessionID"] as? String).flatMap(UUID.init(uuidString:)),
              let shown = content.userInfo["shownAtMillis"] as? Double,
              let expiry = content.userInfo["expiresAt"] as? Double else { return }
        await MainActor.run {
            pendingAction = WatchRestAction(
                sessionID: sessionID,
                shownAt: Date(timeIntervalSince1970: shown / 1_000),
                expiresAt: Date(timeIntervalSince1970: expiry)
            )
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}

@MainActor
final class WatchRestNotificationController: WKUserNotificationHostingController<WatchRestNotificationView> {
    private var title = "休憩の時間です"
    private var message = "少し画面から目を離しましょう。"

    override var body: WatchRestNotificationView {
        WatchRestNotificationView(title: title, message: message)
    }

    override func didReceive(_ notification: UNNotification) {
        let content = notification.request.content
        if !content.title.isEmpty { title = content.title }
        if !content.body.isEmpty { message = content.body }
    }
}

struct WatchRestNotificationView: View {
    @AppStorage(MeerkatColorPreference.key) private var color = MeerkatColor.brown
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 8) {
            WatchMeerkatView(color: color, pose: .face)
                .frame(width: 48, height: 34)
                .frame(width: 58, height: 58)
                .background(.quaternary, in: Circle())
                .accessibilityHidden(true)

            VStack(spacing: 3) {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }
}
