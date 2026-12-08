import SwiftUI

struct iPhoneRootView: View {
    @StateObject private var store = iPhoneStore()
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

    private var mainInterface: some View {
        ZStack(alignment: .bottom) {
            iPhoneTheme.background.ignoresSafeArea()

            Group {
                switch selectedTab {
                case .home:
                    HomeView(store: store)
                case .report:
                    NavigationStack {
                        ReportView(store: store, selectedTab: $selectedTab)
                    }
                case .settings:
                    SettingsView(store: store, selectedTab: $selectedTab)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            FloatingTabBar(selectedTab: $selectedTab)
        }
    }
}

#if DEBUG
private struct iPhoneRootView_Previews: PreviewProvider {
    static var previews: some View { iPhoneRootView() }
}
#endif

