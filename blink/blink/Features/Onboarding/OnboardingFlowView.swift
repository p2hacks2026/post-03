#if os(iOS)
import AuthenticationServices
import AVFoundation
import SwiftUI

enum NotificationPersonality: String, CaseIterable, Identifiable {
    case gentle
    case balanced
    case clear

    var id: String { rawValue }
    var title: String {
        switch self {
        case .gentle: "やさしく"
        case .balanced: "バランス"
        case .clear: "しっかり"
        }
    }
    var detail: String {
        switch self {
        case .gentle: "区切りを待って静かに"
        case .balanced: "疲れと操作状況から判断"
        case .clear: "必要なときははっきり"
        }
    }
    var pose: MeerkatPose {
        switch self {
        case .gentle: .gentle
        case .balanced: .sign
        case .clear: .angry
        }
    }
}

struct OnboardingFlowView: View {
    private enum Step: Int, CaseIterable {
        case splash, welcome, blink, personality, signIn, ready
    }

    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("notificationPersonality") private var savedPersonality = NotificationPersonality.balanced.rawValue
    @AppStorage("appleAccountUserIdentifier") private var appleAccountUserIdentifier = ""

    @State private var step = Step.splash
    @State private var selectedPersonality = NotificationPersonality.balanced
    @State private var cameraState: CameraState = .notRequested
    @State private var signInError: String?
    @State private var contentVisible = false

    private enum CameraState: Equatable {
        case notRequested, requesting, allowed, denied
    }

    var body: some View {
        ZStack {
            background

            if step == .splash {
                splash
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else {
                page
                    .opacity(contentVisible ? 1 : 0)
                    .offset(x: contentVisible ? 0 : 18)
            }
        }
        .task {
            selectedPersonality = NotificationPersonality(rawValue: savedPersonality) ?? .balanced
            guard step == .splash else { return }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 500 : 2300))
            transition(to: .welcome)
        }
        .alert("Apple Accountに接続できませんでした", isPresented: Binding(
            get: { signInError != nil },
            set: { if !$0 { signInError = nil } }
        )) {
            Button("閉じる", role: .cancel) { signInError = nil }
        } message: {
            Text(signInError ?? "時間をおいてもう一度お試しください。")
        }
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color(red: 0.98, green: 0.97, blue: 1.0),
                Color(red: 0.94, green: 0.92, blue: 0.99)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    private var splash: some View {
        SplashMeerkatView(reduceMotion: reduceMotion)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Me-yasume")
    }

