import SwiftUI
import WatchKit

struct WatchRootView: View {
    @AppStorage(MeerkatColorPreference.key) private var meerkatColor = MeerkatColor.brown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isBreakSuggested = false
    @State private var isBreakSuggestionRaised = false
    @State private var session: WorkSession = .idle
    @State private var selectedWorkPage: WorkPage = .controls

    private enum WorkPage: Hashable {
        case controls, workTime, fatigue
    }

    private enum WorkSession: Equatable {
        case idle
        case working(since: Date, completedTime: TimeInterval)
        case resting(completedTime: TimeInterval)
    }

    var body: some View {
        ZStack {
            WatchPalette.background.ignoresSafeArea()

            switch session {
            case .idle:
                titledScreen { idleContent }
                    .transition(.opacity)
            case .working(let startedAt, let completedTime):
                if isBreakSuggested {
                    titledScreen { breakContent }
                        .transition(.opacity)
                } else {
                    monitoringContent(startedAt: startedAt, completedTime: completedTime)
                        .transition(.opacity)
                }
            case .resting(let completedTime):
                titledScreen { restingContent(completedTime: completedTime) }
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .foregroundStyle(WatchPalette.text)
        .animation(.smooth(duration: 0.45), value: isBreakSuggested)
        .animation(.smooth(duration: 0.45), value: session)
    }

    private func titledScreen<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            Text("blink")
                .font(.system(.caption2, design: .rounded, weight: .bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 18)
                .frame(height: 44, alignment: .top)

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private var idleContent: some View {
        VStack(spacing: 10) {
            WatchMeerkatView(color: meerkatColor, pose: .face)
                .frame(width: 142, height: 94)
                .accessibilityHidden(true)

            Button("作業を開始") { startWork(completedTime: 0) }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.main)
                .foregroundStyle(WatchPalette.text)
        }
        .padding(.horizontal, 8)
    }

    private func monitoringContent(startedAt: Date, completedTime: TimeInterval) -> some View {
        TabView(selection: $selectedWorkPage) {
            titledScreen { workControls }
                .tag(WorkPage.controls)
            titledScreen { workTimePage(startedAt: startedAt, completedTime: completedTime) }
                .tag(WorkPage.workTime)
            titledScreen { fatiguePage }
                .tag(WorkPage.fatigue)
        }
        .tabViewStyle(.page)
    }

    private var workControls: some View {
        VStack(spacing: 10) {
            Button("休憩", action: pauseWork)
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.main)
            Button("停止", action: stopWork)
                .buttonStyle(.bordered)
        }
        .font(.headline)
        .padding(.horizontal, 20)
    }

    private func workTimePage(startedAt: Date, completedTime: TimeInterval) -> some View {
        statusPage(title: "いい調子です") {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let elapsed = completedTime + max(0, timeline.date.timeIntervalSince(startedAt))
                Text("作業時間 ・ \(Duration.seconds(Int(elapsed)), format: .time(pattern: .hourMinuteSecond))")
                    .monospacedDigit()
            }
        }
    }

    private var fatiguePage: some View {
        statusPage(title: "いい調子です") {
                    Text("疲労度 ・ 未計測")
        }
    }

    private func statusPage<Status: View>(title: String, @ViewBuilder status: () -> Status) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                WatchMeerkatView(color: meerkatColor, pose: .face)
                    .frame(width: 50, height: 36)
                    .frame(width: 52, height: 52)
                    .background(WatchPalette.surface, in: Circle())
                    .accessibilityHidden(true)

                Text(title)
                    .font(.title3.bold())
                    .accessibilityAddTraits(.isHeader)
                status()
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button("休憩をはじめる", action: pauseWork)
                    .font(.headline)
                    .buttonStyle(.borderedProminent)
                    .tint(WatchPalette.main)
                    .padding(.top, 4)
            }
            .multilineTextAlignment(.center)
            .frame(maxHeight: .infinity)

            header
                .padding(.vertical, 6)
                .padding(.trailing, 12)
                .offset(y: -8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 5)
    }

    private var breakContent: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let artworkHeight = size.width * 1.75

            ZStack {
                WatchMeerkatView(color: meerkatColor, pose: .fullBody)
                    .frame(width: size.width * 1.34, height: artworkHeight)
                    .rotationEffect(.degrees(-12))
                    .position(
                        x: size.width * 0.73,
                        y: isBreakSuggestionRaised ? size.height * 0.94 : size.height + artworkHeight
                    )
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)

                VStack(spacing: 6) {
                    Text("ひと息つこう")
                        .font(.headline.bold())
                        .accessibilityAddTraits(.isHeader)

                    Button("休憩する", action: pauseWork)
                        .font(.headline)
                        .buttonStyle(.borderedProminent)
                        .tint(WatchPalette.main)
                }
                .padding(.horizontal, 16)
                .frame(width: size.width)
                .position(x: size.width / 2, y: size.height * (isBreakSuggestionRaised ? 0.31 : 0.56))
            }
        }
        .task { await playBreakSuggestion() }
    }

    private func playBreakSuggestion() async {
        do {
            if reduceMotion {
                isBreakSuggestionRaised = true
            } else {
                try await Task.sleep(for: .milliseconds(70))
                withAnimation(.easeOut(duration: 0.35)) { isBreakSuggestionRaised = true }
            }
            try await Task.sleep(for: .seconds(2.5))
            if !reduceMotion {
                withAnimation(.easeIn(duration: 0.35)) { isBreakSuggestionRaised = false }
                try await Task.sleep(for: .milliseconds(350))
            }
            isBreakSuggested = false
        } catch {
            // The presentation is canceled if the user starts a break.
        }
    }

    private func restingContent(completedTime: TimeInterval) -> some View {
        VStack(spacing: 10) {
            VStack(spacing: 3) {
                WatchMeerkatView(color: meerkatColor, pose: .resting)
                    .frame(width: 42, height: 42)

                Text("ひと休み中")
                    .font(.headline.bold())

                Text("遠くを20秒見てみよう")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(height: 94)

            Button("再開") { startWork(completedTime: completedTime) }
                .buttonStyle(.bordered)
        }
        .padding(.horizontal, 8)
    }

    private func startWork(completedTime: TimeInterval) {
        selectedWorkPage = .controls
        session = .working(since: .now, completedTime: completedTime)
        WKInterfaceDevice.current().play(.click)
    }

    private func pauseWork() {
        guard case .working(let startedAt, let completedTime) = session else { return }
        session = .resting(completedTime: completedTime + max(0, Date.now.timeIntervalSince(startedAt)))
        isBreakSuggested = false
        WKInterfaceDevice.current().play(.success)
    }

    private func stopWork() {
        session = .idle
        isBreakSuggested = false
    }

    private var header: some View {
        HStack {
            Spacer()
            Button {
                isBreakSuggestionRaised = false
                isBreakSuggested = true
            } label: {
                Image(systemName: "bell.badge")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("休憩通知をプレビュー")
        }
        .font(.system(.caption2, design: .rounded, weight: .bold))
    }
}

private enum WatchPalette {
    static let background = Color(red: 0.965, green: 0.953, blue: 0.988)
    static let surface = Color.white
    static let main = Color(red: 0.788, green: 0.710, blue: 0.996)
    static let text = Color(red: 0.161, green: 0.141, blue: 0.231)
}

struct WatchRootView_Previews: PreviewProvider {
    static var previews: some View {
        WatchRootView()
    }
}
