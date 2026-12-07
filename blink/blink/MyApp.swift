// アプリの入口。Macでは計測画面、iPhoneではレポートと設定を開く。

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
    @StateObject private var measurement = MeasurementController()
    @StateObject private var meerkatOverlay = MeerkatOverlayManager()
    #endif

    var body: some Scene {
        WindowGroup {
            #if os(iOS)
            iPhoneRootView()
            #elseif os(macOS)
            ContentView(measurement: measurement, meerkatOverlay: meerkatOverlay)
            #else
            ContentView()
            #endif
        }
        #if os(macOS)
        #if DEBUG
        Window("Firestore 保存テスト", id: "firestore-write-test") {
            FirestoreWriteTestView()
        }
        #endif
        MenuBarExtra {
            MeasurementMenuView(measurement: measurement)
        } label: {
            if let icon = NSImage(named: "MeerkatMenuIcon") {
                Image(nsImage: icon)
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 22, height: 18)
                    .accessibilityLabel("blink")
            } else {
                Label("blink", systemImage: "eye")
            }
        }
        .menuBarExtraStyle(.window)
        #endif
    }
}
