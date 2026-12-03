import SwiftUI

enum DeckTheme: String, CaseIterable, Identifiable {
    case midnight
    case tidal
    case ember
    case amethyst

    static let storageKey = "appearance.theme"
    var id: Self { self }
    var title: String { rawValue.capitalized }

    var accent: Color {
        switch self {
        case .midnight: return swatch(0xBCBEFC)
        case .tidal: return swatch(0x82DCED)
        case .ember: return swatch(0xF2B67C)
        case .amethyst: return swatch(0xD6B5F3)
        }
    }

    fileprivate var upperSurface: Color {
        switch self {
        case .midnight: return swatch(0x16161D)
        case .tidal: return swatch(0x13303A)
        case .ember: return swatch(0x392518)
        case .amethyst: return swatch(0x30243C)
        }
    }

    fileprivate var lowerSurface: Color {
        switch self {
        case .midnight: return swatch(0x07070A)
        case .tidal: return swatch(0x081216)
        case .ember: return swatch(0x180F09)
        case .amethyst: return swatch(0x150E1A)
        }
    }

    var backdrop: LinearGradient {
        LinearGradient(colors: [upperSurface, lowerSurface], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var panelBackdrop: some View {
        ZStack {
            backdrop
            if self == .midnight {
                RadialGradient(colors: [swatch(0x9A6865).opacity(0.26), .clear],
                               center: .bottomLeading, startRadius: 6, endRadius: 260)
                RadialGradient(colors: [swatch(0x555783).opacity(0.26), .clear],
                               center: .topTrailing, startRadius: 4, endRadius: 320)
            }
        }
    }

    private func swatch(_ rgb: UInt32) -> Color {
        Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
              green: Double((rgb >> 8) & 255) / 255,
              blue: Double(rgb & 255) / 255, opacity: 1)
    }
}

enum DeckCardFinish: String, CaseIterable, Identifiable {
    case tinted
    case glass
    case minimal

    static let storageKey = "appearance.cardFinish"
    var id: Self { self }
    var title: String { rawValue.capitalized }
}

struct AppearanceSettings: View {
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight
    @AppStorage(DeckCardFinish.storageKey) private var finish: DeckCardFinish = .tinted

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Appearance", systemImage: "paintpalette").font(.callout.weight(.semibold))
                Spacer()
                Button("Reset") {
                    theme = .midnight
                    finish = .tinted
                }
                .controlSize(.small)
                .disabled(theme == .midnight && finish == .tinted)
                .accessibilityLabel("Reset appearance")
            }
            HStack(spacing: 8) {
                ForEach(DeckTheme.allCases) { option in
                    Button { theme = option } label: {
                        VStack(spacing: 5) {
                            ZStack(alignment: .topTrailing) {
                                RoundedRectangle(cornerRadius: 7).fill(option.backdrop)
                                Capsule()
                                    .fill(option.accent.opacity(0.8))
                                    .frame(width: 24, height: 4)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                if option == theme {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(option.accent)
                                        .padding(4)
                                }
                            }
                            .frame(height: 34)
                            .overlay {
                                RoundedRectangle(cornerRadius: 7)
                                    .strokeBorder(option == theme ? option.accent : Color.white.opacity(0.16),
                                                  lineWidth: option == theme ? 1.5 : 1)
                            }
                            Text(option.title).font(.caption).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.title + " theme")
                    .accessibilityAddTraits(option == theme ? .isSelected : [])
                }
            }
            Picker("Card finish", selection: $finish) {
                ForEach(DeckCardFinish.allCases) { option in Text(option.title).tag(option) }
            }
            .pickerStyle(.segmented)
        }
        .tint(theme.accent)
    }
}

private struct DeckCardSurface: ViewModifier {
    let radius: CGFloat
    @ObservedObject private var studio = Studio.shared
    @AppStorage(DeckTheme.storageKey) private var theme: DeckTheme = .midnight
    @AppStorage(DeckCardFinish.storageKey) private var finish: DeckCardFinish = .tinted
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let look = studio.options.look
        let shape = RoundedRectangle(cornerRadius: look == .dashboard ? min(radius, 5) : radius, style: .continuous)
        content
            .background {
                switch look {
                case .liquid:
                    if reduceTransparency { shape.fill(theme.upperSurface) }
                    else { shape.fill(.ultraThinMaterial) }
                    shape.fill(LinearGradient(colors: [.white.opacity(0.18), .clear, theme.accent.opacity(0.18)], startPoint: .topLeading, endPoint: .bottomTrailing))
                case .physical:
                    shape.fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.10), Color(white: 0.065)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: .black.opacity(0.6), radius: 2, y: 2)
                case .dashboard:
                    shape.fill(theme.lowerSurface)
                    shape.inset(by: 3).strokeBorder(theme.accent.opacity(0.13))
                case .glass:
                switch finish {
                case .tinted:
                    shape.fill(theme.accent.opacity(0.085))
                case .glass:
                    if reduceTransparency {
                        shape.fill(theme.upperSurface)
                    } else {
                        shape.fill(.ultraThinMaterial)
                    }
                case .minimal:
                    Color.clear
                }
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [
                    look == .liquid ? .white.opacity(0.64) : theme.accent.opacity(look == .glass ? 0.18 : 0.42),
                    theme.accent.opacity(look == .dashboard ? 0.36 : 0.1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    func deckCardSurface(cornerRadius: CGFloat = 10) -> some View {
        modifier(DeckCardSurface(radius: cornerRadius))
    }
}
