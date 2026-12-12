// アプリの入口。Macではオンボーディングとメニューバー、iPhoneではレポートと設定を開く。

import SwiftUI
#if os(macOS)
import AppKit
#endif

@main struct MyApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(FirebaseStartupDelegate.self) private var firebaseDelegate
    #elseif os(macOS)
    @NSApplicationDelegateAdaptor(FirebaseStartupDelegate.self) private var firebaseDelegate
    #endif

    #if os(macOS)
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @AppStorage("hasCompletedMacOnboardingV1") private var hasCompletedMacOnboarding = false
    #endif

    init() {
        configureFirebase()
        MeerkatColorStore.shared.start()
        NotificationPersonalizationSettingsStore.shared.start()

        #if os(iOS) || os(macOS)
        WatchFatigueSync.shared.start()
        MacConnectionStatus.shared.start()
        #endif
        #if os(iOS)
        WatchPushRegistration.shared.start()
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        Window("Bl!nk", id: "mac-onboarding") {
            MacRootView(
                measurement: firebaseDelegate.measurement,
                meerkatOverlay: firebaseDelegate.meerkatOverlay
            )
        }
        .defaultSize(width: 980, height: 680)
        #if !DEBUG
        .defaultLaunchBehavior(hasCompletedMacOnboarding ? .suppressed : .presented)
        .restorationBehavior(.disabled)
        #endif

        Window("同期アカウント", id: "sync-account") {
            SyncAccountSection()
                .padding(20)
                .frame(minWidth: 320)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        MenuBarExtra {
            MeasurementMenuView(measurement: firebaseDelegate.measurement)
        } label: {
            Image(nsImage: menuIcon)
                .accessibilityLabel("blink")
        }
        .menuBarExtraStyle(.window)
        #else
        WindowGroup {
            #if os(iOS)
            iPhoneRootView()
            #else
            ContentView()
            #endif
        }
        #endif
    }

    #if os(macOS)
    private var menuIcon: NSImage {
        let loader = AssetLoader.shared
        let head = loader.image(color: meerkatColor.selection, part: .headBase)
        let eyes = loader.image(color: meerkatColor.selection, part: .eyesOpen)

        let size = NSSize(width: 22, height: 18)
        let headSize = PartGeometry.all[.headBase]!.size
        let eyesSize = PartGeometry.all[.eyesOpen]!.size
        let scale = size.width / headSize.width
        let headHeight = headSize.height * scale
        let eyeWidth = eyesSize.width * scale
        let eyeHeight = eyesSize.height * scale

        return NSImage(size: size, flipped: false) { _ in
            head.draw(in: NSRect(x: 0, y: (size.height - headHeight) / 2, width: size.width, height: headHeight))
            eyes.draw(in: NSRect(x: (size.width - eyeWidth) / 2, y: (size.height - eyeHeight) / 2, width: eyeWidth, height: eyeHeight))
            return true
        }
    }
    #endif
}
