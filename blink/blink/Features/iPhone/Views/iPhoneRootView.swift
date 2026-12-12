import FirebaseAuth
import SwiftUI
#if os(iOS)
import UIKit
#endif

struct iPhoneRootView: View {
    @StateObject private var store = iPhoneStore()
    @StateObject private var history = SessionHistory()
    @ObservedObject private var macConnection = MacConnectionStatus.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var today = Calendar.autoupdatingCurrent.startOfDay(for: .now)
    @State private var selectedTab: iPhoneTab = .home
    @State private var reportPath: [ReportMetric] = []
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
        .environment(\.colorScheme, .light)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                refreshToday()
                requireAuthentication()
            }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshToday()
        }
        #endif
    }

    private func refreshToday() {
        today = Calendar.autoupdatingCurrent.startOfDay(for: .now)
    }

    private func requireAuthentication() {
        if Auth.auth().currentUser == nil {
            hasCompletedOnboarding = false
        }
    }

    private struct HistoryRequest: Equatable {
        let phase: ScenePhase
        let isSettings: Bool
        let reloadCount: Int
    }

    private var animatedTabSelection: Binding<iPhoneTab> {
        Binding(
            get: { selectedTab },
            set: { selectTab($0) }
        )
    }

    private func selectTab(_ tab: iPhoneTab) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
            reportPath.removeAll()
            selectedTab = tab
        }
    }

    private var mainInterface: some View {
        ZStack(alignment: .bottom) {
            iPhoneTheme.background.ignoresSafeArea()

            NavigationStack(path: $reportPath) {
                TabView(selection: $selectedTab) {
                    HomeView(
                        store: store,
                        history: history,
                        today: today,
                        isMacConnected: macConnection.isConnected,
                        isSelected: selectedTab == .home
                    ) {
                        selectTab(.report)
                    }
                        .tag(iPhoneTab.home)
                    ReportView(today: today, selectedTab: animatedTabSelection)
                        .tag(iPhoneTab.report)
                    SettingsView(history: history, isMacConnected: macConnection.isConnected, selectedTab: animatedTabSelection)
                        .tag(iPhoneTab.settings)
                }
                #if os(iOS)
                .tabViewStyle(.page(indexDisplayMode: .never))
                .toolbar(.hidden, for: .navigationBar)
                #endif
                .background(iPhoneTheme.background, ignoresSafeAreaEdges: .all)
                .navigationDestination(for: ReportMetric.self) { metric in
                    ReportDetailView(metric: metric, today: today)
                    #if os(iOS)
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 20)
                                .onEnded { gesture in
                                    guard gesture.startLocation.x <= 32,
                                          gesture.translation.width >= 60,
                                          gesture.translation.width > abs(gesture.translation.height) else { return }
                                    selectTab(.report)
                                }
                        )
                    #endif
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            FloatingTabBar(selectedTab: animatedTabSelection)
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