    private var page: some View {
        VStack(spacing: 0) {
            HStack {
                if step != .welcome {
                    Button {
                        goBack()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("前に戻る")
                }

                Spacer()

                Text("\(step.rawValue) / 5")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                Button("スキップ") {
                    transition(to: .signIn)
                }
                .font(.subheadline.weight(.semibold))
                .opacity(step == .signIn || step == .ready ? 0 : 1)
                .disabled(step == .signIn || step == .ready)
            }
            .frame(height: 44)
            .padding(.horizontal)

            Group {
                switch step {
                case .welcome: welcomePage
                case .blink: blinkPage
                case .personality: personalityPage
                case .signIn: signInPage
                case .ready: readyPage
                case .splash: EmptyView()
                }
            }
            .id(step)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .move(edge: .trailing)),
                removal: .opacity.combined(with: .move(edge: .leading))
            ))
        }
    }

    private var welcomePage: some View {
        OnboardingPage(
            title: "休むタイミングをお知らせ",
            message: "集中の区切りを見つけて、必要なときだけ会いにきます。",
            buttonTitle: "会いにいく",
            action: { transition(to: .blink) }
        ) {
            LivingMeerkatView(pose: .gentle, entrance: true)
        }
    }

    private var blinkPage: some View {
        OnboardingPage(
            title: "瞬きの見守りを準備",
            message: cameraMessage,
            buttonTitle: cameraButtonTitle,
            action: handleCameraButton,
            secondaryTitle: cameraState == .notRequested ? "あとで試す" : nil,
            secondaryAction: { transition(to: .personality) }
        ) {
            LivingMeerkatView(pose: cameraState == .allowed ? .resting : .gentle, emphasizesBlink: true)
                .overlay(alignment: .topTrailing) {
                    if cameraState == .allowed {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.green)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
        }
    }

    private var personalityPage: some View {
        VStack(spacing: 16) {
            LivingMeerkatView(pose: selectedPersonality.pose)
                .frame(maxHeight: 300)

            Text("どんな知らせ方がいい？")
                .font(.title2.bold())
                .multilineTextAlignment(.center)

            VStack(spacing: 10) {
                ForEach(NotificationPersonality.allCases) { personality in
                    Button {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.72)) {
                            selectedPersonality = personality
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: selectedPersonality == personality ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selectedPersonality == personality ? iPhoneTheme.accentPurple : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(personality.title).font(.headline)
                                Text(personality.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding()
                        .background(.white.opacity(selectedPersonality == personality ? 0.95 : 0.62), in: .rect(cornerRadius: 18))
                    }
                    .buttonStyle(.plain)
                }
            }

            Button("これにする") {
                savedPersonality = selectedPersonality.rawValue
                transition(to: .signIn)
            }
            .buttonStyle(OnboardingPrimaryButtonStyle())
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
    }

    private var signInPage: some View {
        OnboardingPage(
            title: "記録を引き継ぐ",
            message: "Apple Accountを使うと、休憩記録や設定をほかの端末にも引き継げます。",
            buttonTitle: nil,
            action: {},
            secondaryTitle: "今はしない",
            secondaryAction: { transition(to: .ready) }
        ) {
            LivingMeerkatView(pose: .sign)
        } customAction: {
            SignInWithAppleButton(.continue) { request in
                request.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                switch result {
                case .success(let authorization):
                    guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential else {
                        signInError = "認証情報を読み取れませんでした。"
                        return
                    }
                    appleAccountUserIdentifier = credential.user
                    transition(to: .ready)
                case .failure(let error):
                    signInError = error.localizedDescription
                }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 52)
            .clipShape(.rect(cornerRadius: 14))
            .accessibilityHint("Apple Accountで記録の引き継ぎを設定します")
        }
    }

    private var readyPage: some View {
        OnboardingPage(
            title: "準備完了",
            message: "必要なときだけ会いにくるね。いつでも設定から変更できます。",
            buttonTitle: "見守りを始める",
            action: onComplete
        ) {
            LivingMeerkatView(pose: .gentle, celebrates: true)
        }
    }

    private var cameraMessage: String {
        switch cameraState {
        case .notRequested: "映像は端末内で処理し、保存や送信はしません。"
        case .requesting: "カメラの許可を確認しています。"
        case .allowed: "準備できました。ミーアキャットも一緒に瞬きします。"
        case .denied: "許可はあとから設定で変更できます。"
        }
    }

    private var cameraButtonTitle: String {
        switch cameraState {
        case .notRequested: "カメラを許可する"
        case .requesting: "確認中…"
        case .allowed, .denied: "知らせ方を選ぶ"
        }
    }

    private func handleCameraButton() {
        switch cameraState {
        case .notRequested:
            cameraState = .requesting
            Task {
                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                await MainActor.run {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.72)) {
                        cameraState = allowed ? .allowed : .denied
                    }
                }
            }
        case .requesting:
            break
        case .allowed, .denied:
            transition(to: .personality)
        }
    }

    private func goBack() {
        guard let previous = Step(rawValue: max(Step.welcome.rawValue, step.rawValue - 1)) else { return }
        transition(to: previous)
    }

    private func transition(to next: Step) {
        if reduceMotion {
            step = next
            contentVisible = true
            return
        }
        withAnimation(.easeInOut(duration: 0.24)) { contentVisible = false }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            step = next
            withAnimation(.spring(response: 0.62, dampingFraction: 0.82)) { contentVisible = true }
        }
    }
}

private struct OnboardingPage<Hero: View, CustomAction: View>: View {
    let title: String
    let message: String
    let buttonTitle: String?
    let action: () -> Void
    var secondaryTitle: String?
    var secondaryAction: (() -> Void)?
    @ViewBuilder let hero: () -> Hero
    @ViewBuilder let customAction: () -> CustomAction

