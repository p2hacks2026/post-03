import SwiftUI

struct MeerkatStaticView: View {
    let color: MeerkatColor
    let pose: MeerkatPose
    var isBlinking = false
    var headTilt: Double = 0
    var tailSwing: Double = 0
    var headDip: CGFloat = 0

    private let canvas = CGSize(width: 500, height: 650)

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / canvas.width, proxy.size.height / canvas.height)
            ZStack(alignment: .topLeading) {
                if pose == .sign || pose == .angry {
                    rig(crouched: false)
                    if pose == .sign { sign }
                    if pose == .angry {
                        Image("anger_mark", bundle: .main).resizable()
                            .frame(width: 68, height: 68).position(x: 390, y: 76)
                    }
                } else {
                    rig(crouched: true)
                }
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .accessibilityLabel(accessibilityLabel)
    }

    private func rig(crouched: Bool) -> some View {
        let geometry = crouched ? PartGeometry.crouched : PartGeometry.all
        return ZStack(alignment: .topLeading) {
            image(.tail, geometry: geometry[.tail]!, crouched: crouched, rotation: tailSwing)
            image(.body, geometry: geometry[.body]!, crouched: crouched)
            image(.footL, geometry: geometry[.footL]!, crouched: crouched)
            image(.footR, geometry: geometry[.footR]!, crouched: crouched)
            ZStack(alignment: .topLeading) {
                image(.headBase, geometry: geometry[.headBase]!, crouched: crouched)
                if pose == .resting || isBlinking {
                    image(.eyesBlink, geometry: geometry[.eyesBlink]!, crouched: false)
                } else {
                    image(.eyesOpen, geometry: geometry[.eyesOpen]!, crouched: crouched)
                }
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .rotationEffect(.degrees(headTilt), anchor: UnitPoint(
                x: (geometry[.headBase]!.origin.x + geometry[.headBase]!.pivot.x) / canvas.width,
                y: (geometry[.headBase]!.origin.y + geometry[.headBase]!.pivot.y) / canvas.height
            ))
            .offset(y: headDip)
            image(.armL, geometry: geometry[.armL]!, crouched: crouched)
            image(.armR, geometry: geometry[.armR]!, crouched: crouched)
            if pose == .sign || pose == .angry {
                Image(pose == .sign ? "brows_mild" : "brows_angry", bundle: .main)
                    .resizable().frame(width: 252, height: 164).position(x: 250, y: 122)
            }
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
    }

    private func image(_ part: MeerkatPart, geometry: PartGeometry, crouched: Bool, rotation: Double = 0) -> some View {
        Image(color.assetName(for: part, crouched: crouched), bundle: .main).resizable()
            .frame(width: geometry.size.width, height: geometry.size.height)
            .rotationEffect(.degrees(rotation), anchor: UnitPoint(
                x: geometry.pivot.x / geometry.size.width,
                y: geometry.pivot.y / geometry.size.height
            ))
            .position(x: geometry.origin.x + geometry.size.width / 2, y: geometry.origin.y + geometry.size.height / 2)
    }

    private var sign: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20).fill(.white)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(red: 0.91, green: 0.38, blue: 0.55), lineWidth: 5))
            Text("!").font(.system(size: 82, weight: .black, design: .rounded))
                .foregroundStyle(Color(red: 0.91, green: 0.38, blue: 0.55))
        }
        .frame(width: 108, height: 109).position(x: 390, y: 140)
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
        let head = PartGeometry.all[.headBase]!.size
        let eyes = PartGeometry.all[.eyesOpen]!.size

        Image(color.assetName(for: .headBase, crouched: false), bundle: .main)
            .resizable()
            .aspectRatio(head.width / head.height, contentMode: .fit)
            .overlay {
                Image(color.assetName(for: .eyesOpen, crouched: false), bundle: .main)
                    .resizable()
                    .scaleEffect(x: eyes.width / head.width, y: eyes.height / head.height)
            }
            .accessibilityLabel("ミーアキャット")
    }
}
