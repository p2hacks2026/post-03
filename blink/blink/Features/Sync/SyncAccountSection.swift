import FirebaseAuth
import FirebaseCore
import SwiftUI

struct SyncAccountSection: View {
    @State private var showsSignIn = false
    @State private var isSignedIn = false
    @State private var accountEmail: String?
    @State private var email = ""
    @State private var password = ""
    @State private var isSigningIn = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("同期アカウント")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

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
                    Button {
                        errorMessage = nil
                        showsSignIn = true
                    } label: {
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
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            #if os(iOS)
            .iPhoneCard()
            #endif
        }
        .onAppear(perform: refreshAccount)
        .sheet(isPresented: $showsSignIn, onDismiss: {
            password = ""
        }) {
            NavigationStack {
                Form {
                    Section {
                        TextField("メールアドレス", text: $email)
                            .textContentType(.username)
                            #if os(iOS)
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            #endif
                        SecureField("パスワード", text: $password)
                            .textContentType(.password)
                    } footer: {
                        Text("Macと同じアカウントでログインしてください。")
                    }
                    Button(isSigningIn ? "ログイン中…" : "ログイン") {
                        isSigningIn = true
                        Task { await signIn() }
                    }
                    .disabled(isSigningIn || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
                .navigationTitle("同期アカウント")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
            }
            #if os(macOS)
            .frame(minWidth: 360, minHeight: 250)
            #endif
            .interactiveDismissDisabled(isSigningIn)
        }
    }

    private func refreshAccount() {
        let user = FirebaseApp.app() == nil ? nil : Auth.auth().currentUser
        isSignedIn = user != nil
        accountEmail = user?.email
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
            showsSignIn = false
        } catch {
            errorMessage = "ログインできませんでした。\n\(error.localizedDescription)"
        }
    }

    private func signOut() {
        errorMessage = nil
        do {
            try Auth.auth().signOut()
            refreshAccount()
        } catch {
            errorMessage = "ログアウトできませんでした。\n\(error.localizedDescription)"
        }
    }
}