    init(
        title: String,
        message: String,
        buttonTitle: String?,
        action: @escaping () -> Void,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        @ViewBuilder hero: @escaping () -> Hero,
        @ViewBuilder customAction: @escaping () -> CustomAction
    ) {
        self.title = title
        self.message = message
        self.buttonTitle = buttonTitle
        self.action = action
        self.secondaryTitle = secondaryTitle
        self.secondaryAction = secondaryAction
        self.hero = hero
        self.customAction = customAction
    }

    init(
        title: String,
        message: String,
        buttonTitle: String?,
        action: @escaping () -> Void,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        @ViewBuilder hero: @escaping () -> Hero
    ) where CustomAction == EmptyView {
        self.init(
            title: title,
            message: message,
            buttonTitle: buttonTitle,
            action: action,
            secondaryTitle: secondaryTitle,
            secondaryAction: secondaryAction,
            hero: hero,
            customAction: { EmptyView() }
        )
    }

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 0)
            hero()
                .frame(maxHeight: 360)
            Text(title)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 330)
            Spacer(minLength: 4)
            customAction()
            if let buttonTitle {
                Button(buttonTitle, action: action)
                    .buttonStyle(OnboardingPrimaryButtonStyle())
            }
            if let secondaryTitle, let secondaryAction {
                Button(secondaryTitle, action: secondaryAction)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 30)
    }
}

private struct SplashMeerkatView: View {
    let reduceMotion: Bool
    @State private var appeared = false
    @State private var peeked = false

    var body: some View {
        VStack(spacing: 8) {
            Text("Me-yasume")
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .foregroundStyle(iPhoneTheme.textPrimary)
                .blur(radius: appeared ? 0 : 9)
                .opacity(appeared ? 1 : 0)

            LivingMeerkatView(pose: .gentle, entrance: true)
                .frame(width: 250, height: 325)
                .offset(y: peeked ? 0 : 250)
        }
        .task {
            if reduceMotion {
                appeared = true
                peeked = true
            } else {
                withAnimation(.easeOut(duration: 0.7)) { appeared = true }
                try? await Task.sleep(for: .milliseconds(320))
                withAnimation(.spring(response: 0.9, dampingFraction: 0.72)) { peeked = true }
            }
        }
    }
}

private struct LivingMeerkatView: View {
    let pose: MeerkatPose
    var entrance = false
    var emphasizesBlink = false
    var celebrates = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 12.0 : 1.0 / 60.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let blinking = emphasizesBlink && Int(time * 10).isMultiple(of: 31)
            MeerkatStaticView(color: .brown, pose: blinking ? .resting : pose)
                .frame(width: 250, height: 325)
                .scaleEffect(x: 1 + (reduceMotion ? 0 : sin(time * 2.1) * 0.004), y: 1 + (reduceMotion ? 0 : sin(time * 2.1) * 0.008), anchor: .bottom)
                .rotationEffect(.degrees(reduceMotion ? 0 : sin(time * (celebrates ? 5.2 : 1.8)) * (celebrates ? 2.4 : 0.8)), anchor: .bottom)
                .offset(y: reduceMotion ? 0 : sin(time * 2.1) * 2)
        }
        .frame(width: 250, height: 325)
        .offset(y: entrance && !entered ? 190 : 0)
        .opacity(entrance && !entered ? 0.15 : 1)
        .task {
            guard entrance else { entered = true; return }
            if reduceMotion {
                entered = true
            } else {
                withAnimation(.spring(response: 0.85, dampingFraction: 0.7)) { entered = true }
            }
        }
    }
}

private struct OnboardingPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(iPhoneTheme.accentPurple.opacity(configuration.isPressed ? 0.78 : 1), in: .rect(cornerRadius: 16))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

#if DEBUG
#Preview("Onboarding") {
    OnboardingFlowView(onComplete: {})
}
#endif
#else
import SwiftUI

// The project currently shares one target between iOS and macOS. Keeping a
// no-op definition here lets the common source graph compile on macOS while
// the onboarding UI and Apple authorization remain iOS-only.
struct OnboardingFlowView: View {
    let onComplete: () -> Void

    var body: some View { EmptyView() }
}
#endif
