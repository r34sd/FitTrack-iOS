import SwiftUI
import UIKit

// MARK: - Palette (matches the Android app's Color.kt)

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

enum Ink {
    static let bg = Color(hex: 0x0A0A0E)        // Ink900
    static let card = Color(hex: 0x131318)      // Ink800
    static let raised = Color(hex: 0x1C1C23)    // Ink700
    static let high = Color(hex: 0x282831)      // Ink600
    static let hairline = Color.white.opacity(0.08)
    static let hairlineBright = Color.white.opacity(0.15)

    static let text = Color(hex: 0xF4F4F6)
    static let text2 = Color(hex: 0x9D9DA8)
    static let text3 = Color(hex: 0x62626D)

    static let ember = Color(hex: 0xFF6A45)
    static let aqua = Color(hex: 0x5CD6E8)
    static let gold = Color(hex: 0xE6C07E)
}

enum Brand {
    static let ember = [Color(hex: 0xFF8A4C), Color(hex: 0xFF3D71)]
    static let aqua = [Color(hex: 0x7BE8F2), Color(hex: 0x3B8BFF)]
    static let gold = [Color(hex: 0xF5DCA8), Color(hex: 0xD49B45)]
}

/// Kept for older views: the standard card surface.
let cardBackground = Ink.card

// MARK: - Type scale (matches Type.kt)

extension Font {
    static let displayLarge = Font.system(size: 76, weight: .light).monospacedDigit()
    static let displayMedium = Font.system(size: 60, weight: .light).monospacedDigit()
    static let displaySmall = Font.system(size: 42, weight: .regular).monospacedDigit()
    static let headlineLarge = Font.system(size: 34, weight: .semibold).monospacedDigit()
    static let headlineMedium = Font.system(size: 30, weight: .semibold)
    static let headlineSmall = Font.system(size: 24, weight: .semibold).monospacedDigit()
    static let titleLarge = Font.system(size: 20, weight: .semibold)
    static let titleMedium = Font.system(size: 16, weight: .semibold)
    static let labelLarge = Font.system(size: 14, weight: .semibold)
    static let labelMedium = Font.system(size: 12, weight: .medium)
    static let bodyLarge = Font.system(size: 16)
    static let bodySmall = Font.system(size: 13)
}

enum Haptics {
    static func tick() { UISelectionFeedbackGenerator().selectionChanged() }
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func confirm() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func phase() { UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

// MARK: - Components (matches Components.kt)

/// Soft press-in scale for anything tappable.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

/// Dark card with a top-lit hairline edge and an optional soft colour glow from the top.
struct PremiumCard<Content: View>: View {
    var glow: Color? = nil
    var padding: CGFloat = 20
    var radius: CGFloat = 28
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(Ink.card)
                    if let glow {
                        GeometryReader { geo in
                            RadialGradient(colors: [glow.opacity(0.20), .clear],
                                           center: .top, startRadius: 0, endRadius: geo.size.width * 0.85)
                        }
                        .clipShape(shape)
                    }
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [Ink.hairlineBright, Ink.hairline],
                                                  startPoint: .top, endPoint: .bottom), lineWidth: 1)
            }
    }
}

/// Small wide-tracked uppercase label.
struct Overline: View {
    let text: String
    var color: Color = Ink.text2

    init(_ text: String, color: Color = Ink.text2) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.8)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// Screen title block: overline + large heading.
struct ScreenHeader: View {
    let overline: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Overline(overline)
            Text(title)
                .font(.headlineMedium)
                .foregroundStyle(Ink.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Icon on a softly tinted circle.
struct IconBadge: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .fontWeight(.semibold)
            .foregroundStyle(tint)
            .frame(width: size * 0.5, height: size * 0.5)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: Circle())
    }
}

/// Circular secondary control (±, reset, settings…).
struct RoundIconButton: View {
    let symbol: String
    var size: CGFloat = 44
    var container: Color = Ink.raised
    var tint: Color = Ink.text
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(container, in: Circle())
                .overlay(Circle().strokeBorder(Ink.hairline, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
    }
}

/// Primary call-to-action: full pill with the signature gradient.
struct GradientButton: View {
    let title: String
    var symbol: String? = nil
    var colors: [Color] = Brand.ember
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.confirm()
            action()
        } label: {
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 17, weight: .bold))
                }
                Text(title).font(.labelLarge).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing), in: Capsule())
        }
        .buttonStyle(PressableStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.38)
    }
}

