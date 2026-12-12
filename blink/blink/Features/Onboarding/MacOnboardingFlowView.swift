#if os(macOS)
import AuthenticationServices
import AVFoundation
import CryptoKit
import FirebaseAuth
import FirebaseCore
import Security
import SwiftUI

private enum MacNotificationPersonality: String, CaseIterable, Identifiable {
    case gentle, balanced, clear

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

    var level: RestAlertLevel {
        switch self {
        case .gentle: .gentle
        case .balanced: .concerned
        case .clear: .urgent
        }
    }
}

struct MacRootView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage("hasCompletedMacOnboardingV1") private var hasCompletedOnboarding = false

    @ObservedObject var measurement: MeasurementController
    @ObservedObject var meerkatOverlay: MeerkatOverlayManager

    var body: some View {
        Group {
            if hasCompletedOnboarding {
                // The onboarding window is never the app's main UI. After completion,
                // the product continues from its menu-bar interface in every build.
                Color.clear.onAppear { dismissWindow(id: "mac-onboarding") }
            } else {
                MacOnboardingFlowView {
                    withAnimation(.smooth(duration: 0.55)) {
                        hasCompletedOnboarding = true
                    }
                }
                .transition(.opacity)
            }
        }
        .task(id: hasCompletedOnboarding) {
            if hasCompletedOnboarding, Auth.auth().currentUser == nil {
                hasCompletedOnboarding = false
                return
            }
            guard !hasCompletedOnboarding else { return }
            await measurement.prepareMeasurementEngine()
        }
    }
}

struct MacOnboardingFlowView: View {
    private enum Step: Int, CaseIterable {
        case splash, welcome, camera, personality, signIn, ready
    }

    private enum CameraState: Equatable {
        case notRequested, requesting, allowed, denied
    }

    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("notificationPersonality") private var savedPersonality = MacNotificationPersonality.balanced.rawValue
    @AppStorage("appleAccountUserIdentifier") private var appleAccountUserIdentifier = ""

    @State private var step = Step.splash
    @State private var selectedPersonality = MacNotificationPersonality.balanced
    @State private var cameraState: CameraState = .notRequested
    @State private var pageDirection = 1.0
    @State private var animationStart = Date.now
    @State private var appleSignInNonce: String?
    @State private var isSigningInWithApple = false
    @State private var signInError: String?

