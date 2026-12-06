// アプリの入口。Macでは計測画面、iPhoneではレポートと設定を開く。

import SwiftUI

@main struct MyApp: App {
    #if os(macOS)
    @State private var measurement = MeasurementController()
    #endif

    var body: some Scene {
        WindowGroup {
            #if os(iOS)
            CompanionHomeView()
            #elseif os(macOS)
            ContentView(measurement: measurement)
            #else
            ContentView()
            #endif
        }
    }
}
