import SwiftUI

struct MeerkatStaticView: View {
    let color: MeerkatColor
    let pose: MeerkatPose
    var body: some View {
        Image(color.softAssetName(level: displayLevel), bundle: .main)
            .resizable()
            .scaledToFit()
            .accessibilityLabel(accessibilityLabel)
    }

    private var displayLevel: Int {
        switch pose {
        case .seated, .gentle, .resting: 1
        case .sign: 2
        case .angry: 3
        }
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

struct MeerkatFaceView: View {
    let color: MeerkatColor

    var body: some View {
        GeometryReader { proxy in
            Image(color.softFaceAssetName, bundle: .main)
                .resizable()
                .scaledToFit()
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .center)
        }
        .accessibilityLabel("ミーアキャット")
    }
}
