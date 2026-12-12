#if os(macOS)
import AppKit
import SwiftUI

private struct AnimationPose {
    var state: MeerkatAnimationState
    var verticalOffset = 0.0
    var breath = 0.0
    var headRotation = 0.0
    var headX = 0.0
    var tailRotation = 0.0
    var armR = 0.0
    var signRotation = 0.0
    var blink = false
    var showSign = false
    var showAnger = false
}

struct MeerkatAnimationView: View {
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    private var color: MeerkatColor { meerkatColor.selection }
    let level: RestAlertLevel
    let startDate: Date
    let persistsUntilDismissed: Bool
    let startsCrouched: Bool
    let exitStartedAt: Date?
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let canvas = CGSize(width: 500, height: 650)

    var body: some View {
        TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 / 12 : 1.0 / 60)) { context in
            let elapsed = max(0, context.date.timeIntervalSince(startDate))
            let pose = animationPose(at: elapsed, currentDate: context.date)
            let standing = reduceMotion ? reducedStanding(for: pose.state) : pose.state.standingAmount

            let rig = ZStack(alignment: .topLeading) {
                softRig(pose, standing: standing)
            }
            .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
            .offset(y: pose.verticalOffset)

            rig
            .contentShape(Rectangle())
            .onTapGesture(perform: onTap)
            .allowsHitTesting(!persistsUntilDismissed)
            .accessibilityLabel(persistsUntilDismissed ? "休憩の提案" : "休憩を始める")
            .accessibilityAddTraits(persistsUntilDismissed ? [] : .isButton)
        }
        .frame(width: canvas.width, height: canvas.height, alignment: .topLeading)
    }

    private func softRig(_ pose: AnimationPose, standing: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Image(color.softAssetName(level: 1), bundle: .main)
                .resizable().scaledToFit()
                .frame(width: 500, height: 650, alignment: .bottom)
                .opacity(1 - standing)
                .scaleEffect(x: 1, y: 1 - standing * 0.04, anchor: .bottom)
            Image(color.softAssetName(level: level.rawValue), bundle: .main)
                .resizable().scaledToFit()
                .frame(width: 500, height: 650, alignment: .bottom)
                .opacity(standing)
                .offset(y: (1 - standing) * 34)
                .scaleEffect(x: 1, y: 0.94 + standing * 0.06, anchor: .bottom)
                .rotationEffect(.degrees(pose.headRotation * 0.12), anchor: .bottom)
        }
        .frame(width: 500, height: 650, alignment: .topLeading)
        .offset(y: pose.breath * 0.7)
    }

    private func crouchedRig(_ pose: AnimationPose) -> some View {
        ZStack(alignment: .topLeading) {
            crouchedPart(.tail, rotation: pose.tailRotation)
            crouchedPart(.body)
            crouchedPart(.footL)
            crouchedPart(.footR)
            crouchedHead(pose)
            crouchedPart(.armL)
            crouchedPart(.armR, rotation: pose.armR)
        }
        .frame(width: 500, height: 650, alignment: .topLeading)
        .offset(y: pose.breath)
    }

    private func standingRig(_ pose: AnimationPose) -> some View {
        ZStack(alignment: .topLeading) {
            standingPart(.tail, rotation: pose.tailRotation)
            standingPart(.body)
            standingPart(.footL)
            standingPart(.footR)
            standingHead(pose)
            standingPart(.armL)
            standingPart(.armR, rotation: pose.armR)
            if pose.showSign { sign(pose) }
            if pose.showAnger {
                Image(nsImage: AssetLoader.shared.expression("anger_mark"))
                    .resizable().frame(width: 68, height: 68)
                    .position(x: 390, y: 76)
            }
        }
        .frame(width: 500, height: 650, alignment: .topLeading)
        .offset(y: pose.breath)
    }

    private func crouchedHead(_ pose: AnimationPose) -> some View {
        ZStack(alignment: .topLeading) {
            crouchedPart(.headBase)
            if pose.blink {
                // Blink artwork belongs to the same color; align it over the
                // dedicated crouch head without scaling either asset.
                standingPart(.eyesBlink).offset(x: -48, y: 167)
            } else {
                crouchedPart(.eyesOpen)
            }
        }
        .frame(width: 500, height: 650, alignment: .topLeading)
        .rotationEffect(.degrees(pose.headRotation * 0.45), anchor: UnitPoint(x: 0.5, y: 429.0 / 650.0))
        .offset(x: pose.headX * 0.4)
    }

    private func standingHead(_ pose: AnimationPose) -> some View {
        ZStack(alignment: .topLeading) {
            standingPart(.headBase)
            standingPart(pose.blink ? .eyesBlink : .eyesOpen).offset(x: pose.headX)
            if level != .gentle {
                Image(nsImage: AssetLoader.shared.expression(level == .concerned ? "brows_mild" : "brows_angry"))
                    .resizable().frame(width: 252, height: 164).position(x: 250, y: 122)
            }
        }
        .frame(width: 500, height: 650, alignment: .topLeading)
        .rotationEffect(.degrees(pose.headRotation), anchor: UnitPoint(x: 0.5, y: 200.0 / 650.0))
    }

    private func sign(_ pose: AnimationPose) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20).fill(.white)
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Color(red: 0.91, green: 0.38, blue: 0.55), lineWidth: 5))
                .frame(width: 108, height: 109)
            Text("!").font(.system(size: 82, weight: .black, design: .rounded))
                .foregroundStyle(Color(red: 0.91, green: 0.38, blue: 0.55)).offset(y: -6)
            RoundedRectangle(cornerRadius: 4).fill(Color(red: 0.39, green: 0.29, blue: 0.24))
                .frame(width: 14, height: 78).offset(y: 86)
        }
        .frame(width: 116, height: 170)
        .rotationEffect(.degrees(pose.signRotation), anchor: .bottom)
        .position(x: 390, y: 190)
    }

    private func standingPart(_ part: MeerkatPart, rotation: Double = 0) -> some View {
        partView(part, geometry: PartGeometry.all[part]!, crouched: false, rotation: rotation)
    }

    private func crouchedPart(_ part: MeerkatPart, rotation: Double = 0) -> some View {
        partView(part, geometry: PartGeometry.crouched[part]!, crouched: true, rotation: rotation)
    }

    private func partView(_ part: MeerkatPart, geometry: PartGeometry, crouched: Bool, rotation: Double) -> some View {
        Image(nsImage: AssetLoader.shared.image(color: color, part: part, crouched: crouched))
            .resizable().frame(width: geometry.size.width, height: geometry.size.height)
            .rotationEffect(.degrees(rotation), anchor: UnitPoint(x: geometry.pivot.x / geometry.size.width, y: geometry.pivot.y / geometry.size.height))
            .position(x: geometry.origin.x + geometry.size.width / 2, y: geometry.origin.y + geometry.size.height / 2)
    }

    private func animationPose(at time: TimeInterval, currentDate: Date) -> AnimationPose {
        let state = animationState(at: time, currentDate: currentDate)
        var pose = AnimationPose(state: state)
        let exitProgress: Double = { if case .exiting(let p) = state { return p } else { return 0 } }()
        let entryProgress: Double = { if case .enteringCrouched(let p) = state { return p } else { return 1 } }()
        pose.verticalOffset = (1 - spring(entryProgress)) * 250 + smoothstep(exitProgress) * 250
        guard !reduceMotion else {
            pose.showSign = level == .concerned && state.standingAmount > 0.85
            pose.showAnger = level == .urgent && state.standingAmount > 0.85
            return pose
        }

        pose.breath = sin(time * 2.4) * 2.2
        pose.tailRotation = sin(time * 3.3 - 0.7) * 7
        pose.blink = time > 1 && Int(time * 10) % 29 < 2

        switch level {
        case .gentle:
            pose.headRotation = sin(time * 1.7) * 1.4
        case .concerned:
            pose.showSign = state.standingAmount > 0.72
            pose.armR = -120 * state.standingAmount
            pose.signRotation = sin(time * 4.2) * 3.5
            pose.headRotation = sin(time * 1.8) * 1.8
        case .urgent:
            pose.showAnger = state.standingAmount > 0.65
            if case .presenting = state {
                let glance = sin((time - 2.0) * 2.2)
                pose.headRotation = glance * 8
                pose.headX = glance * 5
            } else {
                pose.headRotation = sin(time * 2.0) * 2
            }
        }
        return pose
    }

    private func animationState(at time: TimeInterval, currentDate: Date) -> MeerkatAnimationState {
        let exitDuration = level.exitDuration
        if let exitStartedAt {
            return .exiting(progress: clamped(currentDate.timeIntervalSince(exitStartedAt) / exitDuration))
        }
        let exitStart = persistsUntilDismissed ? .infinity : level.duration - exitDuration
        if !persistsUntilDismissed, time >= exitStart { return .exiting(progress: clamped((time - exitStart) / exitDuration)) }

        if startsCrouched {
            let riseDuration = level == .concerned ? 0.9 : 0.55
            if time < riseDuration {
                return .rising(progress: spring(clamped(time / riseDuration)))
            }
            return .presenting
        }

        let entry = level.entryDuration
        if time < entry { return .enteringCrouched(progress: clamped(time / entry)) }
        if level == .gentle { return .crouched }

        let pauseEnd = entry + (level == .concerned ? 0.65 : 0.3)
        if time < pauseEnd { return .crouched }
        let riseDuration = level == .concerned ? 0.9 : 0.55
        let riseEnd = pauseEnd + riseDuration
        if time < riseEnd { return .rising(progress: spring(clamped((time - pauseEnd) / riseDuration))) }
        let crouchDuration = 0.7
        let crouchStart = exitStart - crouchDuration
        if !persistsUntilDismissed, time >= crouchStart { return .crouching(progress: smoothstep(clamped((time - crouchStart) / crouchDuration))) }
        return .presenting
    }

    private func reducedStanding(for state: MeerkatAnimationState) -> Double {
        switch state { case .presenting: 1; default: 0 }
    }
    private func clamped(_ x: Double) -> Double { min(1, max(0, x)) }
    private func smoothstep(_ x: Double) -> Double { x * x * (3 - 2 * x) }
    private func spring(_ x: Double) -> Double { clamped(1 - exp(-6 * x) * cos(9 * x)) }
}

final class AssetLoader {
    static let shared = AssetLoader()
    private var cache: [String: NSImage] = [:]

    func image(color: MeerkatColor, part: MeerkatPart, crouched: Bool = false) -> NSImage {
        load(color.assetName(for: part, crouched: crouched))
    }
    func expression(_ name: String) -> NSImage { load(name) }
    private func load(_ name: String) -> NSImage {
        if let cached = cache[name] { return cached }
        if let image = NSImage(named: NSImage.Name(name)) {
            cache[name] = image
            return image
        }
        let url = Bundle.main.url(forResource: name, withExtension: "svg", subdirectory: "MeerkatAssets")
            ?? Bundle.main.url(forResource: name, withExtension: "svg")
        guard let url, let image = NSImage(contentsOf: url) else { return NSImage() }
        cache[name] = image
        return image
    }
}
#endif
