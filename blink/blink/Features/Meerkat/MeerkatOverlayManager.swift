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

    func showPersistent(
        _ level: RestAlertLevel,
        prompt: String,
        canStartBreak: Bool,
        onRest: @escaping () -> Void,
        onSnooze: @escaping () -> Void
    ) {
        if isShowing && currentLevel == level { return }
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
            onRest: onRest,
            onSnooze: onSnooze
        )
    }

    private func present(
        _ level: RestAlertLevel,
        persistsUntilDismissed: Bool,
        startsCrouched: Bool = false,
        prompt: String? = nil,
        canStartBreak: Bool = false,
        onRest: @escaping () -> Void = {},
        onSnooze: @escaping () -> Void = {}
    ) {
        isShowing = true
        currentLevel = level
        let start = Date()
        let meerkat = MeerkatAnimationView(
            level: level,
            startDate: start,
            persistsUntilDismissed: persistsUntilDismissed,
            startsCrouched: startsCrouched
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
                onRest: onRest,
                onSnooze: onSnooze
            ))
            panelSize = CGSize(width: 450, height: 190)
        } else {
            content = AnyView(meerkat.scaleEffect(0.28, anchor: .topLeading)
                .frame(width: 140, height: 182, alignment: .topLeading))
            panelSize = CGSize(width: 140, height: 182)
        }
        let panel = MeerkatPanel(content: content, size: panelSize)
        self.panel = panel
        panel.presentAtBottomRight()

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

    func presentAtBottomRight() {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: visible.maxX - frame.width - 8, y: visible.minY + 6))
        orderFrontRegardless()
    }
}

private struct MeerkatNotificationOverlayView: View {
    let prompt: String
    let level: RestAlertLevel
    let startDate: Date
    let startsCrouched: Bool
    let canStartBreak: Bool
    let onRest: () -> Void
    let onSnooze: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 12) {
                Text(prompt)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("休憩する", action: onRest)
                        .buttonStyle(.borderedProminent)
                        .disabled(!canStartBreak)
                    Button("もう少し後で", action: onSnooze)
                        .buttonStyle(.bordered)
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(width: 282, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(.quaternary, lineWidth: 1)
            }

            MeerkatAnimationView(
                level: level,
                startDate: startDate,
                persistsUntilDismissed: true,
                startsCrouched: startsCrouched,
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
        .frame(width: 450, height: 190, alignment: .bottomLeading)
    }
}
#endif
