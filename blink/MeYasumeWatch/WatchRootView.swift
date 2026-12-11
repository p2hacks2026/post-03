import SwiftUI
import WatchKit

struct WatchRootView: View {
    @AppStorage(MeerkatColorPreference.key) private var meerkatColor = MeerkatColor.brown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var restNotifications: WatchRestNotificationDelegate
    @ObservedObject private var watchSync = MeerkatWatchColorSync.shared
    @State private var breakSuggestion: BreakSuggestionLevel?
    @State private var showsNotificationPreviewOptions = false
    @State private var isBreakSuggestionRaised = false
    @State private var session: WorkSession = .idle
    @State private var selectedWorkPage: WorkPage = .controls
    @State private var pendingCommand: WatchWorkCommand?
    @State private var commandError = ""
    @State private var showsCommandError = false
    #if DEBUG
    // TODO: Macとの実機連携を確認できたら、画面確認ボタンとプレビュー専用の操作を削除する。
    @State private var isPreviewingWorkSession = false
    @State private var notificationPreviewError: String?
    #endif

    private enum BreakSuggestionLevel: String, CaseIterable, Identifiable {
        case gentle = "控えめ"
        case concerned = "強め"
        case urgent = "緊急"

        var id: Self { self }

        var pulseCount: Int {
            switch self {
            case .gentle, .concerned: 1
            case .urgent: 2
            }
        }

        static let pulseInterval: TimeInterval = 0.85

        var displayDuration: Duration {
            switch self {
            case .gentle: .seconds(2.5)
            case .concerned: .seconds(3.5)
            case .urgent: .seconds(5)
            }
        }

        var haptic: WKHapticType {
            switch self {
            case .gentle, .concerned: .notification
            case .urgent: .retry
            }
        }
    }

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

