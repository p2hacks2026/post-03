import SwiftUI

struct iPhoneRootView: View {
    @StateObject private var store = iPhoneStore()
    @StateObject private var history = SessionHistory()
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab: iPhoneTab = .home
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    var body: some View {
        Group {
            if hasCompletedOnboarding {
                mainInterface
                    .transition(.opacity)
            } else {
                OnboardingFlowView {
                    withAnimation(.easeInOut(duration: 0.45)) {
                        hasCompletedOnboarding = true
                    }
                }
                .transition(.opacity)
            }
        }
    }

    private struct HistoryRequest: Equatable {
        let phase: ScenePhase
        let isSettings: Bool
        let reloadCount: Int
    }

    private var mainInterface: some View {
        ZStack(alignment: .bottom) {
            iPhoneTheme.background.ignoresSafeArea()

            Group {
                switch selectedTab {
                case .home:
                    HomeView(store: store, history: history)
                case .report:
                    NavigationStack {
                        ReportView(store: store, history: history, selectedTab: $selectedTab)
                    }
                case .settings:
                    SettingsView(store: store, selectedTab: $selectedTab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            FloatingTabBar(selectedTab: $selectedTab)
        }
        .task(id: HistoryRequest(phase: scenePhase, isSettings: selectedTab == .settings, reloadCount: history.reloadCount)) {
            guard scenePhase == .active, selectedTab != .settings else { return }
            await history.loadLatest()
        }
    }
}

#if DEBUG
private struct iPhoneRootView_Previews: PreviewProvider {
    static var previews: some View { iPhoneRootView() }
}
#endif

