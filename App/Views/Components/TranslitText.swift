import SwiftUI

// MARK: - Latin harfleriyle gösterim (Rusça vb.)

private struct TranslitModeKey: EnvironmentKey {
    static let defaultValue: TranslitMode = .off
}

extension EnvironmentValues {
    /// Ders ve sohbet ekranlarında hedef dil metninin nasıl gösterileceği
    var translitMode: TranslitMode {
        get { self[TranslitModeKey.self] }
        set { self[TranslitModeKey.self] = newValue }
    }
}

extension UserProfile {
    /// Ekranlara verilecek gösterim modu (Kiril olmayan dillerde kapalı)
    var effectiveTranslit: TranslitMode { latinOn ? translit : .off }
}

extension Translit {
    /// Tek satırlık metin: `latin` modunda Latin, diğerlerinde olduğu gibi
    static func display(_ s: String, _ mode: TranslitMode) -> String {
        mode == .latin ? latin(s) : s
    }

    /// Karışık metin (açıklama, gramer): `both` modunda Kiril parçalarının yanına parantez içinde Latin
    static func inline(_ s: String, _ mode: TranslitMode) -> String {
        switch mode {
        case .off: return s
        case .latin: return latin(s)
        case .both:
            guard hasCyrillic(s), let re = try? NSRegularExpression(pattern: "[\\u0400-\\u04FF][\\u0400-\\u04FF'’\\- ]*[\\u0400-\\u04FF]|[\\u0400-\\u04FF]") else { return s }
            var out = s
            for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).reversed() {
                guard let r = Range(m.range, in: out) else { continue }
                let word = String(out[r])
                out.replaceSubrange(r, with: "\(word) (\(latin(word)))")
            }
            return out
        }
    }
}

/// Hedef dildeki metin. `both` modunda altında Latin harfleriyle okunuşu gösterilir.
struct TLText: View {
    let text: String
    var font: Font = .body
    var subFont: Font = .subheadline
    var alignment: HorizontalAlignment = .leading
    @Environment(\.translitMode) private var mode

    var body: some View {
        if mode == .off || !Translit.hasCyrillic(text) {
            Text(text).font(font)
        } else if mode == .latin {
            Text(Translit.latin(text)).font(font)
        } else {
            VStack(alignment: alignment, spacing: 2) {
                Text(text).font(font)
                Text(Translit.latin(text)).font(subFont.weight(.medium)).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Kiril/Latin yazım ipucu (yazılı cevap alanlarının altında)
struct LatinInputHint: View {
    let target: TargetLanguage
    @Environment(\.translitMode) private var mode

    var body: some View {
        if mode != .off {
            Label(T("\(target.localizedName) Kiril veya Latin harfleriyle yazabilirsin", "You can type \(target.localizedName) in Cyrillic or Latin letters"),
                  systemImage: "info.circle")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Öğretici kart ("önce öğret, sonra sor")

struct LearnCardView: View {
    let exercise: Exercise
    let target: TargetLanguage
    @Environment(\.translitMode) private var mode

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(T("YENİ", "NEW"), systemImage: "sparkles")
                .font(.footnote.weight(.semibold)).foregroundStyle(Color.brand)

            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 8) {
                    TLText(text: exercise.word ?? "", font: .system(size: 34, weight: .heavy), subFont: .title3)
                    Spacer(minLength: 0)
                    SpeakButton(text: exercise.word ?? "", language: target, size: 18)
                    SpeakButton(text: exercise.word ?? "", language: target, slow: true, size: 15)
                }
                Text(exercise.meaning ?? "")
                    .font(.title2.weight(.semibold)).foregroundStyle(Color.brand)

                if let example = exercise.example, !example.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top) {
                            TLText(text: example, font: .headline, subFont: .subheadline)
                            Spacer(minLength: 0)
                            SpeakButton(text: example, language: target, size: 14)
                        }
                        if let m = exercise.exampleMeaning, !m.isEmpty {
                            Text(m).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.fill2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if let note = exercise.note, !note.isEmpty {
                    Label {
                        Text(Translit.inline(note, mode)).font(.subheadline).foregroundStyle(.secondary)
                    } icon: {
                        Image(systemName: "lightbulb").foregroundStyle(Color.brand)
                    }
                }
            }
            .padding(6)
            .card()
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Speaker.shared.speak(exercise.word ?? "", language: target) }
        }
    }
}

// MARK: - Yükleme çubukları

/// Tahmini süreye göre ilerleyen çubuk (1 - e^(-t/τ)); iş bitince görünüm kalkar.
struct TimedProgressBar: View {
    /// Tahmini süre (saniye)
    var estimate: Double = 12
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.1)) { context in
            let t = context.date.timeIntervalSince(start)
            let p = min(0.97, 0.04 + (1 - exp(-t / (estimate / 2.2))) * 0.93)
            HStack(spacing: 10) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.fill2)
                        Capsule().fill(Color.accentFill)
                            .frame(width: max(8, geo.size.width * p))
                            .animation(.linear(duration: 0.2), value: p)
                    }
                }
                .frame(height: 8)
                Text("%\(Int(p * 100))").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    .frame(minWidth: 40, alignment: .trailing)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(T("Yükleniyor", "Loading"))
            .accessibilityValue("\(Int(p * 100))%")
        }
        .frame(maxWidth: 320)
    }
}

/// Herhangi bir yapay zekâ isteği sürerken ekranın üstünde kayan ince çubuk
struct NetworkActivityBar: View {
    @State private var activity = AIActivity.shared
    @State private var phase = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Color.accentFill)
                .frame(width: reduceMotion ? geo.size.width : geo.size.width * 0.4, height: 3)
                .offset(x: reduceMotion ? 0 : (phase ? geo.size.width : -geo.size.width * 0.4))
                .animation(reduceMotion ? nil : .easeInOut(duration: 1.1).repeatForever(autoreverses: false), value: phase)
                .onAppear { phase = true }
        }
        .frame(height: 3)
        .opacity(activity.isBusy ? 1 : 0)
        .animation(.easeInOut(duration: 0.2), value: activity.isBusy)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
