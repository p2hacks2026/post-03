// アプリの入口。Macでは計測画面、iPhoneではレポートと設定を開く。

import SwiftUI

@main struct MyApp: App {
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
    }
}
