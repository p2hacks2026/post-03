#if os(iOS)
import AuthenticationServices
#endif
import FirebaseAuth
import FirebaseCore
import SwiftUI

struct SyncAccountSection: View {
    var onAccountChanged: () -> Void = {}

    @State private var showsSignIn = false
    @State private var isSignedIn = false
    @State private var accountEmail: String?
    #if os(iOS)
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @State private var showsEmailSignIn = false
    @State private var isAppleAccount = false
    @State private var appleSignInNonce: String?
    @AppStorage("appleAccountUserIdentifier") private var appleAccountUserIdentifier = ""
    #endif
    @State private var email = ""
    @State private var password = ""
    @State private var isSigningIn = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            #if os(iOS)
            SettingsSection(title: "アカウント") {
                accountContent.iPhoneCard()
            }
            #else
            VStack(alignment: .leading, spacing: 8) {
                Text("同期アカウント")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
                accountContent
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
            }
            #endif
        }
        .onAppear(perform: refreshAccount)
        .sheet(isPresented: $showsSignIn, onDismiss: {
            password = ""
            #if os(iOS)
            showsEmailSignIn = false
            #endif
        }) {
            #if os(iOS)
            accountSheet
                .interactiveDismissDisabled(isSigningIn)
            #else
            NavigationStack {
                Form {
                    emailSignInFields
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .navigationTitle("同期アカウント")
            }
            .frame(minWidth: 360, minHeight: 250)
            .interactiveDismissDisabled(isSigningIn)
            #endif
        }
    }

    #if os(iOS)
    private var accountSheet: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VStack(spacing: 10) {
                        MeerkatFaceView(color: meerkatColor.selection)
                            .frame(width: 62, height: 48)
                            .frame(width: 88, height: 88)
                            .background(iPhoneTheme.softPurple, in: Circle())
                            .accessibilityHidden(true)

                        Text(isSignedIn ? accountStatus : "同期アカウント")
                            .font(.title3.bold())
                            .foregroundStyle(iPhoneTheme.textPrimary)
                            .accessibilityAddTraits(.isHeader)

                        if let accountEmail, isSignedIn {
                            Text(accountEmail)
                                .font(.subheadline)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        } else if !isSignedIn {
                            Text("休憩の記録を引き継ぐには、Macと同じアカウントでログインしてね。")
                                .font(.subheadline)
                                .foregroundStyle(iPhoneTheme.textSecondary)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    Divider()

                    if isSignedIn {
                        Button(role: .destructive, action: signOut) {
                            Text("ログアウト")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(.red.opacity(0.08), in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    } else {
                        accountSignInActions
                    }

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(22)
                .iPhoneCard()
                .frame(maxWidth: 400)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(iPhoneTheme.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { showsSignIn = false }
                        .foregroundStyle(iPhoneTheme.textSecondary)
                        .disabled(isSigningIn)
                }
            }
        }
    }

    private var accountSignInActions: some View {
        VStack(spacing: 14) {
            appleSignInButton
                .clipShape(RoundedRectangle(cornerRadius: 12))

            DisclosureGroup("メールアドレスでログイン", isExpanded: $showsEmailSignIn) {
                VStack(spacing: 12) {
                    TextField("メールアドレス", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(iPhoneTheme.background, in: RoundedRectangle(cornerRadius: 10))
                    SecureField("パスワード", text: $password)
                        .textContentType(.password)
                        .padding(12)
                        .background(iPhoneTheme.background, in: RoundedRectangle(cornerRadius: 10))
                    Button(isSigningIn ? "ログイン中…" : "ログイン", action: startEmailSignIn)
                        .buttonStyle(.borderedProminent)
                        .disabled(!canSignInWithEmail)
                }
                .padding(.top, 12)
            }
            .font(.subheadline)
            .tint(iPhoneTheme.accentPurple)
            .disabled(isSigningIn)

            if isSigningIn {
                ProgressView("接続中…")
                    .font(.footnote)
            }
        }
    }
    #else
    @ViewBuilder
    private var emailSignInFields: some View {
        Section {
            TextField("メールアドレス", text: $email)
                .textContentType(.username)
            SecureField("パスワード", text: $password)
                .textContentType(.password)
        } footer: {
            Text("Macと同じアカウントでログインしてください。")
        }
        Button(isSigningIn ? "ログイン中…" : "ログイン", action: startEmailSignIn)
            .disabled(!canSignInWithEmail)
    }
    #endif

    private var canSignInWithEmail: Bool {
        !isSigningIn && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    private func startEmailSignIn() {
        guard canSignInWithEmail else { return }
        isSigningIn = true
        Task { await signIn() }
    }

    private var accountContent: some View {
        #if os(iOS)
        Button(action: showAccount) {
            HStack(spacing: 8) {
                Text("同期アカウント")
                    .font(.subheadline.bold())
                    .foregroundStyle(iPhoneTheme.textPrimary)
                Spacer()
                Text(isSignedIn ? accountStatus : "未ログイン")
                    .font(.subheadline)
                    .foregroundStyle(iPhoneTheme.textSecondary)
                    .multilineTextAlignment(.trailing)
                SettingsChevron()
            }
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        #else
        VStack(alignment: .leading, spacing: 12) {
            if isSignedIn {
                Text(accountEmail ?? "ログイン済み")
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Button("ログアウト", action: signOut)
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
            } else {
                Button(action: showAccount) {
                    HStack {
                        Text("ログイン")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        #endif
    }

    private func showAccount() {
        refreshAccount()
        errorMessage = nil
        showsSignIn = true
    }

    #if os(iOS)
    private var accountStatus: String {
        isAppleAccount ? "Appleでログイン済み" : "ログイン済み"
    }

    private var appleSignInButton: some View {
        SignInWithAppleButton(.signIn) { request in
            let nonce = AppleAccountSignIn.randomNonceString()
            appleSignInNonce = nonce
            errorMessage = nil
            isSigningIn = true
            request.requestedScopes = [.fullName, .email]
            request.nonce = AppleAccountSignIn.sha256(nonce)
        } onCompletion: { result in
            Task { @MainActor in
                await signInWithApple(result)
            }
        }
        .signInWithAppleButtonStyle(.black)
        .frame(height: 48)
        .disabled(isSigningIn)
    }

    private func signInWithApple(_ result: Result<ASAuthorization, Error>) async {
        defer {
            isSigningIn = false
            appleSignInNonce = nil
        }
        do {
            appleAccountUserIdentifier = try await AppleAccountSignIn.signIn(result, nonce: appleSignInNonce)
            refreshAccount()
            onAccountChanged()
            showsSignIn = false
        } catch {
            guard (error as? ASAuthorizationError)?.code != .canceled else { return }
            errorMessage = "Appleでログインできませんでした。\n\(error.localizedDescription)"
        }
    }
    #endif

    private func refreshAccount() {
        let user = FirebaseApp.app() == nil ? nil : Auth.auth().currentUser
        isSignedIn = user != nil
        accountEmail = user?.email
        #if os(iOS)
        isAppleAccount = user?.providerData.contains { $0.providerID == "apple.com" } ?? false
        #endif
    }

    private func signIn() async {
        defer { isSigningIn = false }
        errorMessage = nil
        guard FirebaseApp.app() != nil else {
            errorMessage = "Firebaseの設定を読み込めませんでした。"
            return
        }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await Auth.auth().signIn(withEmail: address, password: password)
            refreshAccount()
            onAccountChanged()
            showsSignIn = false
        } catch {
            errorMessage = "ログインできませんでした。\n\(error.localizedDescription)"
        }
    }

    private func signOut() {
        #if os(iOS)
        Task {
            await WatchPushRegistration.shared.unregisterBeforeSignOut()
            finishSignOut()
        }
        #else
        finishSignOut()
        #endif
    }

    private func finishSignOut() {
        errorMessage = nil
        do {
            try Auth.auth().signOut()
            #if os(iOS)
            appleAccountUserIdentifier = ""
            showsSignIn = false
            #endif
            refreshAccount()
            onAccountChanged()
        } catch {
            errorMessage = "ログアウトできませんでした。\n\(error.localizedDescription)"
        }
    }
}
