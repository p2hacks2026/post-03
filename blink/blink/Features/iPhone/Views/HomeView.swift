import SwiftUI

struct HomeView: View {
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @ObservedObject var store: iPhoneStore
    let history: SessionHistory
    let today: Date
    let isMacConnected: Bool
    let isSelected: Bool
    let showReport: () -> Void
    #if os(iOS)
    @State private var shareCard: RecordCardShareActivity.Card?
    @State private var isPreparingShare = false
    @State private var shareFailed = false
    @State private var shareErrorMessage = ""
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // ヘッダー
                HStack(alignment: .center) {
                    Text(DisplayDateFormat.fullDate.string(from: today))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(iPhoneTheme.textPrimary)
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isMacConnected ? iPhoneTheme.accentPurple : Color.gray)
                            .frame(width: 7, height: 7)
                        Text(isMacConnected ? "接続中" : "未接続")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(iPhoneTheme.textSecondary)
                    }
                }

                // キャラクターカード
                VStack(spacing: 16) {
                    HomeMeerkatView(
                        color: meerkatColor.selection,
                        isSelected: isSelected
                    )

                    Text(store.currentStatusText)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(iPhoneTheme.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .iPhoneCard(backgroundColor: iPhoneTheme.softPurple.opacity(0.55), cornerRadius: 24)
                #if os(iOS)
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        Task { await prepareShareCard() }
                    } label: {
                        Group {
                            if isPreparingShare {
                                ProgressView()
                            } else {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 14, weight: .medium))
                            }
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(iPhoneTheme.textSecondary)
                    .disabled(isPreparingShare)
                    .accessibilityLabel("今日の記録をシェア")
                    .padding(12)
                }
                #endif

                #if os(iOS)
                HomeSessionCards(history: history, showReport: showReport)
                #endif
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 100)
        }
        #if os(iOS)
        .sheet(item: $shareCard) { card in
            RecordCardShareActivity(card: card)
        }
        .alert("今日の記録をシェア", isPresented: $shareFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(shareErrorMessage)
        }
        #endif
    }

    #if os(iOS)
    @MainActor
    private func prepareShareCard() async {
        guard !isPreparingShare else { return }
        isPreparingShare = true
        defer { isPreparingShare = false }

        do {
            shareCard = try await RecordCardShareActivity.makeCard(day: today, color: meerkatColor.selection)
        } catch let error as RecordCardShareActivity.CardError {
            shareErrorMessage = error.localizedDescription
            shareFailed = true
        } catch {
            shareErrorMessage = "記録を読み込めませんでした。時間をおいてもう一度お試しください。"
            shareFailed = true
        }
    }
    #endif
}

private struct HomeMeerkatView: View {
    private enum Motion: Equatable {
        case blink, tilt, sway, closeUp
        case petLean, petNod

        static let petReactions: [Self] = [.petLean, .petNod]
    }

    private struct Playback: Equatable {
        let isActive: Bool
        let reduceMotion: Bool
        let requestedMotion: Motion?
    }

    let color: MeerkatColor
    let isSelected: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var requestedMotion: Motion?
    @State private var isBlinking = false
    @State private var leanAngle = 0.0
    @State private var swayAngle = 0.0
    @State private var nodOffset: CGFloat = 0
    @State private var nextPetReaction = 0
    @State private var closeUpScale = 1.0

