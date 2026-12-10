#if os(iOS)
import AuthenticationServices
import AVFoundation
import CryptoKit
import FirebaseAuth
import FirebaseCore
import Security
import SwiftUI

enum NotificationPersonality: String, CaseIterable, Identifiable {
    case gentle
    case balanced
    case clear

    static let storageKey = "notificationPersonality"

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
    @AppStorage(NotificationPersonality.storageKey) private var savedPersonality = NotificationPersonality.balanced.rawValue
    @AppStorage("appleAccountUserIdentifier") private var appleAccountUserIdentifier = ""

    @State private var step = Step.splash
    @State private var selectedPersonality = NotificationPersonality.balanced
    @State private var cameraState: CameraState = .notRequested
    @State private var signInError: String?
    @State private var appleSignInNonce: String?
    @State private var isSigningInWithApple = false
    @State private var pageDirection = 1.0

    private enum CameraState: Equatable {
        case notRequested, requesting, allowed, denied
    }

    var body: some View {
        ZStack {
            background

            if step == .splash {
                splash
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            } else { page }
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
            .accessibilityLabel("Bl!nk")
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

                OnboardingProgressIndicator(current: step.rawValue - Step.welcome.rawValue)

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

            ZStack {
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
                .transition(pageTransition)
            }
        }
    }

    private var pageTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .opacity
                .combined(with: .offset(x: 34 * pageDirection, y: 0))
                .combined(with: .scale(scale: 0.992)),
            removal: .opacity
                .combined(with: .offset(x: -18 * pageDirection, y: 0))
        )
    }

    private var welcomePage: some View {
        OnboardingPage(
            title: "休むタイミングをお知らせ",
            message: "集中の区切りを見つけて、必要なときだけ会いにきます。",
            buttonTitle: "会いにいく",
            action: { transition(to: .blink) }
        ) {
            PeekingMeerkatView()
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
            LivingMeerkatView(
                pose: cameraState == .allowed ? .resting : .gentle,
                mood: .curious,
                emphasizesBlink: true
            )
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
                let nonce = AppleAccountSignIn.randomNonceString()
                appleSignInNonce = nonce
                signInError = nil
                request.requestedScopes = [.fullName, .email]
                request.nonce = AppleAccountSignIn.sha256(nonce)
            } onCompletion: { result in
                Task { @MainActor in
                    await completeAppleSignIn(result)
                }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(height: 52)
            .clipShape(.rect(cornerRadius: 14))
            .disabled(isSigningInWithApple)
            .opacity(isSigningInWithApple ? 0.65 : 1)
            .accessibilityHint("Apple Accountで記録の引き継ぎを設定します")

            if isSigningInWithApple {
                ProgressView("接続中…")
                    .font(.footnote)
            }
        }
    }

    private var readyPage: some View {
        OnboardingPage(
            title: "準備完了",
            message: "必要なときだけ会いにくるね。いつでも設定から変更できます。",
            buttonTitle: "見守りを始める",
            action: onComplete
        ) {
            LivingMeerkatView(pose: .gentle, mood: .happy, emphasizesBlink: true, celebrates: true)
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
            return
        }
        pageDirection = next.rawValue >= step.rawValue ? 1 : -1
        withAnimation(.smooth(duration: 0.54, extraBounce: 0.04)) {
            step = next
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
            appleAccountUserIdentifier = try await AppleAccountSignIn.signIn(result, nonce: appleSignInNonce)
            transition(to: .ready)
        } catch {
            if let authorizationError = error as? ASAuthorizationError,
               authorizationError.code == .canceled {
                return
            }
            signInError = error.localizedDescription
        }
    }

}

enum AppleAccountSignIn {
    @MainActor
    static func signIn(_ result: Result<ASAuthorization, Error>, nonce: String?) async throws -> String {
        guard FirebaseApp.app() != nil else {
            throw AppleSignInError.firebaseNotConfigured
        }
        guard case .success(let authorization) = result,
              let appleCredential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let nonce,
              let tokenData = appleCredential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8) else {
            if case .failure(let error) = result { throw error }
            throw AppleSignInError.invalidCredential
        }

