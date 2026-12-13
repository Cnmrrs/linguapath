import SwiftUI

struct LessonView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var vm: LessonViewModel
    @State private var confirmQuit = false

    init(spec: LessonSpec) {
        _vm = State(initialValue: LessonViewModel(spec: spec))
    }

    private var target: TargetLanguage { app.profile?.target ?? .english }

    var body: some View {
        Group {
            switch vm.phase {
            case .loading: LessonLoadingView(spec: vm.spec, flag: target.flag)
            case .failed(let message): failedView(message)
            case .intro: introView
            case .exercises: exerciseView
            case .finished(let reward): LessonFinishedView(reward: reward, goal: app.profile?.goal ?? .personal) { dismiss() }
            }
        }
        .background(Color.groupedBackground.ignoresSafeArea())
        .environment(\.translitMode, app.profile?.effectiveTranslit ?? .off)
        .task { if vm.content == nil { await vm.load(app: app) } }
        .interactiveDismissDisabled()
    }

    // MARK: Hata

    private func failedView(_ message: String) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 30, weight: .semibold))
                .foregroundStyle(Color.warning)
                .frame(width: 64, height: 64).background(Color.fill2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            Text(T("Ders hazırlanamadı", "Couldn't prepare the lesson")).font(.title2.bold())
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal)
            Spacer()
            Button(T("Tekrar dene", "Try Again")) { Task { await vm.load(app: app) } }
                .buttonStyle(PrimaryButtonStyle())
            Button(T("Kapat", "Close")) { dismiss() }.tint(Color.brand).frame(minHeight: 44).padding(.bottom)
        }
        .padding()
    }

    // MARK: Giriş

    private var introView: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { GlassCircleIcon(systemName: "xmark") }
                    .accessibilityLabel(T("Kapat", "Close"))
                Spacer()
            }
            .padding()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label(vm.spec.skill.title, systemImage: vm.spec.skill.icon)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(minHeight: 30)
                        .background(vm.spec.skill.color, in: Capsule())
                    Text(vm.spec.title).font(.largeTitle.weight(.bold))
                    if let intro = vm.content?.intro, !intro.isEmpty {
                        Text(intro).font(.body).foregroundStyle(.secondary)
                    }
                    if let vocab = vm.content?.vocabulary, !vocab.isEmpty {
                        Text(T("Bu dersin kelimeleri", "Words in This Lesson")).font(.title3.weight(.bold)).padding(.top, 6)
                        ForEach(vocab, id: \.self) { item in
                            HStack(spacing: 12) {
                                SpeakButton(text: item.word, language: target, size: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    TLText(text: item.word, font: .headline, subFont: .subheadline)
                                    Text(item.meaning).font(.subheadline).foregroundStyle(.secondary)
                                    if let ex = item.example, !ex.isEmpty {
                                        TLText(text: ex, font: .caption.italic(), subFont: .caption2).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .card(padding: 12)
                        }
                    }
                    let teaching = vm.exercises.filter(\.isTeaching).count
                    Label(T("\(teaching) öğretici kart · \(vm.exercises.count - teaching) alıştırma · ~\(vm.spec.estimatedMinutes) dk",
                            "\(teaching) teaching cards · \(vm.exercises.count - teaching) exercises · ~\(vm.spec.estimatedMinutes) min"), systemImage: "list.bullet.rectangle")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .floatingBottomBar {
                Button(T("Başla", "Start")) { vm.begin(app: app) }
                    .buttonStyle(GlassProminentButtonStyle())
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
    }

    // MARK: Egzersizler

    private var exerciseView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { confirmQuit = true } label: { GlassCircleIcon(systemName: "xmark") }
                    .accessibilityLabel(T("Kapat", "Close"))
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color(.systemFill))
                        Capsule().fill(Color.brand)
                            .frame(width: max(4, geo.size.width * vm.progressFraction))
                            .animation(.spring(response: 0.4, dampingFraction: 1), value: vm.progressFraction)
                    }
                }
                .frame(height: 4)
                .accessibilityElement()
                .accessibilityLabel(T("İlerleme", "Progress"))
                .accessibilityValue("\(Int(vm.progressFraction * 100))%")
                if vm.combo >= 2 {
                    Label("\(vm.combo)", systemImage: "flame.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.warning)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
            .glassGroup()
            .animation(.spring(response: 0.3, dampingFraction: 1), value: vm.combo)

            ScrollView {
                if let ex = vm.current {
                    ExerciseContainer(exercise: ex, target: target, response: $vm.response, locked: vm.checkState != .idle,
                                      onSubmit: { if vm.checkState == .idle && vm.canCheck { Task { await vm.check(app: app) } } })
                        .id(ex.id)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 20)
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .animation(.easeInOut(duration: 0.3), value: vm.index)
            .floatingBottomBar { bottomPanel }
        }
        .confirmationDialog(T("Dersten çıkmak istiyor musun? İlerlemen kaydedilmeyecek.", "Quit the lesson? Your progress won't be saved."),
                            isPresented: $confirmQuit, titleVisibility: .visible) {
            Button(T("Çık", "Quit"), role: .destructive) {
                vm.abandon()
                dismiss()
            }
            Button(T("Devam et", "Keep Learning"), role: .cancel) {}
        }
    }

    @ViewBuilder
    private var bottomPanel: some View {
        switch vm.checkState {
        case .idle, .checking:
            Button {
                Task { await vm.check(app: app) }
            } label: {
                if vm.checkState == .checking {
                    ProgressView().tint(.white)
                } else {
                    Text(vm.current?.type == .grammarTip ? T("Anladım", "Got It") : vm.current?.type == .learn ? T("Öğrendim", "Got It") : T("Kontrol et", "Check"))
                }
            }
            .buttonStyle(GlassProminentButtonStyle())
            .disabled(!vm.canCheck || vm.checkState == .checking)
            .padding(.horizontal, 16).padding(.bottom, 8)
        case .done(let result):
            FeedbackPanel(result: result, target: target) {
                withAnimation { vm.next(app: app) }
            }
            .transition(.move(edge: .bottom))
        }
    }
}

