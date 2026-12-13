import SwiftUI
import UIKit

// Web sürümüyle (web/styles.css) aynı tasarım dili.
// İçerik katmanı: opak gruplu yüzeyler. Cam malzeme yalnızca sistem çubuklarında
// (TabView, gezinme çubuğu, sheet) ve bildirimde kullanılır.
// Kontrast oranları web/styles.css ile aynı değerlerden hesaplandı.

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xff) / 255,
                  green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }
}

extension Color {
    /// Açık/koyu görünüme göre değişen renk.
    static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
    static func hex(_ value: UInt32) -> Color { Color(UIColor(hex: value)) }

    /// Vurgu rengi metni ve ikonlar için (beyazda 6.80:1, koyu hücrede 5.95:1).
    static let brand = Color.dynamic(0x4A46D1, 0x8E8CFF)
    /// Dolgulu düğmeler; üzerinde beyaz metin (6.31:1 / 5.06:1).
    static let accentFill = Color.dynamic(0x4F4BD8, 0x5E5CE6)
    static let accentSoft = Color.dynamic(0x4F4BD8, 0x7D7AFF).opacity(0.14)

    static let success = Color.dynamic(0x1A7F4B, 0x30D158)
    static let successFill = Color.hex(0x1A7F4B)
    static let danger = Color.dynamic(0xD70015, 0xFF6961)
    static let dangerFill = Color.hex(0xD70015)
    static let warning = Color.dynamic(0xB25000, 0xFFB340)

    // Yalnızca ikonlarda (metin taşımaz)
    static let flame = Color.hex(0xFF7A1A)
    static let gem = Color.hex(0x0A84FF)
    static let gold = Color.hex(0xF5A623)
    static let medal = Color.hex(0xFFD66B)

    static let groupedBackground = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
    static let fill2 = Color(.tertiarySystemFill)
}

extension Skill {
    /// Beyaz metinle en az 4.5:1 kontrast veren beceri renkleri (web ile aynı).
    var color: Color {
        switch self {
        case .speaking: return .hex(0xC4472B)   // 4.90:1
        case .writing: return .hex(0x2F6FDB)    // 4.75:1
        case .reading: return .hex(0x17784F)    // 5.47:1
        case .grammar: return .hex(0x7A4FD6)    // 5.36:1
        }
    }
}

enum Radius {
    static let small: CGFloat = 10
    static let medium: CGFloat = 14
    static let large: CGFloat = 22
}

// MARK: - Düğmeler

/// Ana eylem: düz dolgu, 50pt yükseklik. Basınca anında tepki verir (yay, sıçramasız).
struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = .accentFill
    var foreground: Color = .white
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .background(color, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.85 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 1), value: configuration.isPressed)
    }
}

/// İkincil eylem: renkli metin, açık vurgu zemini.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.brand)
            .frame(maxWidth: .infinity, minHeight: 50)
            .padding(.horizontal, 16)
            .background(Color.accentSoft, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 1), value: configuration.isPressed)
    }
}

/// Liste satırları ve kartlar için basılma geri bildirimi.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

// MARK: - Yüzeyler

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardModifier(padding: padding)) }

    /// Küçük, büyük harfli bölüm etiketi (web'deki .eyebrow / .section-label).
    func eyebrow() -> some View {
        font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
    }
}

/// Seçilebilir satır: opak hücre, seçiliyken 2pt vurgu çerçevesi.
struct SelectableCard<Content: View>: View {
    var selected: Bool
    var color: Color = .brand
    var action: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            content()
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
                        .strokeBorder(selected ? color : .clear, lineWidth: 2)
                )
                .contentShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Üstteki küçük sayaçlar (seri, elmas, XP).
struct StatPill: View {
    var icon: String
    var value: String
    var color: Color

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon).foregroundStyle(color).imageScale(.small)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background(Color.card, in: Capsule())
    }
}

/// Kare köşeli beceri simgesi.
struct SkillBadge: View {
    var skill: Skill
    var size: CGFloat = 36
    var body: some View {
        Image(systemName: skill.icon)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(skill.color, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

struct RingView: View {
    var progress: Double
    var lineWidth: CGFloat = 12
    var color: Color = .brand

    var body: some View {
        ZStack {
            Circle().stroke(Color.fill2, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 1), value: progress)
        }
    }
}

/// Uygulama işareti: yalnızca karşılama ve bekleme ekranlarında.
struct AppGlyph: View {
    var size: CGFloat = 88
    var body: some View {
        Text("Aa")
            .font(.system(size: size * 0.42, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(Color.accentFill, in: RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct ToastView: View {
    @Binding var message: String?

    var body: some View {
        if let message {
            Text(message)
                .font(.subheadline.weight(.medium))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
                .padding(.top, 8)
                .padding(.horizontal)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(3.5))
                    withAnimation(.spring(response: 0.35, dampingFraction: 1)) { self.message = nil }
                }
                .onTapGesture { withAnimation(.spring(response: 0.35, dampingFraction: 1)) { self.message = nil } }
                .accessibilityAddTraits(.isStaticText)
        }
    }
}

struct ConfettiView: View {
    private struct Piece {
        let x = Double.random(in: 0...1)
        let delay = Double.random(in: 0...0.8)
        let speed = Double.random(in: 0.45...1.0)
        let size = Double.random(in: 7...12)
        let spin = Double.random(in: 1...4)
        let drift = Double.random(in: -0.12...0.12)
        let color = [Color.accentFill, .gold, .successFill, .gem, .flame, .medal].randomElement()!
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var pieces = (0..<90).map { _ in Piece() }

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { timeline in
                Canvas { ctx, size in
                    let t = timeline.date.timeIntervalSince(start)
                    for p in pieces {
                        let local = t - p.delay
                        guard local > 0 else { continue }
                        let y = local * p.speed * size.height * 0.55 - 20
                        guard y < size.height + 20 else { continue }
                        let x = (p.x + p.drift * sin(local * p.spin)) * size.width
                        var c = ctx
                        c.translateBy(x: x, y: y)
                        c.rotate(by: .radians(local * p.spin * 2))
                        c.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)), with: .color(p.color))
                    }
                }
            }
            .allowsHitTesting(false)
            .ignoresSafeArea()
        }
    }
}

/// Gezinme çubuğundaki yuvarlak ikon düğmesi (44pt).
struct CircleIcon: View {
    var systemName: String
    var body: some View {
        Image(systemName: systemName)
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .background(Color.fill2, in: Circle())
    }
}

/// Dinle düğmesi: en az 44pt, açık dolgulu yuvarlak.
struct SpeakButton: View {
    var text: String
    var language: TargetLanguage
    var slow = false
    var size: CGFloat = 20

    var body: some View {
        Button {
            Speaker.shared.speak(text, language: language, slow: slow)
        } label: {
            Image(systemName: slow ? "tortoise.fill" : "speaker.wave.2.fill")
                .font(.system(size: max(15, size * 0.85), weight: .semibold))
                .foregroundStyle(Color.brand)
                .frame(width: max(44, size * 2.2), height: max(44, size * 2.2))
                .background(Color.fill2, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(slow ? T("Yavaş dinle", "Listen slowly") : T("Dinle", "Listen"))
    }
}
