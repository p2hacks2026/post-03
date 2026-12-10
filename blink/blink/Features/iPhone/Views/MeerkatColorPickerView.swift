import SwiftUI

struct MeerkatColorPickerView: View {
    @Binding var selection: MeerkatColor
    @Environment(\.dismiss) private var dismiss

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 16), count: dynamicTypeSize.isAccessibilitySize ? 2 : 3)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            VStack(spacing: 10) {
                                MeerkatFaceView(color: selection)
                                    .frame(width: 112, height: 80)
                                    .accessibilityHidden(true)
                                Text(selection.characterName)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(iPhoneTheme.textPrimary)
                            }
                            .padding(16)
                        }
                        .frame(maxWidth: 176)
                        .iPhoneCard(backgroundColor: iPhoneTheme.softPurple)

                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(MeerkatColor.allCases) { color in
                            colorButton(color)
                        }
                    }
                }
                .padding(24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .background(iPhoneTheme.background)
            .navigationTitle("ミーアキャットを選ぶ")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                        .tint(iPhoneTheme.accentPurple)
                }
            }
        }
    }

    private func colorButton(_ color: MeerkatColor) -> some View {
        let isSelected = selection == color
        let shape = RoundedRectangle(cornerRadius: 16)

        return Button {
            selection = color
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    VStack(spacing: 6) {
                        MeerkatFaceView(color: color)
                            .frame(maxWidth: 58, maxHeight: 38)
                            .accessibilityHidden(true)
                        Text(color.characterName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(iPhoneTheme.textPrimary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(12)
                }
            .background(isSelected ? iPhoneTheme.softPurple : iPhoneTheme.cardBackground, in: shape)
            .overlay {
                shape.strokeBorder(isSelected ? iPhoneTheme.accentPurple : .clear, lineWidth: 2)
            }
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.white, iPhoneTheme.accentPurple)
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.characterName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
