#if os(macOS)
import AppKit
import Combine
import SwiftUI

@MainActor
final class MeerkatOverlayManager: ObservableObject {
    @Published private(set) var isShowing = false

    private var panel: MeerkatPanel?
    private var dismissalTask: Task<Void, Never>?
    private var currentLevel: RestAlertLevel?
    var onBreakStarted: (() -> Void)?

    func show(_ level: RestAlertLevel) {
        guard !isShowing else { return }
        present(level, persistsUntilDismissed: false)
    }

    @discardableResult
    func showPersistent(
        _ level: RestAlertLevel,
        prompt: String,
        canStartBreak: Bool,
        shouldAskSnoozeReason: @escaping () -> Bool,
        onRest: @escaping () -> Void,
        onSnooze: @escaping (SnoozeReason) -> Void,
        onNoResponse: @escaping () -> Void
    ) -> Bool {
        if isShowing && currentLevel == level { return false }
        let startsCrouched = isShowing && currentLevel == .gentle && level != .gentle
        dismissalTask?.cancel()
        dismissalTask = nil
        panel?.orderOut(nil)
        panel = nil
        isShowing = false
        present(
            level,
            persistsUntilDismissed: true,
            startsCrouched: startsCrouched,
            prompt: prompt,
            canStartBreak: canStartBreak,
            shouldAskSnoozeReason: shouldAskSnoozeReason,
            onRest: onRest,
            onSnooze: onSnooze,
            onNoResponse: onNoResponse
        )
        return true
    }

    private func present(
        _ level: RestAlertLevel,
        persistsUntilDismissed: Bool,
        startsCrouched: Bool = false,
        prompt: String? = nil,
        canStartBreak: Bool = false,
        shouldAskSnoozeReason: @escaping () -> Bool = { true },
        onRest: @escaping () -> Void = {},
        onSnooze: @escaping (SnoozeReason) -> Void = { _ in },
        onNoResponse: @escaping () -> Void = {}
    ) {
        isShowing = true
        currentLevel = level
        let start = Date()
        let meerkat = MeerkatAnimationView(
            level: level,
            startDate: start,
            persistsUntilDismissed: persistsUntilDismissed,
            startsCrouched: startsCrouched,
            exitStartedAt: nil
        ) { [weak self] in
            if !persistsUntilDismissed { self?.beginBreak() }
        }
        let content: AnyView
        let panelSize: CGSize
        if persistsUntilDismissed {
            content = AnyView(MeerkatNotificationOverlayView(
                prompt: prompt ?? "",
                level: level,
                startDate: start,
                startsCrouched: startsCrouched,
                canStartBreak: canStartBreak,
                shouldAskSnoozeReason: shouldAskSnoozeReason,
                onRest: onRest,
                onSnooze: onSnooze,
                onNoResponse: onNoResponse
            ))
            panelSize = CGSize(width: 390, height: 220)
        } else {
            content = AnyView(meerkat.scaleEffect(0.28, anchor: .topLeading)
                .frame(width: 140, height: 182, alignment: .topLeading))
            panelSize = CGSize(width: 140, height: 182)
        }
        let panel = MeerkatPanel(content: content, size: panelSize)
        self.panel = panel
        panel.presentAtBottomRight(bottomInset: persistsUntilDismissed ? 18 : 6)

        if !persistsUntilDismissed {
            dismissalTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(level.duration))
                guard !Task.isCancelled else { return }
                self?.dismiss()
            }
        }
    }

    func beginBreak() {
        guard isShowing else { return }
        dismissalTask?.cancel()
        dismiss()
        onBreakStarted?()
    }

    func dismiss() {
        dismissalTask?.cancel()
        dismissalTask = nil
        panel?.orderOut(nil)
        panel = nil
        isShowing = false
        currentLevel = nil
    }
}

@available(*, deprecated, renamed: "MeerkatOverlayManager")
typealias ReminderCoordinator = MeerkatOverlayManager

final class MeerkatPanel: NSPanel {
    init<Content: View>(content: Content, size: CGSize = CGSize(width: 140, height: 182)) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isMovable = false
        becomesKeyOnlyIfNeeded = true
        contentView = NSHostingView(rootView: content)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func presentAtBottomRight(bottomInset: CGFloat = 6) {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: visible.maxX - frame.width - 8, y: visible.minY + bottomInset))
        orderFrontRegardless()
    }
}

