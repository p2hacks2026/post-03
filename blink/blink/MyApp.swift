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
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @StateObject private var measurement = MeasurementController()
    @StateObject private var meerkatOverlay = MeerkatOverlayManager()
    @StateObject private var topStatusCapsule = TopStatusCapsuleManager()
    #endif

    init() {
        configureFirebase()
        MeerkatColorStore.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            #if os(iOS)
            iPhoneRootView()
            #elseif os(macOS)
            MacRootView(measurement: measurement, meerkatOverlay: meerkatOverlay)
                .background {
                    Color.clear
                        .frame(width: 0, height: 0)
                        .onAppear {
                            topStatusCapsule.present(
                                measurement: measurement,
                                meerkatOverlay: meerkatOverlay
                            )
                        }
                }
            #else
            ContentView()
            #endif
        }
        #if os(macOS)
        .defaultSize(width: 980, height: 680)
        #endif
        #if os(macOS)
        Window("同期アカウント", id: "sync-account") {
            SyncAccountSection()
                .padding(20)
                .frame(minWidth: 320)
        }
        .windowResizability(.contentSize)
        MenuBarExtra {
            MeasurementMenuView(measurement: measurement)
        } label: {
            Image(nsImage: menuIcon)
                .accessibilityLabel("blink")
        }
        .menuBarExtraStyle(.window)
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