        let firebaseCredential = OAuthProvider.appleCredential(
            withIDToken: idToken,
            rawNonce: nonce,
            fullName: appleCredential.fullName
        )
        _ = try await Auth.auth().signIn(with: firebaseCredential)
        return appleCredential.user
    }

    static func sha256(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func randomNonceString(length: Int = 32) -> String {
        precondition(length > 0)
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var result = ""
        var remainingLength = length

        while remainingLength > 0 {
            var randomBytes = [UInt8](repeating: 0, count: 16)
            let status = SecRandomCopyBytes(kSecRandomDefault, randomBytes.count, &randomBytes)
            guard status == errSecSuccess else {
                fatalError("Unable to generate a secure nonce. OSStatus: \(status)")
            }

            for random in randomBytes where remainingLength > 0 {
                if Int(random) < characters.count {
                    result.append(characters[Int(random)])
                    remainingLength -= 1
                }
            }
        }
        return result
    }
}

private enum AppleSignInError: LocalizedError {
    case firebaseNotConfigured
    case invalidCredential

    var errorDescription: String? {
        switch self {
        case .firebaseNotConfigured:
            "Firebaseの設定を読み込めませんでした。"
        case .invalidCredential:
            "Apple Accountの認証情報を読み取れませんでした。"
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
            Text("Bl!nk")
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

private enum OnboardingMeerkatMood {
    case calm
    case curious
    case happy
}

private struct LivingMeerkatView: View {
    let pose: MeerkatPose
    var mood: OnboardingMeerkatMood = .calm
    var entrance = false
    var emphasizesBlink = false
    var celebrates = false

    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entered = false
    @State private var animationOrigin = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 12.0 : 1.0 / 60.0)) { timeline in
            let time = max(0, timeline.date.timeIntervalSince(animationOrigin))
            let blinkDuration = mood == .happy ? 2.25 : (emphasizesBlink ? 2.7 : 4.6)
            let blinkCycle = time.truncatingRemainder(dividingBy: blinkDuration)
            let blinkStart = mood == .happy ? 1.82 : blinkDuration - 0.22
            let blinking = blinkCycle > blinkStart && blinkCycle < blinkDuration - 0.03
            let breathSpeed = mood == .happy ? 1.35 : 2.05
            let secondarySpeed = mood == .happy ? 0.72 : 1.23
            let breath = reduceMotion ? 0 : sin(time * breathSpeed)
            let secondary = reduceMotion ? 0 : sin(time * secondarySpeed + 0.8)

            OnboardingMeerkatRig(
                color: meerkatColor.selection,
                pose: pose,
                blinking: blinking,
                breath: breath,
                secondaryMotion: secondary,
                celebrates: celebrates,
                mood: mood,
                reduceMotion: reduceMotion
            )
            .scaleEffect(
                x: 1 - breath * 0.004,
                y: 1 + breath * 0.009,
                anchor: .bottom
            )
            .offset(
                x: celebrates ? secondary * 1.4 : secondary * 0.7,
                y: breath * 1.8
            )
        }
        .frame(width: 250, height: 325)
        .offset(y: entrance && !entered ? 190 : 0)
        .opacity(entrance && !entered ? 0.15 : 1)
        .scaleEffect(x: 1, y: entrance && !entered ? 0.86 : 1, anchor: .bottom)
        .task {
            animationOrigin = .now
            guard entrance else { entered = true; return }
            if reduceMotion {
                entered = true
            } else {
                withAnimation(.spring(response: 0.92, dampingFraction: 0.68, blendDuration: 0.24)) {
                    entered = true
                }
            }
        }
        .animation(.smooth(duration: 0.55), value: pose)
    }
}

private struct OnboardingMeerkatRig: View {
    let color: MeerkatColor
    let pose: MeerkatPose
    let blinking: Bool
    let breath: Double
    let secondaryMotion: Double
    let celebrates: Bool
    let mood: OnboardingMeerkatMood
    let reduceMotion: Bool