            if let breakSuggestion {
                titledScreen { breakContent(level: breakSuggestion) }
                    .transition(.opacity)
            } else {
                switch session {
                case .idle:
                    titledScreen { idleContent }
                        .transition(.opacity)
                case .working(let startedAt, let completedTime):
                    monitoringContent(startedAt: startedAt, completedTime: completedTime)
                        .transition(.opacity)
                case .resting:
                    titledScreen { restingContent }
                        .transition(.scale(scale: 0.92).combined(with: .opacity))
                }
            }
        }
        .foregroundStyle(WatchPalette.text)
        .animation(.smooth(duration: 0.45), value: breakSuggestion)
        .animation(.smooth(duration: 0.45), value: session)
        .onChange(of: restNotifications.pendingAction, initial: true) { _, action in
            guard action != nil, let pending = restNotifications.takePendingAction() else { return }
            sendWorkCommand(.pause, notification: pending)
        }
        .disabled(pendingCommand != nil)
        .alert("Macとの通信", isPresented: $showsCommandError) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(commandError)
        }
        #if DEBUG
        .onChange(of: restNotifications.previewActionID, initial: true) { _, action in
            guard action != nil, isPreviewingWorkSession || session == .idle else { return }
            if session == .idle {
                isPreviewingWorkSession = true
                handlePreviewCommand(.start)
            }
            handlePreviewCommand(.pause)
        }
        .alert("通知のプレビュー", isPresented: Binding(
            get: { notificationPreviewError != nil },
            set: { if !$0 { notificationPreviewError = nil } }
        )) {
            Button("閉じる", role: .cancel) {}
        } message: {
            Text(notificationPreviewError ?? "")
        }
        #endif
        .confirmationDialog("休憩通知をプレビュー", isPresented: $showsNotificationPreviewOptions) {
            #if DEBUG
            Button("OS通知を試す") {
                Task {
                    do {
                        try await restNotifications.schedulePreview()
                    } catch {
                        notificationPreviewError = error.localizedDescription
                    }
                }
            }
            #endif
            ForEach(BreakSuggestionLevel.allCases) { level in
                Button(level.rawValue) {
                    isBreakSuggestionRaised = false
                    breakSuggestion = level
                }
            }
        }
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

            if let level = watchSync.fatigueLevel {
                Text("疲労度 ・ \(level.rawValue)")
                    .font(.caption2)
                    .foregroundStyle(WatchPalette.text.opacity(0.7))
            }

            Button(pendingCommand == .start ? "開始中…" : "作業を開始") { sendWorkCommand(.start) }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.main)
                .foregroundStyle(WatchPalette.text)
        }
        .padding(.horizontal, 8)
        #if DEBUG
        .frame(maxHeight: .infinity)
        .overlay(alignment: .bottomLeading) {
            workSessionPreviewButton
                .padding(.leading, 22)
                .padding(.bottom, 10)
        }
        .overlay(alignment: .bottomTrailing) {
            notificationPreviewMenu
                .padding(.trailing, 22)
                .padding(.bottom, 10)
        }
        #endif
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
            Button(pendingCommand == .pause ? "休憩に切り替え中…" : "休憩") { sendWorkCommand(.pause) }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.main)
            Button(pendingCommand == .stop ? "停止中…" : "停止") { sendWorkCommand(.stop) }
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
            Text("疲労度 ・ \(watchSync.fatigueLevel?.rawValue ?? "未計測")")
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

                Button(pendingCommand == .pause ? "休憩に切り替え中…" : "休憩") { sendWorkCommand(.pause) }
                    .font(.headline)
                    .buttonStyle(.borderedProminent)
                    .tint(WatchPalette.main)
                    .padding(.top, 4)
            }
            .multilineTextAlignment(.center)
            .frame(maxHeight: .infinity)

            notificationPreviewMenu
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.vertical, 6)
                .padding(.trailing, 12)
                .offset(y: -8)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 5)
    }

    private func breakContent(level: BreakSuggestionLevel) -> some View {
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

                    Button(pendingCommand == .pause ? "休憩に切り替え中…" : "休憩する") { sendWorkCommand(.pause) }
                        .font(.headline)
                        .buttonStyle(.borderedProminent)
                        .tint(WatchPalette.main)
                        .disabled(session == .idle)
                }
                .padding(.horizontal, 16)
                .frame(width: size.width)
                .position(x: size.width / 2, y: size.height * (isBreakSuggestionRaised ? 0.31 : 0.56))
            }
        }
        .task(id: level) { await playBreakSuggestion(level: level) }
    }

    private func playBreakSuggestion(level: BreakSuggestionLevel) async {
        do {
            try Task.checkCancellation()
            async let haptics: Void = playHaptics(level: level)
            if reduceMotion {
                isBreakSuggestionRaised = true
            } else {
                try await Task.sleep(for: .milliseconds(70))
                withAnimation(.easeOut(duration: 0.35)) { isBreakSuggestionRaised = true }
            }
            try await Task.sleep(for: level.displayDuration)
            await haptics
            if !reduceMotion {
                withAnimation(.easeIn(duration: 0.35)) { isBreakSuggestionRaised = false }
                try await Task.sleep(for: .milliseconds(350))
            }
            breakSuggestion = nil
        } catch {
            // The presentation is canceled if the user starts a break.
        }
    }

    @MainActor
    private func playHaptics(level: BreakSuggestionLevel) async {
        for pulse in 0..<level.pulseCount {
            if pulse > 0 {
                try? await Task.sleep(for: .seconds(BreakSuggestionLevel.pulseInterval))
            }
            guard !Task.isCancelled else { return }
            WKInterfaceDevice.current().play(level.haptic)
        }
    }

    private var restingContent: some View {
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

            Button(pendingCommand == .resume ? "再開中…" : "再開") { sendWorkCommand(.resume) }
                .buttonStyle(.bordered)
        }
        .padding(.horizontal, 8)
    }

    private func sendWorkCommand(_ command: WatchWorkCommand, notification: WatchRestAction? = nil) {
        #if DEBUG
        if isPreviewingWorkSession && notification == nil {
            handlePreviewCommand(command)
            return
        }
        #endif
        guard pendingCommand == nil else { return }
        pendingCommand = command
        Task { @MainActor in
            let reply = await watchSync.sendWorkCommand(command, notification: notification)
            pendingCommand = nil
            if let error = reply.error {
                commandError = error
                showsCommandError = true
                return
            }
            switch reply.phase {
            case .working:
                guard let startedAt = reply.startedAt else {
                    commandError = "Macの計測開始時刻を確認できませんでした。"
                    showsCommandError = true
                    return
                }
                if command == .start || command == .resume { selectedWorkPage = .controls }
                session = .working(since: startedAt, completedTime: reply.completedSeconds)
            case .resting:
                session = .resting(completedTime: reply.completedSeconds)
            case .idle:
                session = .idle
            case nil:
                return
            }
            #if DEBUG
            if notification != nil { isPreviewingWorkSession = false }
            #endif
            breakSuggestion = nil
            WKInterfaceDevice.current().play(.success)
        }
    }

    #if DEBUG
    private var workSessionPreviewButton: some View {
        Button {
            isPreviewingWorkSession = true
            handlePreviewCommand(.start)
        } label: {
            Text("画面を試す")
                .font(.caption2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Mac未接続で作業画面をプレビュー")
    }

    private func handlePreviewCommand(_ command: WatchWorkCommand) {
        let now = Date.now
        switch (command, session) {
        case (.start, .idle):
            selectedWorkPage = .controls
            session = .working(since: now, completedTime: 0)
        case (.pause, .working(let startedAt, let completedTime)):
            session = .resting(completedTime: completedTime + max(0, now.timeIntervalSince(startedAt)))
        case (.resume, .resting(let completedTime)):
            selectedWorkPage = .controls
            session = .working(since: now, completedTime: completedTime)
        case (.stop, _):
            session = .idle
            isPreviewingWorkSession = false
        default:
            return
        }
        breakSuggestion = nil
    }
    #endif

    private var notificationPreviewMenu: some View {
        Button {
            showsNotificationPreviewOptions = true
        } label: {
            Image(systemName: "bell.badge")
                .font(.caption)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("休憩通知をプレビュー")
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
            .environmentObject(WatchRestNotificationDelegate())
    }
}
