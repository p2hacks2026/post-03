#if os(macOS)
import AppKit
import Combine
import SwiftUI

@MainActor
final class MeerkatOverlayManager: ObservableObject {
    @Published private(set) var isShowing = false
    @Published var selectedColor: MeerkatColor = .brown

    private var panel: MeerkatPanel?
    private var dismissalTask: Task<Void, Never>?
    private var currentLevel: RestAlertLevel?
    var onBreakStarted: (() -> Void)?

    func show(_ level: RestAlertLevel) {
        guard !isShowing else { return }
        present(level, persistsUntilDismissed: false)
    }

    func showPersistent(_ level: RestAlertLevel) {
        guard currentLevel != level || !isShowing else { return }
        let startsCrouched = isShowing && currentLevel == .gentle && level != .gentle
        dismissalTask?.cancel()
        dismissalTask = nil
        panel?.orderOut(nil)
        panel = nil
        isShowing = false
        present(level, persistsUntilDismissed: true, startsCrouched: startsCrouched)
    }

    private func present(
        _ level: RestAlertLevel,
        persistsUntilDismissed: Bool,
        startsCrouched: Bool = false
    ) {
        isShowing = true
        currentLevel = level
        let start = Date()
        let view = MeerkatAnimationView(
            color: selectedColor,
            level: level,
            startDate: start,
            persistsUntilDismissed: persistsUntilDismissed,
            startsCrouched: startsCrouched
        ) { [weak self] in
            if !persistsUntilDismissed { self?.beginBreak() }
        }
        .scaleEffect(0.28, anchor: .topLeading)
        .frame(width: 140, height: 182, alignment: .topLeading)
        let panel = MeerkatPanel(content: view, ignoresMouseEvents: persistsUntilDismissed)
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
    init<Content: View>(content: Content, ignoresMouseEvents: Bool = false) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 140, height: 182),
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
        self.ignoresMouseEvents = ignoresMouseEvents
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
#endif
