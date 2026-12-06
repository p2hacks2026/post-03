// アプリの入口。Macでは計測画面、iPhoneではレポートと設定を開く。

import SwiftUI
#if os(macOS)
import AppKit
#endif

@main struct MyApp: App {
    #if os(macOS)
    @State private var measurement = MeasurementController()
    #endif

    var body: some Scene {
        WindowGroup {
            #if os(iOS)
            iPhoneRootView()
            #elseif os(macOS)
            ContentView(measurement: measurement)
            #else
            ContentView()
            #endif
        }
        #if os(macOS)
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
