import SwiftUI
import WatchKit

struct WatchRootView: View {
    @AppStorage("selectedMeerkatColor") private var selectedColor = WatchMeerkatColor.brown.rawValue
    @State private var isBreakSuggested = false
    @State private var isResting = false

    private var meerkatColor: WatchMeerkatColor {
        WatchMeerkatColor(rawValue: selectedColor) ?? .brown
    }

    var body: some View {
        ZStack {
            WatchPalette.background.ignoresSafeArea()

            if isResting {
                restingContent
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            } else if isBreakSuggested {
                breakContent
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                monitoringContent
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.45), value: isBreakSuggested)
        .animation(.smooth(duration: 0.45), value: isResting)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    withAnimation { isBreakSuggested.toggle() }
                } label: {
                    Image(systemName: "bell.badge")
                }
                .accessibilityLabel("休憩通知をプレビュー")
            }
        }
    }

    private var monitoringContent: some View {
        VStack(spacing: 5) {
            header

            Text("いい調子です")
                .font(.headline)
                .fontWeight(.bold)

            Text("計測中 ・ 38分")
                .font(.caption2)
                .foregroundStyle(.secondary)

            WatchMeerkatView(color: meerkatColor, pose: .face)
                .frame(width: 174, height: 128)
                .offset(y: 17)
                .accessibilityLabel("見守っているミーアキャット")
        }
        .padding(.horizontal, 8)
    }

    private var breakContent: some View {
        VStack(spacing: 5) {
            header

            WatchMeerkatView(color: meerkatColor, pose: .face)
                .frame(width: 66, height: 66)
                .background(WatchPalette.surface, in: Circle())
                .accessibilityHidden(true)

            Text("ひと息つこう")
                .font(.headline)
                .fontWeight(.bold)

            Text("目を画面から離そう")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Button("休憩する") {
                WKInterfaceDevice.current().play(.success)
                withAnimation {
                    isResting = true
                    isBreakSuggested = false
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(WatchPalette.main)
            .foregroundStyle(WatchPalette.text)
            .accessibilityHint("休憩を開始します")
        }
        .padding(.horizontal, 8)
    }

    private var restingContent: some View {
        VStack(spacing: 8) {
            WatchMeerkatView(color: meerkatColor, pose: .resting)
                .frame(width: 96, height: 96)

            Text("ひと休み中")
                .font(.headline)
                .fontWeight(.bold)

            Text("遠くを20秒見てみよう")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Button("計測に戻る") {
                WKInterfaceDevice.current().play(.click)
                withAnimation { isResting = false }
            }
            .buttonStyle(.bordered)
        }
    }

    private var header: some View {
        HStack {
            Text("Me-yasume")
            Spacer()
            TimelineView(.periodic(from: .now, by: 60)) { context in
                Text(context.date, format: .dateTime.hour().minute())
            }
        }
        .font(.system(.caption2, design: .rounded, weight: .bold))
    }
}

private enum WatchPalette {
    static let background = Color(red: 0.965, green: 0.953, blue: 0.988)
    static let surface = Color.white
    static let main = Color(red: 0.788, green: 0.710, blue: 0.996)
    static let text = Color(red: 0.161, green: 0.141, blue: 0.231)
}

struct WatchRootView_Previews: PreviewProvider {
    static var previews: some View {
        WatchRootView()
    }
}
