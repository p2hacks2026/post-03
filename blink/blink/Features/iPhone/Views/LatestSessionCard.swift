#if os(iOS)
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import SwiftUI

struct LatestSessionCard: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var state: LoadState = .loading

    private enum LoadState {
        case loading
        case signedOut
        case empty
        case failed
        case loaded(Session)
    }

    private struct Session {
        let endedAt: Date
        let blinkCount: Int
        let workSeconds: Int
        let averageProximityRatio: Double?

        init?(data: [String: Any]) {
            guard data["isTest"] as? Bool != true,
                  let endedAt = data["endedAt"] as? Timestamp,
                  let blinkCount = data["blinkCount"] as? Int,
                  let workSeconds = data["totalWorkSeconds"] as? Int else { return nil }
            self.endedAt = endedAt.dateValue()
            self.blinkCount = blinkCount
            self.workSeconds = workSeconds
            averageProximityRatio = (data["proximity"] as? [String: Any])?["averageRatio"] as? Double
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("直近の記録")
                .font(.subheadline.bold())
                .foregroundStyle(iPhoneTheme.textPrimary)
            switch state {
            case .loading:
                ProgressView("記録を読み込み中…")
                    .font(.subheadline)
            case .signedOut:
                message("設定からMacと同じアカウントでログインしてください。")
            case .empty:
                message("まだ計測記録がありません。")
            case .failed:
                message("記録を読み込めませんでした。")
                Button("再読み込み") {
                    refreshCount += 1
                }
                .font(.subheadline)
            case .loaded(let session):
                message(session.endedAt.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("瞬き", value: "\(session.blinkCount) 回")
                LabeledContent("作業時間", value: "\(session.workSeconds / 60)分 \(session.workSeconds % 60)秒")
                if let ratio = session.averageProximityRatio {
                    let formatted = ratio.formatted(.number.precision(.fractionLength(2)))
                    LabeledContent("顔の近さ（平均）", value: "基準の \(formatted) 倍")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(24)
        .iPhoneCard()
        .task(id: RefreshRequest(phase: scenePhase, count: refreshCount)) {
            guard scenePhase == .active else { return }
            await loadLatest()
        }
    }

    @State private var refreshCount = 0

    private struct RefreshRequest: Equatable {
        let phase: ScenePhase
        let count: Int
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(iPhoneTheme.textSecondary)
    }

    private func loadLatest() async {
        guard FirebaseApp.app() != nil else {
            state = .failed
            return
        }
        guard let uid = Auth.auth().currentUser?.uid else {
            state = .signedOut
            return
        }

        state = .loading
        let query = Firestore.firestore()
            .collection("users").document(uid)
            .collection("sessionSummaries")
            .order(by: "endedAt", descending: true)
            .limit(to: 20)
        var page = query

        do {
            while !Task.isCancelled {
                let snapshot = try await page.getDocuments()
                guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
                if let session = snapshot.documents.lazy.compactMap({ Session(data: $0.data()) }).first {
                    state = .loaded(session)
                    return
                }
                guard snapshot.documents.count == 20, let last = snapshot.documents.last else {
                    state = .empty
                    return
                }
                page = query.start(afterDocument: last)
            }
        } catch {
            guard !Task.isCancelled, Auth.auth().currentUser?.uid == uid else { return }
            state = .failed
        }
    }
}
#endif