private struct MeerkatNotificationOverlayView: View {
    let prompt: String
    let level: RestAlertLevel
    let startDate: Date
    let startsCrouched: Bool
    let canStartBreak: Bool
    let shouldAskSnoozeReason: () -> Bool
    let onRest: () -> Void
    let onSnooze: (SnoozeReason) -> Void
    let onNoResponse: () -> Void
    @State private var isChoosingSnoozeReason = false
    @State private var exitStartedAt: Date?
    @State private var dismissalAction: DismissalAction?
    @State private var hasInteracted = false

    private let bubbleColor = Color(red: 252.0 / 255, green: 247.0 / 255, blue: 235.0 / 255)
    private let inkColor = Color(red: 58.0 / 255, green: 38.0 / 255, blue: 27.0 / 255)
    private let exitDuration: TimeInterval = 0.75

    private enum DismissalAction {
        case rest
        case snooze(SnoozeReason)
        case noResponse
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            VStack(alignment: .leading, spacing: 10) {
                if isChoosingSnoozeReason {
                    HStack {
                        Text("スヌーズする理由")
                            .font(.headline)
                        Spacer(minLength: 4)
                        Button("戻る") { isChoosingSnoozeReason = false }
                            .buttonStyle(.plain)
                            .font(.caption.weight(.medium))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(SnoozeReason.allCases) { reason in
                            choiceButton(reason.title) {
                                beginDismissal(.snooze(reason))
                            }
                        }
                    }
                } else {
                    Text(prompt)
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        choiceButton("休憩する", fillsWidth: false, isDisabled: !canStartBreak) {
                            beginDismissal(.rest)
                        }
                        choiceButton("あとで休憩する", fillsWidth: false) {
                            if shouldAskSnoozeReason() {
                                hasInteracted = true
                                isChoosingSnoozeReason = true
                            } else {
                                beginDismissal(.snooze(.noReason))
                            }
                        }
                    }
                    .controlSize(.small)
                }
            }
            .foregroundStyle(inkColor)
            .padding(14)
            .frame(width: 230, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 14)
                    .fill(bubbleColor)
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(inkColor.opacity(0.18), lineWidth: 1)
                    }
            }
            .opacity(exitStartedAt == nil ? 1 : 0)
            .offset(y: exitStartedAt == nil ? 0 : 12)
            .animation(.easeIn(duration: exitDuration), value: exitStartedAt != nil)

            MeerkatAnimationView(
                level: level,
                startDate: startDate,
                persistsUntilDismissed: true,
                startsCrouched: startsCrouched,
                exitStartedAt: exitStartedAt,
                onTap: {
                    guard canStartBreak else { return }
                    onRest()
                }
            )
            .scaleEffect(0.28, anchor: .topLeading)
            .frame(width: 140, height: 182, alignment: .topLeading)
            .contentShape(Rectangle())
            .accessibilityAddTraits(canStartBreak ? .isButton : [])
            .accessibilityHint(canStartBreak ? "クリックすると休憩を始めます" : "")
        }
        .padding(4)
        .frame(width: 390, height: 220, alignment: .bottomLeading)
        .task(id: exitStartedAt) {
            if exitStartedAt != nil {
                try? await Task.sleep(for: .seconds(exitDuration))
                guard !Task.isCancelled else { return }
                finishDismissal()
                return
            }

            let remaining = max(0, 60 - Date.now.timeIntervalSince(startDate))
            try? await Task.sleep(for: .seconds(remaining))
            guard !Task.isCancelled, !hasInteracted, exitStartedAt == nil else { return }
            beginDismissal(.noResponse)
        }
    }

    private func beginDismissal(_ action: DismissalAction) {
        guard exitStartedAt == nil else { return }
        hasInteracted = true
        dismissalAction = action
        exitStartedAt = .now
    }

    private func choiceButton(
        _ title: String,
        fillsWidth: Bool = true,
        isDisabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let maximumWidth: CGFloat? = fillsWidth ? .infinity : nil
        return Button(action: action) {
            Text(title)
                .font(.subheadline)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: maximumWidth, alignment: .leading)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.white.opacity(0.58), in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(isDisabled || exitStartedAt != nil)
    }

    private func finishDismissal() {
        guard let dismissalAction else { return }
        switch dismissalAction {
        case .rest:
            onRest()
        case .snooze(let reason):
            onSnooze(reason)
        case .noResponse:
            onNoResponse()
        }
    }
}
#endif
