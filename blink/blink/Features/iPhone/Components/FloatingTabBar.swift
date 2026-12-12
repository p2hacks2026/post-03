import SwiftUI

struct FloatingTabBar: View {
    @Binding var selectedTab: iPhoneTab
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.25, dampingFraction: 0.85)))
    private var dragOffset: CGFloat = 0

    private let tabs: [iPhoneTab] = [.home, .report, .settings]
    private let tabSpacing: CGFloat = 4
    private let tabHeight: CGFloat = 52
    private let tabForeground = Color(red: 25.0 / 255, green: 22.0 / 255, blue: 37.0 / 255)

    var body: some View {
        GeometryReader { geometry in
            let tabWidth = max(0, (geometry.size.width - tabSpacing * CGFloat(tabs.count - 1)) / CGFloat(tabs.count))
            let tabStride = tabWidth + tabSpacing
            let selectedIndex = tabs.firstIndex(of: selectedTab) ?? 0
            let selectedOffset = CGFloat(selectedIndex) * tabStride

            HStack(spacing: tabSpacing) {
                tabItem(tab: .home, title: "ホーム", systemImage: "house")
                tabItem(tab: .report, title: "レポート", systemImage: "doc.text")
                tabItem(tab: .settings, title: "設定", systemImage: "gearshape")
            }
            .background(alignment: .leading) {
                selectionMarker
                    .frame(width: tabWidth, height: tabHeight)
                    .offset(x: min(max(selectedOffset + dragOffset, 0), CGFloat(tabs.count - 1) * tabStride))
                    .animation(.spring(response: 0.25, dampingFraction: 0.85), value: selectedTab)
                    .allowsHitTesting(false)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .updating($dragOffset) { value, offset, _ in
                        guard (selectedOffset...selectedOffset + tabWidth).contains(value.startLocation.x) else {
                            return
                        }
                        offset = value.translation.width
                    }
                    .onEnded { value in
                        guard (selectedOffset...selectedOffset + tabWidth).contains(value.startLocation.x),
                              abs(value.translation.width) > abs(value.translation.height) else { return }
                        let destination = (selectedOffset + value.translation.width) / tabStride
                        let index = Int(min(max(destination.rounded(), 0), CGFloat(tabs.count - 1)))
                        guard index != selectedIndex else { return }
                        selectedTab = tabs[index]
                    }
            )
        }
        .frame(height: tabHeight)
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .background {
            Capsule()
                .fill(.white)
                .shadow(color: .black.opacity(0.10), radius: 18, y: 8)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
    }

    private var selectionMarker: some View {
        Capsule()
            .fill(
                LinearGradient(
                    colors: [.white.opacity(0.68), .white.opacity(0.22)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white, .white.opacity(0.28)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
    }

    private func tabItem(tab: iPhoneTab, title: String, systemImage: String) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: isSelected ? "\(systemImage).fill" : systemImage)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 20, weight: .medium))
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
            }
            .foregroundStyle(tabForeground)
            .frame(maxWidth: .infinity)
            .frame(height: tabHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct LiquidGlassBarBackground: ViewModifier {
    var tint: Color? = nil

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .glassEffect(tint.map { .regular.tint($0) } ?? .regular, in: .capsule)
        } else {
            content
                .background(tint ?? .clear, in: Capsule())
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    .white.opacity(0.85),
                                    .white.opacity(0.2),
                                    .white.opacity(0.55)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.2
                        )
                )
                .shadow(color: Color.black.opacity(0.10), radius: 18, x: 0, y: 8)
        }
    }
}

