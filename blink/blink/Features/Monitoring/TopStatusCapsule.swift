#if os(macOS)
import AppKit
import SwiftUI

@MainActor
final class TopStatusCapsuleManager: ObservableObject {
    @Published private(set) var isExpanded = false
    @Published private(set) var isShowingRecoveryDetail = false
    @Published private(set) var displayedSize = CGSize(width: 260, height: 32)

    private let compactSize = CGSize(width: 260, height: 32)
    private let dashboardSize = CGSize(width: 400, height: 220)
    private let recoveryDetailSize = CGSize(width: 680, height: 140)
    private let panelSize = CGSize(width: 680, height: 220)
    private var panel: TopStatusCapsulePanel?

    func present(
        measurement: MeasurementController,
        meerkatOverlay: MeerkatOverlayManager
    ) {
        guard panel == nil else { return }

        let panel = TopStatusCapsulePanel(size: panelSize)
        let hostingView = TopStatusHostingView(rootView: TopStatusCapsuleView(
            manager: self,
            measurement: measurement,
            meerkatOverlay: meerkatOverlay
        ))
        hostingView.interactiveSizeProvider = { [weak self] in
            self?.displayedSize ?? .zero
        }
        panel.contentView = hostingView
        self.panel = panel
        panel.presentAtTopCenter()
    }

    func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        isShowingRecoveryDetail = false
        displayedSize = expanded ? dashboardSize : compactSize
    }

    func showRecoveryDetail() {
        isExpanded = true
        isShowingRecoveryDetail = true
        displayedSize = recoveryDetailSize
    }

    func showDashboard() {
        isExpanded = true
        isShowingRecoveryDetail = false
        displayedSize = dashboardSize
    }

    func toggle() {
        setExpanded(!isExpanded)
    }
}

private final class TopStatusCapsulePanel: NSPanel {
    init(size: CGSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func presentAtTopCenter() {
        guard let screen = targetScreen else { return }
        setFrameOrigin(origin(for: frame.size, on: screen))
        orderFrontRegardless()
    }

    private var targetScreen: NSScreen? {
        NSScreen.main ?? NSScreen.screens.first
    }

    private func origin(for size: CGSize, on screen: NSScreen) -> NSPoint {
        // 画面上端に密着させ、MacBookのカメラ／ノッチから
        // そのまま下へ伸びる一続きの黒い領域として見せる。
        // AppKitのフレーム補間中にサブピクセルの隙間が見えないよう、
        // 上端を1ptだけ画面外へ重ねる。
        NSPoint(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.maxY - size.height + 1
        )
    }
}

/// ウィンドウ自体は最大サイズで固定し、黒い表示領域だけにマウス判定を限定する。
/// 透明部分は背後のアプリへクリックを通す。
private final class TopStatusHostingView<Content: View>: NSHostingView<Content> {
    var interactiveSizeProvider: (() -> CGSize)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let size = interactiveSizeProvider?(), size.width > 0, size.height > 0 else {
            return nil
        }
        let rect = NSRect(
            x: (bounds.width - size.width) / 2,
            y: isFlipped ? 0 : bounds.height - size.height,
            width: size.width,
            height: size.height
        )
        guard rect.contains(point) else { return nil }
        return super.hitTest(point)
    }
}

private struct TopStatusCapsuleView: View {
    @ObservedObject var manager: TopStatusCapsuleManager
    @ObservedObject var measurement: MeasurementController
    @ObservedObject var meerkatOverlay: MeerkatOverlayManager
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false
    @State private var hoverExpandTask: Task<Void, Never>?
    @State private var collapseTask: Task<Void, Never>?
    @State private var breakSuggestion: BreakSuggestion?
    @State private var isShowingSettings = false