/// Secondary pill: dark fill with a hairline edge.
struct OutlineButton: View {
    let title: String
    var symbol: String? = nil
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                }
                Text(title).font(.labelLarge)
            }
            .foregroundStyle(Ink.text)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(Ink.raised, in: Capsule())
            .overlay(Capsule().strokeBorder(Ink.hairline, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }
}

/// Progress ring with a gradient stroke and a soft halo behind it.
struct GradientRing: View {
    let progress: Double
    let colors: [Color]
    var lineWidth: CGFloat = 14

    var body: some View {
        let p = min(max(progress, 0), 1)
        let gradient = AngularGradient(colors: colors + [colors[0]], center: .center,
                                       startAngle: .degrees(0), endAngle: .degrees(360))
        ZStack {
            Circle().stroke(Color.white.opacity(0.06), lineWidth: lineWidth)
            if p > 0 {
                Circle()
                    .trim(from: 0, to: p)
                    .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth * 2.2, lineCap: .round))
                    .opacity(0.18)
                    .blur(radius: 6)
                Circle()
                    .trim(from: 0, to: p)
                    .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
            }
        }
        .rotationEffect(.degrees(-90))
        .padding(lineWidth / 2)
    }
}

/// Thin divider line used inside cards.
struct HairlineDivider: View {
    var body: some View {
        Rectangle().fill(Ink.hairline).frame(height: 1)
    }
}

/// Segmented pill control (dark track, lifted selection).
struct PillPicker<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    var enabled = true
    var height: CGFloat = 34
    let label: (Option) -> String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let selected = option == selection
                Button {
                    Haptics.tick()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { selection = option }
                } label: {
                    Text(label(option))
                        .font(.labelMedium)
                        .foregroundStyle(selected ? Ink.text : Ink.text2)
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .background(selected ? Ink.high : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!enabled)
            }
        }
        .padding(4)
        .background(Ink.bg, in: Capsule())
        .overlay(Capsule().strokeBorder(Ink.hairline, lineWidth: 1))
    }
}

/// Row of quick-pick chips (selected chip turns white).
struct ChipRow: View {
    let values: [Int]
    let selected: Int?
    var height: CGFloat = 40
    let onPick: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(values, id: \.self) { v in
                let isOn = v == selected
                Button {
                    Haptics.tick()
                    onPick(v)
                } label: {
                    Text("\(v)")
                        .font(.labelLarge)
                        .foregroundStyle(isOn ? Ink.bg : Ink.text2)
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .background(isOn ? Ink.text : Ink.raised, in: Capsule())
                        .overlay(Capsule().strokeBorder(Ink.hairline, lineWidth: 1))
                }
                .buttonStyle(PressableStyle())
            }
        }
    }
}

extension View {
    /// Dark list styling for List-based screens.
    func inkList() -> some View {
        scrollContentBackground(.hidden)
            .background(Ink.bg.ignoresSafeArea())
    }

    /// Ink background behind a whole screen.
    func inkScreen() -> some View {
        background(Ink.bg.ignoresSafeArea())
    }
}

// MARK: - Custom tab bar (matches PremiumNavBar)

struct TabItem {
    let label: String
    let symbol: String
}

struct PremiumTabBar: View {
    @Binding var selection: Int
    let items: [TabItem]

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Ink.hairline).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    let selected = index == selection
                    Button {
                        guard index != selection else { return }
                        Haptics.tick()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.82)) { selection = index }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(selected ? Ink.ember : Ink.text2)
                            if selected {
                                Text(item.label)
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(Ink.text)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                            }
                        }
                        .padding(.horizontal, selected ? 14 : 10)
                        .frame(height: 44)
                        .background(selected ? Ink.raised : .clear, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(item.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    if index < items.count - 1 { Spacer(minLength: 0) }
                }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 4)
        }
        .background(Ink.bg.ignoresSafeArea(edges: .bottom))
    }
}

// MARK: - Snackbar

struct Toast: Identifiable {
    let id = UUID()
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
}

struct ToastView: View {
    let toast: Toast
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(toast.message)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(Ink.text)
                .lineLimit(2)
            Spacer(minLength: 0)
            if let title = toast.actionTitle {
                Button {
                    toast.action?()
                    dismiss()
                } label: {
                    Text(title)
                        .font(.labelLarge)
                        .foregroundStyle(Ink.ember)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background(Ink.high, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ink.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 12, y: 4)
        .padding(.horizontal, 16)
    }
}
