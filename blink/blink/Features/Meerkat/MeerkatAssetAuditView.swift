#if DEBUG
import SwiftUI

struct MeerkatAssetAuditView: View {
    private let columns = [GridItem(.adaptive(minimum: 180), spacing: 16)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(MeerkatColor.allCases) { color in
                    VStack(spacing: 8) {
                        Text("\(color.characterName) / \(color.rawValue)")
                            .font(.headline)

                        HStack(spacing: 4) {
                            preview(color: color, pose: .seated, label: "座り")
                            preview(color: color, pose: .sign, label: "立ち")
                            preview(color: color, pose: .resting, label: "瞬き")
                        }
                    }
                    .padding(12)
                    .background(.background.secondary)
                    .clipShape(.rect(cornerRadius: 12))
                }
            }
            .padding(20)
        }
        .frame(minWidth: 680, minHeight: 560)
        .navigationTitle("ミーアキャット全色確認")
    }

    private func preview(color: MeerkatColor, pose: MeerkatPose, label: String) -> some View {
        VStack(spacing: 4) {
            MeerkatStaticView(color: color, pose: pose)
                .frame(width: 78, height: 102)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
#endif
