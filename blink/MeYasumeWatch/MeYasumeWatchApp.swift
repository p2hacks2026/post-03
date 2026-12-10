import SwiftUI

@main
struct MeYasumeWatchApp: App {
    init() {
        MeerkatWatchColorSync.shared.activate()
    }

    var body: some Scene {
        WindowGroup {
            WatchRootView()
        }
    }
}