    var body: some View {
        ZStack {
            background

            if step == .splash {
                splash
                    .transition(.opacity.combined(with: .scale(scale: 0.985)))
            } else {
                VStack(spacing: 0) {
                    navigationBar
                    page
                }
                .transition(.opacity)
            }
        }
        .frame(minWidth: 880, minHeight: 620)
        .task {
            selectedPersonality = MacNotificationPersonality(rawValue: savedPersonality) ?? .balanced
            guard step == .splash else { return }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 450 : 1800))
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
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 1.0, green: 0.98, blue: 0.97),
                    Color(red: 0.96, green: 0.94, blue: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color.pink.opacity(0.13))
                .frame(width: 440)
                .blur(radius: 2)
                .offset(x: 390, y: -260)
            Circle()
                .fill(Color.purple.opacity(0.10))
                .frame(width: 360)
                .offset(x: -430, y: 300)
        }
        .ignoresSafeArea()
    }

    private var splash: some View {
        VStack(spacing: 2) {
            Text("Bl!nk")
                .font(.system(size: 48, weight: .bold, design: .rounded))
                .foregroundStyle(.primary)
            Text("目を休めるきっかけを、集中の区切りに。")
                .font(.title3)
                .foregroundStyle(.secondary)

            animatedMeerkat(level: .gentle, startsCrouched: true)
                .frame(width: 260, height: 338)
                .padding(.top, 16)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Bl!nk。目を休めるきっかけを、集中の区切りに。")
    }

    private var navigationBar: some View {
        HStack {
            if step != .welcome {
                Button {
                    goBack()
                } label: {
                    Image(systemName: "chevron.left")
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .accessibilityLabel("前に戻る")
            } else {
                Color.clear.frame(width: 34, height: 34)
            }

            Spacer()
            MacOnboardingProgress(current: step.rawValue - Step.welcome.rawValue)
            Spacer()

            Button("スキップ") {
                transition(to: .signIn)
            }
            .buttonStyle(.plain)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .frame(width: 64, alignment: .trailing)
            .opacity(step == .signIn || step == .ready ? 0 : 1)
            .disabled(step == .signIn || step == .ready)
        }
        .padding(.horizontal, 28)
        .padding(.top, 20)
        .frame(height: 64)
    }

    @ViewBuilder
    private var page: some View {
        Group {
            switch step {
            case .welcome: welcomePage
            case .camera: cameraPage
            case .personality: personalityPage
            case .signIn: signInPage
            case .ready: readyPage
            case .splash: EmptyView()
            }
        }
        .id(step)
        .transition(pageTransition)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var welcomePage: some View {
        MacOnboardingPage(
            eyebrow: "WELCOME",
            title: "集中を邪魔せず、\n休むタイミングをお知らせ",
            message: "目の状態と操作の区切りを見つけて、必要なときだけミーアキャットが会いにきます。",
            buttonTitle: "仕組みを見る",
            action: { transition(to: .camera) }
        ) {
            animatedMeerkat(level: .gentle, startsCrouched: true)
        }
    }

    private var cameraPage: some View {
        MacOnboardingPage(
            eyebrow: "PRIVACY",
            title: "カメラ映像は\nMacの外に出ません",
            message: cameraMessage,
            buttonTitle: cameraButtonTitle,
            action: handleCameraButton,
            secondaryTitle: cameraState == .notRequested ? "あとで設定する" : nil,
            secondaryAction: { transition(to: .personality) }
        ) {
            animatedMeerkat(level: cameraState == .allowed ? .gentle : .concerned, startsCrouched: true)
                .overlay(alignment: .topTrailing) {
                    if cameraState == .allowed {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 34))
                            .foregroundStyle(.green)
                            .symbolEffect(.bounce, value: cameraState)
                    }
                }
        }
    }

    private var personalityPage: some View {
        HStack(spacing: 64) {
            animatedMeerkat(level: selectedPersonality.level, startsCrouched: true)
                .frame(width: 330, height: 430)

            VStack(alignment: .leading, spacing: 22) {
                Text("NOTIFICATION")
                    .font(.caption.weight(.bold))
                    .tracking(2.2)
                    .foregroundStyle(.pink)
                Text("どんな知らせ方がいい？")
                    .font(.system(size: 34, weight: .bold, design: .rounded))

                VStack(spacing: 10) {
                    ForEach(MacNotificationPersonality.allCases) { personality in
                        Button {
                            withAnimation(.spring(response: 0.46, dampingFraction: 0.76)) {
                                selectedPersonality = personality
                                animationStart = .now
                            }
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: selectedPersonality == personality ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedPersonality == personality ? .purple : .secondary)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(personality.title).font(.headline)
                                    Text(personality.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 18)
                            .frame(height: 66)
                            .background(.white.opacity(selectedPersonality == personality ? 0.92 : 0.54), in: .rect(cornerRadius: 18))
                            .overlay {
                                RoundedRectangle(cornerRadius: 18)
                                    .stroke(selectedPersonality == personality ? Color.purple.opacity(0.28) : .clear, lineWidth: 1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(width: 390)

                Button("これにする") {
                    savedPersonality = selectedPersonality.rawValue
                    transition(to: .signIn)
                }
                .buttonStyle(MacOnboardingPrimaryButtonStyle())
                .frame(width: 390)
            }
        }
        .padding(.horizontal, 72)
        .padding(.bottom, 34)
    }

    private var signInPage: some View {
        MacOnboardingPage(
            eyebrow: "SYNC",
            title: "最後に、記録を\nApple Accountでつなぐ",
            message: "iPhoneとMacの設定を同期するため、iPhoneと同じApple Accountでのログインが必要です。",
            buttonTitle: nil,
            action: {}
        ) {
            animatedMeerkat(level: .concerned, startsCrouched: false)
        } customAction: {
            SignInWithAppleButton(.continue) { request in
                let nonce = Self.randomNonceString()
                appleSignInNonce = nonce
                signInError = nil
                request.requestedScopes = [.fullName, .email]
                request.nonce = Self.sha256(nonce)
            } onCompletion: { result in
                Task { @MainActor in await completeAppleSignIn(result) }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(width: 340, height: 48)
            .clipShape(.rect(cornerRadius: 12))
            .disabled(isSigningInWithApple)
            .opacity(isSigningInWithApple ? 0.65 : 1)

            if isSigningInWithApple {
                ProgressView("接続中…")
                    .controlSize(.small)
            }
        }
    }

    private var readyPage: some View {
        MacOnboardingPage(
            eyebrow: "READY",
            title: "準備完了",
            message: "メニューバーのBl!nkから計測を始められます。",
            buttonTitle: "完了",
            action: onComplete
        ) {
            animatedMeerkat(level: .gentle, startsCrouched: false)
        }
    }

    private func animatedMeerkat(level: RestAlertLevel, startsCrouched: Bool) -> some View {
        MeerkatAnimationView(
            level: level,
            startDate: animationStart,
            persistsUntilDismissed: true,
            startsCrouched: startsCrouched,
            exitStartedAt: nil,
            onTap: {}
        )
        .scaleEffect(0.55, anchor: .center)
        .frame(width: 330, height: 430)
        .clipped()
        .allowsHitTesting(false)
    }

    private var cameraMessage: String {
        switch cameraState {
        case .notRequested: "瞬きと顔の近さだけを端末内で解析します。映像は保存せず、Firebaseにも送りません。"
        case .requesting: "カメラの許可を確認しています。"
        case .allowed: "準備できました。計測中だけカメラを使います。"
        case .denied: "許可はあとからシステム設定で変更できます。"
        }
    }

    private var cameraButtonTitle: String {
        switch cameraState {
        case .notRequested: "カメラを許可する"
        case .requesting: "確認中…"
        case .allowed, .denied: "知らせ方を選ぶ"
        }
    }

    private var pageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(x: 44 * pageDirection)),
            removal: .opacity.combined(with: .offset(x: -24 * pageDirection))
        )
    }

    private func transition(to next: Step) {
        pageDirection = next.rawValue >= step.rawValue ? 1 : -1
        animationStart = .now
        if reduceMotion {
            step = next
        } else {
            withAnimation(.smooth(duration: 0.58, extraBounce: 0.03)) { step = next }
        }
    }

    private func goBack() {
        guard let previous = Step(rawValue: max(Step.welcome.rawValue, step.rawValue - 1)) else { return }
        transition(to: previous)
    }

    private func handleCameraButton() {
        switch cameraState {
        case .notRequested:
            cameraState = .requesting
            Task {
                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                await MainActor.run {
                    withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) {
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

    @MainActor
    private func completeAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        guard !isSigningInWithApple else { return }
        isSigningInWithApple = true
        defer {
            isSigningInWithApple = false
            appleSignInNonce = nil
        }

        do {
            guard FirebaseApp.app() != nil else { throw MacAppleSignInError.firebaseNotConfigured }
            guard case .success(let authorization) = result,
                  let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let nonce = appleSignInNonce,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                if case .failure(let error) = result { throw error }
                throw MacAppleSignInError.invalidCredential
            }

            let firebaseCredential = OAuthProvider.appleCredential(
                withIDToken: idToken,
                rawNonce: nonce,
                fullName: credential.fullName
            )
            _ = try await Auth.auth().signIn(with: firebaseCredential)
            appleAccountUserIdentifier = credential.user
            transition(to: .ready)
        } catch {
            if let authorizationError = error as? ASAuthorizationError,
               authorizationError.code == .canceled { return }
            signInError = error.localizedDescription
        }
    }

    private static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func randomNonceString(length: Int = 32) -> String {
        precondition(length > 0)
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        while result.count < length {
            var randomBytes = [UInt8](repeating: 0, count: 16)
            guard SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes) == errSecSuccess else {
                fatalError("Unable to generate a secure nonce")
            }
            for random in randomBytes where result.count < length && Int(random) < characters.count {
                result.append(characters[Int(random)])
            }
        }
        return result
    }
}

private enum MacAppleSignInError: LocalizedError {
    case firebaseNotConfigured, invalidCredential

    var errorDescription: String? {
        switch self {
        case .firebaseNotConfigured: "Firebaseの設定を読み込めませんでした。"
        case .invalidCredential: "Apple Accountの認証情報を読み取れませんでした。"
        }
    }
}

private struct MacOnboardingPage<Hero: View, CustomAction: View>: View {
    let eyebrow: String
    let title: String
    let message: String
    let buttonTitle: String?
    let action: () -> Void
    var secondaryTitle: String?
    var secondaryAction: (() -> Void)?
    @ViewBuilder let hero: () -> Hero
    @ViewBuilder let customAction: () -> CustomAction

    init(
        eyebrow: String,
        title: String,
        message: String,
        buttonTitle: String?,
        action: @escaping () -> Void,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        @ViewBuilder hero: @escaping () -> Hero,
        @ViewBuilder customAction: @escaping () -> CustomAction
    ) {
        self.eyebrow = eyebrow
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
        eyebrow: String,
        title: String,
        message: String,
        buttonTitle: String?,
        action: @escaping () -> Void,
        secondaryTitle: String? = nil,
        secondaryAction: (() -> Void)? = nil,
        @ViewBuilder hero: @escaping () -> Hero
    ) where CustomAction == EmptyView {
        self.init(
            eyebrow: eyebrow,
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
        HStack(spacing: 70) {
            hero()
                .frame(width: 350, height: 450)

            VStack(alignment: .leading, spacing: 20) {
                Text(eyebrow)
                    .font(.caption.weight(.bold))
                    .tracking(2.2)
                    .foregroundStyle(.pink)
                Text(title)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineSpacing(5)
                    .frame(maxWidth: 410, alignment: .leading)

                customAction()

                if let buttonTitle {
                    Button(buttonTitle, action: action)
                        .buttonStyle(MacOnboardingPrimaryButtonStyle())
                        .frame(width: 340)
                }
                if let secondaryTitle, let secondaryAction {
                    Button(secondaryTitle, action: secondaryAction)
                        .buttonStyle(.plain)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 4)
                }
            }
            .frame(width: 430, alignment: .leading)
        }
        .padding(.horizontal, 64)
        .padding(.bottom, 34)
    }
}

private struct MacOnboardingProgress: View {
    let current: Int

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<5, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(index == current ? Color.purple : Color.primary.opacity(index < current ? 0.25 : 0.10))
                    .frame(width: index == current ? 30 : 7, height: 7)
            }
        }
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("オンボーディングの進捗")
        .accessibilityValue("5段階中\(current + 1)段階目")
    }
}

private struct MacOnboardingPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Color.purple.opacity(configuration.isPressed ? 0.78 : 1), in: .rect(cornerRadius: 15))
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

#if DEBUG
#Preview("Mac Onboarding") {
    MacOnboardingFlowView(onComplete: {})
        .frame(width: 980, height: 680)
}
#endif
#endif
