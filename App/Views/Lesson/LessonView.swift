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
        .task { if vm.content == nil { await vm.load(app: app) } }
        .interactiveDismissDisabled()
    }

    // MARK: Hata

    private func failedView(_ message: String) -> some View {
        VStack(spacing: 18) {
            Spacer()
            Text("😵‍💫").font(.system(size: 64))
            Text(T("Ders hazırlanamadı", "Couldn't prepare the lesson")).font(.title2.bold())
            Text(message).multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal)
            Spacer()
            Button(T("Tekrar dene", "Try again")) { Task { await vm.load(app: app) } }
                .buttonStyle(ChunkyButtonStyle())
            Button(T("Kapat", "Close")) { dismiss() }.padding(.bottom)
        }
        .padding()
    }

    // MARK: Giriş

    private var introView: some View {
        VStack(spacing: 0) {
            HStack {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.title3.bold()).foregroundStyle(.secondary) }
                Spacer()
            }
            .padding()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Label(vm.spec.skill.title, systemImage: vm.spec.skill.icon)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(vm.spec.skill.color, in: Capsule())
                    Text(vm.spec.title).font(.largeTitle.weight(.heavy))
                    if let intro = vm.content?.intro, !intro.isEmpty {
                        Text(intro).font(.body).foregroundStyle(.secondary)
                    }
                    if let vocab = vm.content?.vocabulary, !vocab.isEmpty {
                        Text(T("Bu dersin kelimeleri", "Words in this lesson")).font(.headline).padding(.top, 6)
                        ForEach(vocab, id: \.self) { item in
                            HStack(spacing: 12) {
                                SpeakButton(text: item.word, language: target, size: 16)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.word).font(.headline)
                                    Text(item.meaning).font(.subheadline).foregroundStyle(.secondary)
                                    if let ex = item.example, !ex.isEmpty {
                                        Text(ex).font(.caption).italic().foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .card(padding: 12)
                        }
                    }
                    Label(T("\(vm.exercises.count) alıştırma · ~\(vm.spec.estimatedMinutes) dk", "\(vm.exercises.count) exercises · ~\(vm.spec.estimatedMinutes) min"), systemImage: "list.bullet.rectangle")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
            }

            Button(T("Başla", "Start")) { vm.begin(app: app) }
                .buttonStyle(ChunkyButtonStyle(color: vm.spec.skill.color))
                .padding(20)
        }
    }

    // MARK: Egzersizler

    private var exerciseView: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Button { confirmQuit = true } label: {
                    Image(systemName: "xmark").font(.title3.bold()).foregroundStyle(.secondary)
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.gray.opacity(0.18))
                        Capsule().fill(Color.success)
                            .frame(width: max(14, geo.size.width * vm.progressFraction))
                            .animation(.spring(response: 0.5), value: vm.progressFraction)
                    }
                }
                .frame(height: 16)
                if vm.combo >= 2 {
                    Label("\(vm.combo)", systemImage: "flame.fill")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Color.flame)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .padding()
            .animation(.spring, value: vm.combo)

            ScrollView {
                if let ex = vm.current {
                    ExerciseContainer(exercise: ex, target: target, response: $vm.response, locked: vm.checkState != .idle)
                        .id(ex.id)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 20)
                        .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .leading)).combined(with: .opacity))
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .animation(.easeInOut(duration: 0.3), value: vm.index)

            bottomPanel
        }
        .confirmationDialog(T("Dersten çıkmak istiyor musun? İlerlemen kaydedilmeyecek.", "Quit the lesson? Your progress won't be saved."),
                            isPresented: $confirmQuit, titleVisibility: .visible) {
            Button(T("Çık", "Quit"), role: .destructive) {
                vm.abandon()
                dismiss()
            }
            Button(T("Devam et", "Keep learning"), role: .cancel) {}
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
                    Text(vm.current?.type == .grammarTip ? T("Anladım", "Got it") : T("Kontrol et", "Check"))
                }
            }
            .buttonStyle(ChunkyButtonStyle(color: .success))
            .disabled(!vm.canCheck || vm.checkState == .checking)
            .padding(20)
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

    private var color: Color { result.correct ? .success : .danger }

    private var title: String {
        if result.correct {
            return [T("Harika!", "Awesome!"), T("Mükemmel!", "Perfect!"), T("Süpersin!", "Great job!"), T("Aynen böyle!", "Nailed it!")].randomElement()!
        }
        return T("Neredeyse!", "Not quite!")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: result.correct ? "checkmark.circle.fill" : "xmark.circle.fill").font(.title)
                Text(title).font(.title2.weight(.heavy))
                Spacer()
                if let score = result.score { Text("\(score)/100").font(.headline.monospacedDigit()) }
            }
            .foregroundStyle(color)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if let answer = result.correctAnswer, !answer.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(T("Doğru cevap:", "Correct answer:")).font(.caption.bold()).foregroundStyle(color)
                            HStack(alignment: .top) {
                                Text(answer).font(.body.weight(.semibold))
                                Spacer()
                                SpeakButton(text: answer, language: target, size: 12)
                            }
                        }
                    }
                    if let corrected = result.corrected, !corrected.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(T("Düzeltilmiş hali:", "Corrected version:")).font(.caption.bold()).foregroundStyle(color)
                            Text(corrected).font(.body)
                        }
                    }
                    if let feedback = result.feedback, !feedback.isEmpty {
                        Text(feedback).font(.subheadline).foregroundStyle(Color.primary.opacity(0.8))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 220)
            .fixedSize(horizontal: false, vertical: true)

            Button(T("Devam", "Continue"), action: onContinue)
                .buttonStyle(ChunkyButtonStyle(color: color))
        }
        .padding(20)
        .background(color.opacity(0.13))
        .background(Color(.systemBackground))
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
                Circle().fill(spec.skill.color.opacity(0.15)).frame(width: 150, height: 150)
                Image(systemName: spec.skill.icon)
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(spec.skill.color)
                    .offset(y: bounce ? -10 : 10)
                    .animation(.easeInOut(duration: 0.7).repeatForever(), value: bounce)
            }
            Text(spec.title).font(.title2.bold()).multilineTextAlignment(.center)
            HStack(spacing: 8) {
                ProgressView()
                Text(T("\(flag) Dersin sana özel hazırlanıyor…", "\(flag) Preparing your personal lesson…")).foregroundStyle(.secondary)
            }
            Spacer()
            Text(tips[tip]).font(.callout).multilineTextAlignment(.center).foregroundStyle(.secondary)
                .card()
                .id(tip)
                .transition(.opacity)
        }
        .padding(24)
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
            VStack(spacing: 22) {
                Spacer()
                Text(reward.goalJustMet ? "🔥" : "🎉").font(.system(size: 90)).scaleEffect(appear ? 1 : 0.3)
                Text(T("Ders tamamlandı!", "Lesson complete!")).font(.largeTitle.weight(.black)).foregroundStyle(LinearGradient.brand)
                Text(MotivationLibrary.afterLesson(accuracy: reward.accuracy, goal: goal))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal)

                HStack(spacing: 12) {
                    tile(icon: "bolt.fill", color: .gold, title: T("XP", "XP"), value: "+\(reward.xp)")
                    tile(icon: "target", color: .success, title: T("Doğruluk", "Accuracy"), value: "%\(Int(reward.accuracy * 100))")
                    tile(icon: "clock.fill", color: .gem, title: T("Süre", "Time"), value: "\(max(1, reward.seconds / 60)) " + T("dk", "min"))
                }

                if reward.goalJustMet {
                    VStack(spacing: 4) {
                        Text(T("Günlük hedef tamamlandı!", "Daily goal complete!")).font(.headline)
                        Text(T("🔥 \(reward.streak) günlük seri · Kısıtlanan uygulamaların açıldı", "🔥 \(reward.streak)-day streak · Restricted apps unlocked"))
                            .font(.subheadline)
                    }
                    .foregroundStyle(.white)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(LinearGradient(colors: [.gold, .flame], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 18))
                }

                ForEach(reward.newAchievements) { a in
                    HStack {
                        Image(systemName: a.icon).font(.title2).foregroundStyle(Color.gold)
                        VStack(alignment: .leading) {
                            Text(T("Yeni rozet: \(a.title)", "New badge: \(a.title)")).font(.headline)
                            Text(a.detail).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("+20 💎").font(.caption.bold())
                    }
                    .card(padding: 12)
                }

                Label("+\(reward.gems) 💎", systemImage: "diamond.fill").font(.headline).foregroundStyle(Color.gem)
                Spacer()
                Button(T("Devam", "Continue"), action: onDone).buttonStyle(ChunkyButtonStyle(color: .success))
            }
            .padding(24)
            ConfettiView()
        }
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.5)) { appear = true } }
    }

    private func tile(icon: String, color: Color, title: String, value: String) -> some View {
        VStack(spacing: 6) {
            Text(title.uppercased()).font(.caption2.weight(.heavy)).foregroundStyle(.white)
            HStack(spacing: 4) {
                Image(systemName: icon)
                Text(value).monospacedDigit()
            }
            .font(.headline.weight(.heavy))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12))
        }
        .padding(3)
        .background(color, in: RoundedRectangle(cornerRadius: 15))
    }
}