    // 誤作動防止のホバー待機時間（0.8〜1.0秒の間で調整可能）と自動クローズ時間
    private let hoverExpandDelay: Duration = .milliseconds(800)
    private let autoCollapseDelay: Duration = .seconds(1)
    private let suggestionCollapseDelay: Duration = .seconds(5) // 休憩提案が表示されたあと

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if manager.isExpanded {
                    expandedContent
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else {
                    compactContent
                        .transition(.opacity)
                }
            }
            .padding(manager.isExpanded ? 14 : 4)
            .frame(width: manager.displayedSize.width, height: manager.displayedSize.height)
            .background(capsuleBackground)
            .contentShape(NotchPanelShape(radius: manager.isExpanded ? 20 : 16))
            .onHover(perform: handleHover)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #if !DEBUG
        .background {
            NotificationDemoView(
                meerkatOverlay: meerkatOverlay,
                secondsSinceLastInput: measurement.secondsSinceLastInput,
                hasDetectedInputSinceStart: measurement.hasDetectedInputSinceStart,
                canStartBreak: measurement.hasSession && !measurement.isOnBreak && !measurement.isChanging,
                canEvaluateAutomaticNotifications: measurement.canEvaluateAutomaticNotifications,
                fatigueLevel: measurement.fatigueLevel,
                fatigueScore: measurement.fatigueScore,
                sessionID: measurement.currentSessionID,
                continuousWorkSeconds: measurement.continuousWorkSecondsSinceLongBreak,
                secondsSinceLastBreak: measurement.secondsSinceMicroBreak,
                restNotificationCooldown: measurement.restNotificationCooldown,
                onTakeBreak: measurement.takeBreak
            )
            .hidden()
            .accessibilityHidden(true)
        }
        #endif
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: manager.displayedSize)
        .onChange(of: measurement.isOnBreak) { _, isOnBreak in
            if isOnBreak, breakSuggestion == nil {
                showSuggestion(.shuffled())
            } else if !isOnBreak {
                breakSuggestion = nil
                if manager.isExpanded && !isHovering {
                    scheduleAutoCollapse()
                }
            }
        }
        .onDisappear {
            hoverExpandTask?.cancel()
            collapseTask?.cancel()
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.28), value: manager.isExpanded)
    }

    private func handleHover(_ hovering: Bool) {
        isHovering = hovering
        hoverExpandTask?.cancel()

        if hovering {
            collapseTask?.cancel()
            guard !manager.isExpanded else { return }
            hoverExpandTask = Task { @MainActor in
                try? await Task.sleep(for: hoverExpandDelay)
                guard !Task.isCancelled, isHovering, !manager.isExpanded else { return }
                manager.showDashboard()
            }
        } else {
            guard manager.isExpanded else { return }
            scheduleAutoCollapse()
        }
    }

    private func registerInteraction() {
        collapseTask?.cancel()
        if !isHovering && manager.isExpanded {
            scheduleAutoCollapse()
        }
    }

    private func scheduleAutoCollapse() {
        let delay = breakSuggestion != nil ? suggestionCollapseDelay : autoCollapseDelay
        collapseTask?.cancel()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, !isHovering else { return }
            manager.setExpanded(false)
        }
    }

    private func collapseImmediately() {
        hoverExpandTask?.cancel()
        collapseTask?.cancel()
        manager.setExpanded(false)
    }

    private var compactContent: some View {
        HStack(spacing: 7) {
            MeerkatFaceView(color: meerkatColor.selection)
                .frame(width: 30, height: 22.86)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            // 中央のカメラ／ノッチ部分には情報を置かない。
            Spacer(minLength: 116)

            Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
                .shadow(color: statusColor.opacity(0.65), radius: 4)

            Text(scoreText)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.72))
                .monospacedDigit()

        }
        .padding(.horizontal, 9)
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Bl!nk、\(compactTitle)、\(scoreText)")
    }

    private var expandedContent: some View {
        Group {
            if isShowingSettings {
                settingsContent
            } else if measurement.isOnBreak, let breakSuggestion {
                suggestionContent(breakSuggestion)
            } else if manager.isShowingRecoveryDetail {
                dashboardContent
            } else {
                overviewContent
            }
        }
    }

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Button {
                    isShowingSettings = false
                    registerInteraction()
                } label: {
                    Label("戻る", systemImage: "chevron.left")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)

                Label("設定", systemImage: "gearshape.fill")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            }
            .offset(y: -25)

            SyncAccountSection()
                .environment(\.colorScheme, .dark)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var dashboardContent: some View {
        let summary = measurement.recoverySummary
        let points = Array((summary?.history ?? []).suffix(24))
        let latest = points.last
        let difference = latest.map { max(0, $0.noBreakScore - $0.actualScore) }

        return HStack(spacing: 16) {
            HStack(spacing: 10) {
                MeerkatFaceView(color: meerkatColor.selection)
                    .frame(width: 60, height: 45)

                VStack(alignment: .leading, spacing: 3) {
                    Text("休憩の効果")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.48))
                    Text(summary.map { "\(Int($0.reductionPercentage.rounded()))%軽減" } ?? "計測中")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(recoveryColor)
                        .monospacedDigit()
                    if let difference {
                        Text(String(format: "疲労度 −%.0f", difference))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.52))
                    }
                }
            }
            .frame(width: 150, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                RecoveryComparisonGraph(points: points, accentColor: recoveryColor)
                    .frame(height: 58)
                HStack(spacing: 12) {
                    legend(color: .white.opacity(0.55), title: "休憩なし")
                    legend(color: recoveryColor, title: "実際")
#if DEBUG
                    Spacer()
                    Button {
                        registerInteraction()
                        measurement.playRecoveryBenefitDemo()
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(recoveryColor)
                    .accessibilityLabel("休憩効果のサンプルを再生")
#endif
                }
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .leading, spacing: 7) {
                comparisonRow("休憩なし", value: latest?.noBreakScore)
                comparisonRow("実際", value: latest?.actualScore, accent: true)

                Button {
                    manager.showDashboard()
                    registerInteraction()
                } label: {
                    Label("戻る", systemImage: "chevron.left")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .frame(height: 25)
                        .frame(maxWidth: .infinity)
                        .background(.white.opacity(0.09), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white.opacity(0.72))
            }
            .frame(width: 130)
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 2)
    }

    private var overviewContent: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                ZStack(alignment: .topLeading) {
                    MeerkatFaceView(color: meerkatColor.selection)
                        .frame(width: 60, height: 44.12)
                        .padding(2)
                        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Button {
                        isShowingSettings = true
                        registerInteraction()
                    } label: {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 8, weight: .medium))
                            .frame(width: 17, height: 17)
                            .background(.white.opacity(0.06), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.42))
                    .offset(x: -8, y: -8)
                    .accessibilityLabel("設定と同期アカウント")
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Bl!nk")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.58))
                    Text(expandedTitle)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 2) {
                    Text(scoreText)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    Text("疲労度")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.5))
                }

            }

            HStack(spacing: 7) {
                metric(title: "作業時間", value: elapsedText, icon: "clock")
                metric(title: "瞬き", value: "\(measurement.blinkCount)回", icon: "eye")
                metric(title: "状態", value: fatigueLevelText, icon: "waveform.path.ecg")
                recoveryMetric
            }

            HStack(spacing: 8) {
                if !measurement.hasSession {
                    capsuleButton("計測を始める", icon: "play.fill", prominent: true) {
                        measurement.start()
                    }
                } else if measurement.isOnBreak {
                    capsuleButton("計測を再開", icon: "play.fill", prominent: true) {
                        measurement.resume()
                    }
                } else {
                    capsuleButton("休憩を始める", icon: "cup.and.saucer.fill", prominent: true, collapses: false) {
                        meerkatOverlay.dismiss()
                        measurement.takeBreak()
                        showSuggestion(.shuffled())
                    }
                }

                if measurement.hasSession {
                    capsuleButton("停止", icon: "stop.fill", prominent: false) {
                        measurement.stop()
                    }
                }
            }
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
    }

    private var recoveryMetric: some View {
        Button {
            manager.showRecoveryDetail()
            registerInteraction()
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Label("休憩効果", systemImage: "chart.xyaxis.line")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.48))
                Text(recoveryPercentageText)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(recoveryColor)
                    .lineLimit(1)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(9)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("休憩効果 \(recoveryPercentageText)、詳細を表示")
    }

    private var recoveryComparison: some View {
        let summary = measurement.recoverySummary
        let points = Array((summary?.history ?? []).suffix(24))
        let latest = points.last
        let reduction = summary?.reductionPercentage
        let scoreDifference = latest.map { max(0, $0.noBreakScore - $0.actualScore) }

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text(reduction.map { "休憩で目の負担を \(Int($0.rounded()))%軽減" } ?? "休憩の効果を計測中")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)

                Spacer()

                if let scoreDifference {
                    Text(String(format: "−%.0f", scoreDifference))
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundStyle(recoveryColor)
                        .monospacedDigit()
                }
            }

            HStack(spacing: 8) {
                comparisonValue(
                    title: "休憩なしなら",
                    value: latest.map { String(format: "%.0f", $0.noBreakScore) } ?? "--",
                    color: .white.opacity(0.62)
                )

                Image(systemName: "arrow.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.3))

                comparisonValue(
                    title: "実際の疲労度",
                    value: latest.map { String(format: "%.0f", $0.actualScore) } ?? "--",
                    color: recoveryColor
                )
            }

            RecoveryComparisonGraph(points: points, accentColor: recoveryColor)
                .frame(height: 42)

            HStack(spacing: 10) {
                legend(color: .white.opacity(0.55), title: "休憩なしの予測")
                legend(color: recoveryColor, title: "実際の疲労度")
                Spacer()
#if DEBUG
                Button {
                    registerInteraction()
                    measurement.playRecoveryBenefitDemo()
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                }
                .buttonStyle(.plain)
                .foregroundStyle(recoveryColor)
                .accessibilityLabel("休憩効果のサンプルを再生")
#else
                Text("2本の線の差が休憩のメリット")
                    .font(.system(size: 8.5, weight: .medium, design: .rounded))
                    .foregroundStyle(recoveryColor.opacity(0.82))
#endif
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("休憩による負担軽減、\(summary.map { String(format: "%.0fパーセント", $0.reductionPercentage) } ?? "計測前")")
    }

    private func comparisonValue(title: String, value: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.44))
            Text(value)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundStyle(color)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 5)
        .background(.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func legend(color: Color, title: String) -> some View {
        HStack(spacing: 4) {
            Capsule()
                .fill(color)
                .frame(width: 10, height: 2)
            Text(title)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.48))
        }
    }

    private func comparisonRow(_ title: String, value: Double?, accent: Bool = false) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
            Spacer()
            Text(value.map { String(format: "%.0f", $0) } ?? "--")
                .font(.system(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(accent ? recoveryColor : .white.opacity(0.72))
                .monospacedDigit()
        }
    }

    private var recoveryColor: Color {
        AppTheme.reportPurple
    }

    private func suggestionContent(_ suggestion: BreakSuggestion) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 10) {
                MeerkatFaceView(color: meerkatColor.selection)
                    .frame(width: 30, height: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.category.title)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(suggestionColor(suggestion.category))
                    Text(suggestion.duration)
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.56))
                }
                Spacer()
            }

            Text(suggestion.action)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)

            Text(suggestion.note)
                .font(.system(size: 11.5, weight: .regular, design: .rounded))
                .foregroundStyle(.white.opacity(0.58))
                .lineLimit(2)

            HStack(spacing: 8) {
                capsuleButton("別の提案", icon: "arrow.trianglehead.2.clockwise.rotate.90", prominent: false, collapses: false) {
                    showSuggestion(.shuffled())
                }
                capsuleButton("計測を再開", icon: "play.fill", prominent: true, collapses: true) {
                    measurement.resume()
                    breakSuggestion = nil
                }
            }
        }
        .padding(.horizontal, 3)
        .padding(.vertical, 1)
    }

    private var capsuleBackground: some View {
        NotchPanelShape(radius: manager.isExpanded ? 20 : 16)
            .fill(Color.black.opacity(0.96))
    }

    private func metric(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(title, systemImage: icon)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.48))
            Text(value)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(9)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func capsuleButton(
        _ title: String,
        icon: String,
        prominent: Bool,
        collapses: Bool = true,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            action()
            if collapses {
                collapseImmediately()
            } else {
                registerInteraction()
            }
        } label: {
            Label(title, systemImage: icon)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    prominent ? Color.white : Color.white.opacity(0.10),
                    in: Capsule()
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(prominent ? .black : .white.opacity(0.82))
        .contentShape(Capsule())
        .disabled(measurement.isChanging)
    }

    private func suggestionColor(_ category: BreakSuggestion.Category) -> Color {
        switch category {
        case .eyes: Color(red: 0.42, green: 0.72, blue: 1.0)
        case .body: Color(red: 0.48, green: 0.90, blue: 0.67)
        case .weekend: Color(red: 0.72, green: 0.58, blue: 1.0)
        }
    }

    private func showSuggestion(_ suggestion: BreakSuggestion) {
        hoverExpandTask?.cancel()
        breakSuggestion = suggestion
        manager.setExpanded(true)
        registerInteraction()
    }

    private var compactTitle: String {
        if measurement.isOnBreak { return "休憩中" }
        if measurement.hasSession { return "見守り中" }
        return "計測を始めよう"
    }

    private var recoveryPercentageText: String {
        guard let summary = measurement.recoverySummary else { return "--%軽減" }
        return "\(Int(summary.reductionPercentage.rounded()))%軽減"
    }

    private var expandedTitle: String {
        if measurement.isOnBreak { return "目を休めています" }
        if measurement.hasSession {
            switch measurement.fatigueLevel {
            case "高": return "そろそろ休憩しよう"
            case "中": return "少し疲れがたまっています"
            default: return "集中を静かに見守っています"
            }
        }
        return "今日の目を見守ろう"
    }

    private var scoreText: String {
        guard let score = measurement.fatigueScore else { return "--%" }
        return "\(Int(score.rounded()))%"
    }

    private var fatigueLevelText: String {
        measurement.isOnBreak ? "休憩中" : (measurement.fatigueLevel ?? "計測前")
    }

    private var elapsedText: String {
        let seconds = measurement.workSeconds
        return seconds >= 3600
            ? String(format: "%d:%02d", seconds / 3600, (seconds % 3600) / 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private var statusColor: Color {
        if measurement.isOnBreak { return Color(red: 0.52, green: 0.72, blue: 1.0) }
        switch measurement.fatigueLevel {
        case "高": return Color(red: 1.0, green: 0.48, blue: 0.52)
        case "中": return Color(red: 1.0, green: 0.72, blue: 0.32)
        default: return Color(red: 0.48, green: 0.90, blue: 0.67)
        }
    }
}

private struct RecoveryComparisonGraph: View {
    let points: [ComparisonDataPoint]
    let accentColor: Color

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: proxy.size.height))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: proxy.size.height))
                }
                .stroke(.white.opacity(0.08), lineWidth: 1)

                if points.count >= 2 {
                    differenceArea(in: proxy.size)
                        .fill(
                            LinearGradient(
                                colors: [accentColor.opacity(0.34), accentColor.opacity(0.08)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    linePath(in: proxy.size, value: { $0.noBreakScore })
                        .stroke(
                            .white.opacity(0.48),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round, dash: [3, 3])
                        )

                    linePath(in: proxy.size, value: { $0.actualScore })
                        .stroke(accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                } else {
                    Text("計測を続けると比較が表示されます")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.34))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .clipped()
    }

    private func linePath(
        in size: CGSize,
        value: (ComparisonDataPoint) -> Double
    ) -> Path {
        var path = Path()
        guard points.count >= 2 else { return path }

        for (index, point) in points.enumerated() {
            let x = size.width * CGFloat(index) / CGFloat(points.count - 1)
            let normalized = min(100, max(0, value(point))) / 100
            let y = size.height * CGFloat(1 - normalized)
            if index == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }

    private func differenceArea(in size: CGSize) -> Path {
        var path = Path()
        guard points.count >= 2 else { return path }

        for (index, point) in points.enumerated() {
            let coordinate = coordinate(
                index: index,
                score: point.noBreakScore,
                size: size
            )
            if index == 0 {
                path.move(to: coordinate)
            } else {
                path.addLine(to: coordinate)
            }
        }

        for (index, point) in points.enumerated().reversed() {
            path.addLine(to: coordinate(
                index: index,
                score: point.actualScore,
                size: size
            ))
        }
        path.closeSubpath()
        return path
    }

    private func coordinate(index: Int, score: Double, size: CGSize) -> CGPoint {
        let x = size.width * CGFloat(index) / CGFloat(max(1, points.count - 1))
        let normalized = min(100, max(0, score)) / 100
        return CGPoint(x: x, y: size.height * CGFloat(1 - normalized))
    }
}

/// 画面上端とは直線で接続し、下側だけを控えめに丸めるノッチ用形状。
private struct NotchPanelShape: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.width / 2, rect.height)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - r, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - r),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.closeSubpath()
        return path
    }
}
#endif
