import SwiftUI
import UIKit

extension Color {
    static let brand = Color(red: 0.42, green: 0.30, blue: 0.95)
    static let brandPink = Color(red: 0.95, green: 0.35, blue: 0.60)
    static let flame = Color(red: 1.0, green: 0.55, blue: 0.10)
    static let success = Color(red: 0.18, green: 0.74, blue: 0.40)
    static let danger = Color(red: 0.93, green: 0.30, blue: 0.32)
    static let gem = Color(red: 0.20, green: 0.70, blue: 0.95)
    static let gold = Color(red: 1.0, green: 0.78, blue: 0.20)
    static let card = Color(.secondarySystemBackground)
}

extension LinearGradient {
    static let brand = LinearGradient(colors: [.brand, .brandPink], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let flame = LinearGradient(colors: [.gold, .flame], startPoint: .top, endPoint: .bottom)
}

extension Skill {
    var color: Color {
        switch self {
        case .speaking: return Color(red: 0.95, green: 0.45, blue: 0.30)
        case .writing: return Color(red: 0.25, green: 0.60, blue: 0.95)
        case .reading: return Color(red: 0.20, green: 0.72, blue: 0.55)
        case .grammar: return Color(red: 0.62, green: 0.40, blue: 0.95)
        }
    }
}

/// "Basılabilir" 3B buton stili
struct ChunkyButtonStyle: ButtonStyle {
    var color: Color = .brand
    var foreground: Color = .white
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let fill = isEnabled ? color : Color.gray.opacity(0.35)
        configuration.label
            .font(.headline.weight(.heavy))
            .textCase(.uppercase)
            .foregroundStyle(isEnabled ? foreground : .secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(fill)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.25)))
                    .offset(y: configuration.isPressed ? 0 : 4)
            )
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(fill))
            .offset(y: configuration.isPressed ? 4 : 0)
            .padding(.bottom, 4)
            .animation(.spring(response: 0.2), value: configuration.isPressed)
    }
}

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(CardModifier(padding: padding)) }
}

/// Seçilebilir kart (onboarding ve ayarlarda)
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
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(selected ? color.opacity(0.14) : Color.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(selected ? color : Color.gray.opacity(0.2), lineWidth: selected ? 2.5 : 1)
                )
        }
        .buttonStyle(.plain)
    }
}

struct StatPill: View {
    var icon: String
    var value: String
    var color: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color)
            Text(value).font(.subheadline.weight(.bold)).monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(color.opacity(0.12), in: Capsule())
    }
}

struct RingView: View {
    var progress: Double
    var lineWidth: CGFloat = 12
    var gradient: AngularGradient = AngularGradient(colors: [.brand, .brandPink, .brand], center: .center)

    var body: some View {
        ZStack {
            Circle().stroke(Color.gray.opacity(0.15), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, progress))
                .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.8), value: progress)
        }
    }
}

struct ToastView: View {
    @Binding var message: String?

    var body: some View {
        if let message {
            Text(message)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(.ultraThickMaterial, in: Capsule())
                .shadow(radius: 10, y: 4)
                .padding(.top, 8)
                .padding(.horizontal)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: message) {
                    try? await Task.sleep(for: .seconds(3.5))
                    withAnimation { self.message = nil }
                }
                .onTapGesture { withAnimation { self.message = nil } }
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
        let color = [Color.brand, .brandPink, .gold, .success, .gem, .flame].randomElement()!
    }

    @State private var start = Date()
    @State private var pieces = (0..<90).map { _ in Piece() }

    var body: some View {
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
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size * 2.2, height: size * 2.2)
                .background(Color.gem, in: RoundedRectangle(cornerRadius: size * 0.6, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