// MARK: - Geri bildirim paneli

struct FeedbackPanel: View {
    let result: CheckResult
    let target: TargetLanguage
    var onContinue: () -> Void
    @Environment(\.translitMode) private var translitMode

    private var color: Color { result.correct ? .success : .danger }
    private var fill: Color { result.correct ? .successFill : .dangerFill }

    private var title: String {
        if result.correct {
            return [T("Harika!", "Awesome!"), T("Mükemmel!", "Perfect!"), T("Süpersin!", "Great job!"), T("Aynen böyle!", "Nailed it!")].randomElement()!
        }
        return T("Neredeyse!", "Not quite!")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: result.correct ? "checkmark.circle.fill" : "xmark.circle.fill").font(.title2)
                Text(title).font(.title2.weight(.bold))
                Spacer()
                if let score = result.score { Text("\(score)/100").font(.headline.monospacedDigit()) }
            }
            .foregroundStyle(color)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let answer = result.correctAnswer, !answer.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(T("Doğru cevap", "Correct answer")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            HStack(alignment: .top) {
                                TLText(text: answer, font: .body.weight(.semibold), subFont: .subheadline)
                                Spacer()
                                SpeakButton(text: answer, language: target, size: 12)
                            }
                        }
                    }
                    if let corrected = result.corrected, !corrected.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(T("Düzeltilmiş hali", "Corrected version")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            TLText(text: corrected, font: .body, subFont: .subheadline)
                        }
                    }
                    if let feedback = result.feedback, !feedback.isEmpty {
                        Text(Translit.inline(feedback, translitMode)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 220)
            .fixedSize(horizontal: false, vertical: true)

            Button(T("Devam", "Continue"), action: onContinue)
                .buttonStyle(GlassProminentButtonStyle(color: fill))
        }
        .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 12)
        // İşlev katmanı: alttan gelen cam panel (sheets.md, liquid-glass.md)
        .liquidGlass(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .padding(.horizontal, 8).padding(.bottom, 4)
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Yükleniyor

struct LessonLoadingView: View {
    let spec: LessonSpec
    let flag: String
    @State private var bounce = false
    @State private var tip = 0

    private var tips: [String] {
        [
            T("💡 Her gün az ama düzenli çalışmak, haftada bir uzun çalışmaktan daha etkilidir.", "💡 A little every day beats one long session a week."),
            T("💡 Yeni kelimeleri sesli tekrar etmek hafızaya yerleşmelerini hızlandırır.", "💡 Repeating new words out loud helps them stick."),
            T("💡 Hata yapmak öğrenmenin en hızlı yolu — hatalarını sonra tekrar edeceğiz.", "💡 Mistakes are the fastest way to learn — we'll review yours."),
            T("💡 Öğrendiğin bir cümleyi bugün gerçek hayatta kullanmayı dene!", "💡 Try using a sentence you learn today in real life!")
        ]
    }

    var body: some View {
        VStack(spacing: 26) {
            Spacer()
            ZStack {
                Circle().fill(Color.card).frame(width: 112, height: 112)
                Circle().stroke(Color.fill2, lineWidth: 4).frame(width: 112, height: 112)
                Circle().trim(from: 0, to: 0.25)
                    .stroke(spec.skill.color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 112, height: 112)
                    .rotationEffect(.degrees(bounce ? 360 : 0))
                    .animation(.linear(duration: 1.1).repeatForever(autoreverses: false), value: bounce)
                Image(systemName: spec.skill.icon)
                    .font(.system(size: 40, weight: .semibold))
                    .foregroundStyle(spec.skill.color)
            }
            .accessibilityHidden(true)
            Text(spec.title).font(.title2.bold()).multilineTextAlignment(.center)
            Text(T("\(flag) Dersin sana özel hazırlanıyor…", "\(flag) Preparing your personal lesson…")).foregroundStyle(.secondary)
            TimedProgressBar(estimate: 14)
            Spacer()
            Text(tips[tip]).font(.subheadline).multilineTextAlignment(.leading).foregroundStyle(.secondary)
                .card()
                .id(tip)
                .transition(.opacity)
        }
        .padding(16)
        .onAppear { bounce = true; tip = Int.random(in: 0..<tips.count) }
    }
}

// MARK: - Bitiş

struct LessonFinishedView: View {
    let reward: LessonReward
    let goal: LearningGoal
    var onDone: () -> Void
    @State private var appear = false

    var body: some View {
        ZStack {
            VStack(spacing: 16) {
                Spacer()
                ZStack {
                    RingView(progress: appear ? reward.accuracy : 0, lineWidth: 14, color: .success)
                    Image(systemName: reward.goalJustMet ? "flame.fill" : "checkmark")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Color.success)
                }
                .frame(width: 132, height: 132)
                .accessibilityHidden(true)
                Text(T("Ders tamamlandı", "Lesson Complete")).font(.largeTitle.weight(.bold))
                Text(MotivationLibrary.afterLesson(accuracy: reward.accuracy, goal: goal))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal)

                HStack(spacing: 8) {
                    tile(icon: "bolt.fill", color: .brand, title: "XP", value: "+\(reward.xp)")
                    tile(icon: "target", color: .success, title: T("Doğruluk", "Accuracy"), value: "%\(Int(reward.accuracy * 100))")
                    tile(icon: "clock", color: .gem, title: T("Süre", "Time"), value: "\(max(1, reward.seconds / 60)) " + T("dk", "min"))
                }
                .padding(.top, 4)

                if reward.goalJustMet {
                    banner(icon: "flame.fill", iconColor: .flame,
                           title: T("Günlük hedef tamamlandı", "Daily goal complete"),
                           detail: T("\(reward.streak) günlük seri · Kısıtlanan uygulamaların açıldı", "\(reward.streak)-day streak · Restricted apps unlocked"))
                }

                ForEach(reward.newAchievements) { a in
                    banner(icon: a.icon, iconColor: .gold, title: T("Yeni rozet: \(a.title)", "New badge: \(a.title)"), detail: a.detail, trailing: "+20 💎")
                }

                Label("+\(reward.gems)", systemImage: "diamond.fill").font(.headline).foregroundStyle(Color.gem)
                Spacer()
                Button(T("Devam", "Continue"), action: onDone).buttonStyle(PrimaryButtonStyle())
            }
            .padding(16)
            ConfettiView()
        }
        .onAppear { withAnimation(.spring(response: 0.8, dampingFraction: 1)) { appear = true } }
    }

    private func tile(icon: String, color: Color, title: String, value: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color)
            Text(value).font(.title3.weight(.bold)).monospacedDigit()
            Text(title).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func banner(icon: String, iconColor: Color, title: String, detail: String, trailing: String? = nil) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(iconColor)
                .frame(width: 36, height: 36)
                .background(Color.fill2, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let trailing { Text(trailing).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
