import FirebaseCore
import Foundation

#if os(iOS)
import UIKit

final class FirebaseStartupDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        configureFirebase()
        return true
    }
}
#elseif os(macOS)
import AppKit

@MainActor
final class FirebaseStartupDelegate: NSObject, NSApplicationDelegate {
    let measurement = MeasurementController()
    let meerkatOverlay = MeerkatOverlayManager()
    private let topStatusCapsule = TopStatusCapsuleManager()
    #if !DEBUG
    private var restNotificationCoordinator: MacRestNotificationCoordinator?
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureFirebase()
        measurement.listenForWatchWorkCommands()
        meerkatOverlay.onBreakStarted = { [weak measurement] in measurement?.takeBreak() }
        topStatusCapsule.present(measurement: measurement, meerkatOverlay: meerkatOverlay)
        #if !DEBUG
        let coordinator = MacRestNotificationCoordinator(
            measurement: measurement,
            overlay: meerkatOverlay
        )
        restNotificationCoordinator = coordinator
        coordinator.start()
        #endif
    }
}
#endif

@MainActor
private var didConfigureFirebase = false

@MainActor
func configureFirebase() {
    guard !didConfigureFirebase else { return }
    guard let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
          let options = FirebaseOptions(contentsOfFile: path) else {
        NSLog("Firebase configuration failed: GoogleService-Info.plist was not found or could not be read.")
        return
    }

    let appBundleID = Bundle.main.bundleIdentifier
    guard options.bundleID == appBundleID else {
        NSLog(
            "Firebase configuration failed: app bundle ID %@ does not match GoogleService-Info.plist bundle ID %@.",
            appBundleID ?? "<missing>",
            options.bundleID
        )
        return
    }

    FirebaseApp.configure(options: options)
    didConfigureFirebase = true
}
