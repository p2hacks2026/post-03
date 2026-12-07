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

final class FirebaseStartupDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        configureFirebase()
    }
}
#endif

@MainActor
private func configureFirebase() {
    guard FirebaseApp.app() == nil,
          let path = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist"),
          let options = FirebaseOptions(contentsOfFile: path),
          options.bundleID == Bundle.main.bundleIdentifier else { return }

    FirebaseApp.configure(options: options)
}
