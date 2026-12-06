#if os(macOS)
import AppKit
import SwiftUI

struct MeasurementMenuView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var isActionHovered = false
    @ObservedObject var measurement: MeasurementController

    private var statusColor: Color {
        colorScheme == .dark ? Color(red: 0.87, green: 0.83, blue: 0.93)
            : Color(red: 103 / 255, green: 95 / 255, blue: 118 / 255)
    }

    private var actionColor: Color {
        colorScheme == .dark ? Color(red: 0.96, green: 0.93, blue: 0.98)
            : Color(red: 41 / 255, green: 36 / 255, blue: 59 / 255)
    }

    private func menuFont(size: CGFloat, weight: Font.Weight) -> Font {
        let name = weight == .bold ? "NotoSansJP-Bold" : "NotoSansJP-Regular"
        if NSFont(name: name, size: size) != nil {
            return .custom(name, fixedSize: size)
        }
        return .system(size: size, weight: weight)
    }

    private var status: String {
        if measurement.isChanging { return measurement.status }
        if measurement.isOnBreak { return "休憩中" }
        return measurement.hasSession ? "計測中" : measurement.status
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Circle()
                    .fill(measurement.hasSession && !measurement.isOnBreak
                          ? Color(red: 0.49, green: 0.37, blue: 0.80)
                          : Color(red: 0.63, green: 0.61, blue: 0.68))
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(status)
                    .font(menuFont(size: 11, weight: .bold))
                    .foregroundStyle(statusColor)
            }
            .padding(.horizontal, 12)
            .frame(height: 22)
            Divider()

            Button {
                if measurement.hasSession {
                    measurement.stop()
                } else {
                    measurement.start()
                }
            } label: {
                Text(measurement.hasSession ? "計測を停止" : "計測を開始")
                    .font(menuFont(size: 14, weight: .regular))
                    .foregroundStyle(actionColor)
                    .opacity(measurement.isChanging ? 0.5 : 1)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .background {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(Color.black.opacity(colorScheme == .dark ? 0.20 : 0.08))
                            .opacity(isActionHovered && !measurement.isChanging ? 1 : 0)
                            .animation(.easeOut(duration: 0.12), value: isActionHovered)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .onHover { isActionHovered = $0 }
            .disabled(measurement.isChanging)
            .accessibilityIdentifier("measurement-menu-action")
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(width: 224)
    }
}
#endif