    private let canvas = CGSize(width: 500, height: 650)
    private var isStanding: Bool { pose == .sign || pose == .angry }

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / canvas.width, proxy.size.height / canvas.height)

            ZStack(alignment: .topLeading) {
                rig(crouched: true)
                    .opacity(isStanding ? 0 : 1)
                    .scaleEffect(y: isStanding ? 0.97 : 1, anchor: .bottom)

                rig(crouched: false)
                    .opacity(isStanding ? 1 : 0)
                    .scaleEffect(y: isStanding ? 1 : 0.97, anchor: .bottom)
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .animation(.smooth(duration: 0.48), value: isStanding)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private func rig(crouched: Bool) -> some View {
        let geometry = crouched ? PartGeometry.crouched : PartGeometry.all
        let tailAmplitude = mood == .happy ? 3.2 : (celebrates ? 10 : 5.5)
        let tailAngle = reduceMotion ? 0 : secondaryMotion * tailAmplitude
        let moodTilt = mood == .curious ? -6.5 : 0
        let headAmplitude = mood == .happy ? 1.8 : (celebrates ? 3.2 : 1.35)
        let headAngle = reduceMotion ? moodTilt : moodTilt + secondaryMotion * headAmplitude
        let headLag = reduceMotion ? 0 : sin(secondaryMotion * .pi / 2) * 2.2

        return ZStack(alignment: .topLeading) {
            part(.tail, geometry: geometry, crouched: crouched)
                .rotationEffect(
                    .degrees(tailAngle),
                    anchor: pivot(for: .tail, in: geometry)
                )

            part(.body, geometry: geometry, crouched: crouched)
                .scaleEffect(x: 1 - breath * 0.003, y: 1 + breath * 0.006, anchor: .bottom)

            part(.footL, geometry: geometry, crouched: crouched)
            part(.footR, geometry: geometry, crouched: crouched)

            head(geometry: geometry, crouched: crouched)
                .rotationEffect(.degrees(headAngle), anchor: crouched ? UnitPoint(x: 0.40, y: 0.58) : UnitPoint(x: 0.5, y: 0.31))
                .offset(x: headLag, y: -breath * 1.4)

            part(.armL, geometry: geometry, crouched: crouched)
                .rotationEffect(.degrees(mood == .happy ? 0 : (celebrates ? -secondaryMotion * 4 : 0)), anchor: pivot(for: .armL, in: geometry))
            part(.armR, geometry: geometry, crouched: crouched)
                .rotationEffect(.degrees(mood == .happy ? 0 : (celebrates ? secondaryMotion * 7 : 0)), anchor: pivot(for: .armR, in: geometry))

            if !crouched && pose == .sign { sign }
            if !crouched && pose == .angry {
                Image("anger_mark")
                    .resizable()
                    .frame(width: 68, height: 68)
                    .position(x: 390, y: 76)
                    .offset(y: secondaryMotion * 3)
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
    }

    private func head(geometry: [MeerkatPart: PartGeometry], crouched: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            part(.headBase, geometry: geometry, crouched: crouched)
            if blinking {
                if crouched {
                    part(.eyesBlink, geometry: geometry, crouched: false)
                } else {
                    part(.eyesBlink, geometry: geometry, crouched: false)
                }
            } else {
                part(.eyesOpen, geometry: geometry, crouched: crouched)
            }

            if !crouched && pose == .sign {
                Image("brows_mild")
                    .resizable()
                    .frame(width: 252, height: 164)
                    .position(x: 250, y: 122)
            } else if !crouched && pose == .angry {
                Image("brows_angry")
                    .resizable()
                    .frame(width: 252, height: 164)
                    .position(x: 250, y: 122)
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
    }

    private func part(
        _ part: MeerkatPart,
        geometry: [MeerkatPart: PartGeometry],
        crouched: Bool
    ) -> some View {
        let placement = geometry[part]!
        return Image(color.assetName(for: part, crouched: crouched))
            .resizable()
            .frame(width: placement.size.width, height: placement.size.height)
            .position(
                x: placement.origin.x + placement.size.width / 2,
                y: placement.origin.y + placement.size.height / 2
            )
    }

    private func pivot(
        for part: MeerkatPart,
        in geometry: [MeerkatPart: PartGeometry]
    ) -> UnitPoint {
        let placement = geometry[part]!
        return UnitPoint(
            x: placement.pivot.x / placement.size.width,
            y: placement.pivot.y / placement.size.height
        )
    }

    private var sign: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20)
                .fill(.white)
                .overlay {
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(iPhoneTheme.accentPink, lineWidth: 5)
                }
            Text("!")
                .font(.system(size: 82, weight: .black, design: .rounded))
                .foregroundStyle(iPhoneTheme.accentPink)
        }
        .frame(width: 108, height: 109)
        .rotationEffect(.degrees(secondaryMotion * 2.5), anchor: .bottom)
        .position(x: 390, y: 140)
    }

    private var accessibilityLabel: String {
        switch pose {
        case .seated, .gentle: "休憩を提案するミーアキャット"
        case .sign: "休憩を勧める看板を持ったミーアキャット"
        case .angry: "今すぐ休憩してほしいミーアキャット"
        case .resting: "休憩中のミーアキャット"
        }
    }
}

