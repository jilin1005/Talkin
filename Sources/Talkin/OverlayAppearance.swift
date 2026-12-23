import SwiftUI

enum OverlayTheme: String, CaseIterable {
    case ink, paper, ocean, forest, lilac

    private var colors: (name: String, background: Int, foreground: Int, accent: Int) {
        switch self {
        case .ink: return (L("墨夜", "Ink"), 0x191A20, 0xF8F6F2, 0xF3C482)
        case .paper: return (L("宣纸", "Paper"), 0xFCF6EA, 0x282625, 0x924526)
        case .ocean: return (L("深海", "Ocean"), 0x11233B, 0xF3F8FF, 0x89CCFF)
        case .forest: return (L("松林", "Pine"), 0x142D29, 0xF1F8F2, 0x88E3C1)
        case .lilac: return (L("丁香", "Lilac"), 0xF1ECFA, 0x2E2640, 0x674198)
        }
    }

    private func color(_ hex: Int) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }

    var name: String { colors.name }
    var scheme: ColorScheme { self == .paper || self == .lilac ? .light : .dark }
    var background: Color { color(colors.background) }
    var text: Color { color(colors.foreground) }
    var secondary: Color { text.opacity(0.69) }
    var accent: Color { color(colors.accent) }
    var surface: Color { text.opacity(0.07) }
    var rule: Color { text.opacity(0.13) }
    var success: Color { color(scheme == .light ? 0x137252 : 0x70DFAD) }
    var warning: Color { color(scheme == .light ? 0x98451D : 0xFFC187) }
    var danger: Color { color(scheme == .light ? 0xAD3036 : 0xFF9996) }
}

struct OverlayAppearance: View {
    @ObservedObject var model: OverlayModel

    var body: some View {
        VStack(spacing: 14) {
            HStack {
                Text(L("字幕外观", "Appearance")).font(.headline)
                Spacer()
                Button(L("恢复默认", "Reset")) { model.resetAppearance() }.controlSize(.small)
            }
            HStack(spacing: 8) {
                ForEach(OverlayTheme.allCases, id: \.self) { theme in
                    Button { model.theme = theme } label: {
                        VStack(spacing: 5) {
                            Text("Aa").font(.system(size: 16, weight: .semibold, design: .serif))
                                .foregroundStyle(theme.accent).frame(maxWidth: .infinity).frame(height: 35)
                                .background(theme.background, in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(model.theme == theme ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: model.theme == theme ? 2 : 1))
                            Text(theme.name).font(.caption).lineLimit(1)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityLabel(theme.name)
                    .accessibilityAddTraits(model.theme == theme ? .isSelected : [])
                }
            }
            Grid(horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text(L("字号", "Text size"))
                    Slider(value: $model.fontSize, in: 13...40, step: 1).accessibilityLabel(L("字号", "Text size"))
                    Text("\(Int(model.fontSize)) pt")
                }
                GridRow {
                    Text(L("圆角", "Corners"))
                    Slider(value: $model.cornerRadius, in: 0...32, step: 1).accessibilityLabel(L("圆角", "Corners"))
                    Text("\(Int(model.cornerRadius)) pt")
                }
                GridRow {
                    Text(L("不透明度", "Opacity"))
                    Slider(value: $model.opacity, in: 0.5...1, step: 0.01).accessibilityLabel(L("不透明度", "Opacity"))
                    Text("\(Int((model.opacity * 100).rounded()))%")
                }
            }.monospacedDigit().controlSize(.small)
            Toggle(L("显示原文", "Show original text"), isOn: $model.showOriginal)
                .toggleStyle(.switch).controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
