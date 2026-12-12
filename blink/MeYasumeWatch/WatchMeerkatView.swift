import SwiftUI

enum WatchMeerkatPose {
    case face
    case fullBody
    case resting
}

struct WatchMeerkatView: View {
    let color: MeerkatColor
    let pose: WatchMeerkatPose

    var body: some View {
        GeometryReader { proxy in
            if pose == .face {
                face(in: proxy.size)
            } else {
                fullBody(in: proxy.size)
            }
        }
    }

    private func face(in size: CGSize) -> AnyView {
        AnyView(Image(color.softFaceAssetName)
            .resizable().scaledToFit()
            .frame(width: size.width, height: size.height, alignment: .center))
    }

    private func fullBody(in size: CGSize) -> AnyView {
        AnyView(Image(color.softAssetName(level: 1))
            .resizable().scaledToFit()
            .frame(width: size.width, height: size.height, alignment: .center))
    }
}