private struct PeekingMeerkatView: View {
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var animationOrigin = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 12.0 : 1.0 / 60.0)) { timeline in
            let time = max(0, timeline.date.timeIntervalSince(animationOrigin))
            let sway = reduceMotion ? 0 : sin(time * 1.65)
            let breath = reduceMotion ? 0 : sin(time * 2.1)

            ZStack(alignment: .leading) {
                OnboardingMeerkatRig(
                    color: meerkatColor.selection,
                    pose: .gentle,
                    blinking: time.truncatingRemainder(dividingBy: 3.4) > 3.18,
                    breath: breath,
                    secondaryMotion: sway,
                    celebrates: false,
                    mood: .calm,
                    reduceMotion: reduceMotion
                )
                .frame(width: 250, height: 325)
                .frame(width: 250, height: 205, alignment: .top)
                .clipped()
                .rotationEffect(.degrees(10 - sway * 1.8), anchor: .bottomLeading)
                .offset(x: appeared ? -20 + sway * 2 : -165, y: 28)

                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(red: 0.89, green: 0.87, blue: 0.95).opacity(0.96))
                    .frame(width: 22, height: 218)
                    .shadow(color: iPhoneTheme.accentPurple.opacity(0.12), radius: 10, x: 5)
                    .offset(x: 38)

                AttentionRays()
                    .frame(width: 44, height: 48)
                    .offset(x: 224, y: -30 + sway * 2)
                    .opacity(appeared ? 1 : 0)
            }
        }
        .frame(width: 310, height: 270)
        .clipped()
        .task {
            animationOrigin = .now
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.spring(response: 0.9, dampingFraction: 0.7, blendDuration: 0.2)) {
                    appeared = true
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("画面の端からのぞくミーアキャット")
    }
}

private struct AttentionRays: View {
    var body: some View {
        ZStack {
            Capsule().frame(width: 7, height: 19).offset(y: -13)
            Capsule().frame(width: 7, height: 17).rotationEffect(.degrees(56)).offset(x: 14, y: 1)
            Capsule().frame(width: 7, height: 15).rotationEffect(.degrees(82)).offset(x: 16, y: 15)
        }
        .foregroundStyle(iPhoneTheme.accentPink)
    }
}

private struct OnboardingProgressIndicator: View {
    let current: Int
    private let count = 5

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { index in
                Capsule(style: .continuous)
                    .fill(index == current ? AnyShapeStyle(activeGradient) : AnyShapeStyle(Color.primary.opacity(index < current ? 0.28 : 0.12)))
                    .frame(width: index == current ? 28 : 6, height: 6)
                    .shadow(color: index == current ? iPhoneTheme.accentPink.opacity(0.24) : .clear, radius: 5, y: 2)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 28)
        .background(.white.opacity(0.55), in: .capsule)
        .animation(.spring(response: 0.52, dampingFraction: 0.78), value: current)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("オンボーディングの進捗")
        .accessibilityValue("5段階中\(current + 1)段階目")
    }

    private var activeGradient: LinearGradient {
        LinearGradient(
            colors: [iPhoneTheme.accentPurple, iPhoneTheme.accentPink],
            startPoint: .leading,
            endPoint: .trailing
        )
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