    var body: some View {
        let playback = Playback(
            isActive: isSelected && scenePhase == .active,
            reduceMotion: reduceMotion,
            requestedMotion: requestedMotion
        )

        MeerkatStaticView(color: color, pose: .seated)
            .frame(width: 150, height: 195)
            .scaleEffect(x: 1, y: isBlinking ? 0.97 : 1, anchor: .bottom)
            .rotationEffect(.degrees(leanAngle + swayAngle * 0.25), anchor: .bottom)
            .offset(y: nodOffset)
            .scaleEffect(closeUpScale, anchor: .center)
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onEnded { gesture in
                    guard hypot(gesture.translation.width, gesture.translation.height) <= 40 else { return }
                    pet()
                }
        )
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ミーアキャット")
        .accessibilityAction(named: Text("なでる")) { pet() }
        .task(id: playback) {
            isBlinking = false
            leanAngle = 0
            swayAngle = 0
            nodOffset = 0
            closeUpScale = 1
            guard playback.isActive else {
                requestedMotion = nil
                return
            }
            do {
                if let motion = playback.requestedMotion {
                    try await play(motion)
                    requestedMotion = nil
                } else if !playback.reduceMotion {
                    try await playIdleMotions()
                }
            } catch is CancellationError {
                // The next playback task resets the pose before it starts.
            } catch {
                requestedMotion = nil
            }
        }
    }

    private func playIdleMotions() async throws {
        let clock = ContinuousClock()
        var nextBlink = clock.now + .milliseconds(Int.random(in: 1_600...2_600))
        var nextGesture = clock.now + .seconds(Int.random(in: 14...22))
        var nextCloseUp = clock.now + .seconds(Int.random(in: 45...70))

        while !Task.isCancelled {
            try await clock.sleep(until: min(nextBlink, nextGesture, nextCloseUp))
            let now = clock.now
            if now >= nextCloseUp {
                try await play(.closeUp)
                nextCloseUp = clock.now + .seconds(Int.random(in: 45...70))
                nextBlink = clock.now + .milliseconds(Int.random(in: 1_600...2_600))
            } else if now >= nextGesture {
                try await play(Bool.random() ? .tilt : .sway)
                nextGesture = clock.now + .seconds(Int.random(in: 14...22))
            } else if now >= nextBlink {
                try await play(.blink)
                nextBlink = clock.now + .milliseconds(Int.random(in: 1_600...2_600))
            }
        }
    }

    private func pet() {
        guard isSelected && scenePhase == .active else { return }
        let reactions = Motion.petReactions
        requestedMotion = reactions[nextPetReaction]
        nextPetReaction = (nextPetReaction + 1) % reactions.count
    }

    private func play(_ motion: Motion) async throws {
        try Task.checkCancellation()
        switch motion {
        case .blink:
            let blinkCount = Int.random(in: 0..<5) == 0 ? 2 : 1
            for index in 0..<blinkCount {
                if index > 0 {
                    try await Task.sleep(for: .milliseconds(120))
                }
                isBlinking = true
                try await Task.sleep(for: .milliseconds(140))
                isBlinking = false
            }
        case .tilt:
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { leanAngle = -12 }
            try await Task.sleep(for: .milliseconds(650))
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) { leanAngle = 0 }
            try await Task.sleep(for: .milliseconds(320))
        case .sway:
            for angle in [-14.0, 9.0, -8.0, 0.0] {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { swayAngle = angle }
                try await Task.sleep(for: .milliseconds(160))
            }
        case .closeUp:
            withAnimation(.easeInOut(duration: 0.48)) { closeUpScale = 2.35 }
            try await Task.sleep(for: .milliseconds(1_000))
            isBlinking = true
            try await Task.sleep(for: .milliseconds(160))
            isBlinking = false
            withAnimation(.easeInOut(duration: 0.52)) { closeUpScale = 1 }
            try await Task.sleep(for: .milliseconds(520))
        case .petLean:
            isBlinking = true
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                leanAngle = 9
                swayAngle = -9
            }
            try await Task.sleep(for: .milliseconds(250))
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                swayAngle = 6
            }
            try await Task.sleep(for: .milliseconds(380))
            isBlinking = false
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.28)) {
                leanAngle = 0
                swayAngle = 0
            }
            try await Task.sleep(for: .milliseconds(280))
        case .petNod:
            isBlinking = true
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                nodOffset = 9
            }
            try await Task.sleep(for: .milliseconds(320))
            isBlinking = false
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.28)) {
                nodOffset = 0
            }
            try await Task.sleep(for: .milliseconds(280))
        }
    }
}
