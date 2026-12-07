import SwiftUI

enum WatchMeerkatColor: String, CaseIterable {
    case brown, orange, pink, green, blue, purple
}

enum WatchMeerkatPose {
    case face
    case fullBody
    case resting
}

struct WatchMeerkatView: View {
    let color: WatchMeerkatColor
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

    private func face(in size: CGSize) -> some View {
        let canvas = CGSize(width: 256, height: 169)
        let scale = min(size.width / canvas.width, size.height / canvas.height)

        return ZStack(alignment: .topLeading) {
            part("head_base", frame: .init(x: 0, y: 0, width: 256, height: 169))
            part("eyes_open", frame: .init(x: 2, y: 2, width: 252, height: 164))
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .scaleEffect(scale)
        .frame(width: size.width, height: size.height, alignment: .center)
    }

    private func fullBody(in size: CGSize) -> some View {
        let canvas = CGSize(width: 500, height: 650)
        let scale = min(size.width / canvas.width, size.height / canvas.height)

        return ZStack(alignment: .topLeading) {
            part("tail", frame: .init(x: 298, y: 510, width: 155, height: 83))
            part("body", frame: .init(x: 105, y: 286, width: 260, height: 310))
            part("foot_L", frame: .init(x: 120, y: 562, width: 65, height: 34))
            part("foot_R", frame: .init(x: 191, y: 562, width: 66, height: 34))
            part("head_base", frame: .init(x: 74, y: 205, width: 256, height: 169))
            part(
                pose == .resting ? "eyes_blink" : "eyes_open",
                frame: .init(x: 76, y: 207, width: 252, height: 164),
                crouched: pose != .resting
            )
            part("arm_L", frame: .init(x: 161, y: 428, width: 48, height: 94))
            part("arm_R", frame: .init(x: 209, y: 430, width: 48, height: 94))
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
        .scaleEffect(scale)
        .frame(width: size.width, height: size.height, alignment: .center)
    }

    private func part(_ name: String, frame: CGRect, crouched: Bool = true) -> some View {
        let usesCrouchedAsset = crouched && name != "eyes_blink"
        let assetName = usesCrouchedAsset
            ? "\(color.rawValue)_crouch_\(name)"
            : "\(color.rawValue)_\(name)"

        return Image(assetName)
            .resizable()
            .frame(width: frame.width, height: frame.height)
            .position(x: frame.midX, y: frame.midY)
    }
}
