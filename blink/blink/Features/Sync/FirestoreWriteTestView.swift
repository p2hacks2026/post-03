#if DEBUG && (os(macOS) || os(iOS))
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import SwiftUI

struct FirestoreWriteTestView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var status = ""
    @State private var isSaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("テストアカウントのメール", text: $email)
            SecureField("パスワード", text: $password)
            Button("ログインしてテストデータを保存") {
                let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
                let credential = password
                password = ""
                isSaving = true
                Task { await saveTestRecord(email: address, password: credential) }
            }
            .disabled(isSaving || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)

            if !status.isEmpty {
                Text(status).textSelection(.enabled)
            }
        }
        .padding(20)
        .frame(idealWidth: 400, maxWidth: 400)
    }

    private func saveTestRecord(email: String, password: String) async {
        defer { isSaving = false }
        guard FirebaseApp.app() != nil else {
            status = "Firebaseの設定を読み込めませんでした"
            return
        }

        status = "ログイン中…"
        do {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = .current
            formatter.dateFormat = "yyyy-MM-dd"
            let now = Date()
            let dayKey = formatter.string(from: now)
            let summaryID = "firestore-write-test_\(dayKey)"
            let reference = Firestore.firestore()
                .collection("users").document(result.user.uid)
                .collection("sessionSummaries").document(summaryID)

            status = "Firestoreに保存中…"
            try await reference.setData([
                "sessionId": "firestore-write-test",
                "dayKey": dayKey,
                "timeZoneID": TimeZone.current.identifier,
                "startedAt": Timestamp(date: now.addingTimeInterval(-60)),
                "endedAt": Timestamp(date: now),
                "longestContinuousWorkSeconds": 60,
                "buckets": [],
                "schemaVersion": 1,
                "isTest": true,
            ])
            status = "保存できました\n\(reference.path)"
        } catch {
            status = "\(status) 失敗\n\(error.localizedDescription)"
        }
    }
}
#endif
