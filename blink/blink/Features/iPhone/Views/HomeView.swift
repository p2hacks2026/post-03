import SwiftUI

struct HomeView: View {
    @ObservedObject private var meerkatColor = MeerkatColorStore.shared
    @ObservedObject var store: iPhoneStore
    let history: SessionHistory
    let today: Date
    let isMacConnected: Bool
    let isSelected: Bool
    let showReport: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // ヘッダー
                HStack(alignment: .center) {
                    Text(DisplayDateFormat.fullDate.string(from: today))
                        .font(.title2.weight(.bold))
                        .foregroundStyle(iPhoneTheme.textPrimary)
                    Spacer(minLength: 8)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(isMacConnected ? iPhoneTheme.accentPurple : Color.gray)
                            .frame(width: 7, height: 7)
                        Text(isMacConnected ? "接続中" : "未接続")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(iPhoneTheme.textSecondary)
                    }
                }

                // キャラクターカード
                VStack(spacing: 16) {
                    HomeMeerkatView(
                        color: meerkatColor.selection,
                        isSelected: isSelected
                    )

                    Text(store.currentStatusText)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(iPhoneTheme.textPrimary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 28)
                .iPhoneCard(backgroundColor: iPhoneTheme.softPurple.opacity(0.55), cornerRadius: 24)

                #if os(iOS)
                HomeSessionCards(history: history, showReport: showReport)
                #endif
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 100)
        }
    }
}

private struct HomeMeerkatView: View {
    private struct Playback: Equatable {
        let canNod: Bool
        let requestID: UUID?
    }

    let color: MeerkatColor
    let isSelected: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var nodRequestID: UUID?
    @State private var headDip: CGFloat = 0

    private var canNod: Bool { isSelected && scenePhase == .active && !reduceMotion }

    var body: some View {
        let playback = Playback(canNod: canNod, requestID: nodRequestID)

        HomeMeerkatArtwork(
            image: Image(color.softAssetName(level: 1), bundle: .main),
            headDip: headDip
        )
        .aspectRatio(1, contentMode: .fit)
        .frame(width: 150, height: 195, alignment: .bottom)
        .contentShape(Rectangle())
        .simultaneousGesture(
            TapGesture().onEnded { requestNod() }
        )
        .frame(maxWidth: .infinity)
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("ミーアキャット")
        .accessibilityAction(named: Text("なでる")) { requestNod() }
        .task(id: playback) {
            guard playback.canNod else {
                headDip = 0
                nodRequestID = nil
                return
            }
            guard let requestID = playback.requestID, requestID == nodRequestID, !Task.isCancelled else { return }

            withAnimation(.easeInOut(duration: 0.16)) { headDip = 5 }
            try? await Task.sleep(for: .milliseconds(200))
            guard requestID == nodRequestID, !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.24)) { headDip = 0 }
            nodRequestID = nil
        }
    }

    private func requestNod() {
        guard canNod else { return }
        nodRequestID = UUID()
    }
}

private struct HomeMeerkatArtwork: View, Animatable {
    let image: Image
    var headDip: CGFloat

    var animatableData: CGFloat {
        get { headDip }
        set { headDip = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let artwork = context.resolve(image)
            let frame = CGRect(origin: .zero, size: size)
            guard headDip > 0, size.height > 0 else {
                context.draw(artwork, in: frame)
                return
            }

            let headBottom = size.height * 0.49
            let neckBottom = size.height * 0.57
            let neckHeight = neckBottom - headBottom
            let dip = min(headDip, neckHeight / 2)
            let neckScale = (neckHeight - dip) / neckHeight
            let neckFrame = CGRect(
                x: 0, y: neckBottom * (1 - neckScale),
                width: size.width, height: size.height * neckScale
            )

            // Compress the neck between the shifted head and the fixed body.
            draw(artwork, in: context, frame: frame.offsetBy(dx: 0, dy: dip), rows: dip..<(headBottom + dip))
            draw(artwork, in: context, frame: neckFrame, rows: (headBottom + dip)..<neckBottom)
            draw(artwork, in: context, frame: frame, rows: neckBottom..<size.height)
        }
    }

    private func draw(
        _ artwork: GraphicsContext.ResolvedImage,
        in context: GraphicsContext,
        frame: CGRect,
        rows: Range<CGFloat>
    ) {
        var slice = context
        let clip = CGRect(x: 0, y: rows.lowerBound, width: frame.width, height: rows.upperBound - rows.lowerBound)
        slice.clip(to: Path(clip), style: FillStyle(antialiased: false))
        slice.draw(artwork, in: frame)
    }
}
