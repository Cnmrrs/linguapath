import SwiftUI
import Observation

@Observable
final class OnboardingDraft {
    var name = ""
    var appLanguage: AppLanguage = SharedStore.shared.appLanguage
    var target: TargetLanguage?
    var goal: LearningGoal?
    var goalDetails = ""
    var skills: Set<Skill> = []
    var level: ProficiencyLevel?
    var dailyMinutes = 10
    var reminderTime: Date = Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: Date()) ?? Date()
    var provider: AIProviderKind = .claude
    var model = AIProviderKind.claude.defaultModel
    var apiKey = KeychainHelper.load(account: AIProviderKind.claude.rawValue) ?? ""
    var plan: StudyPlan?
    var planError: String?

    func makeProfile() -> UserProfile {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        return UserProfile(
            name: name.trimmingCharacters(in: .whitespaces),
            appLanguage: appLanguage,
            target: target ?? appLanguage.learnableLanguages[0],
            goal: goal ?? .personal,
            goalDetails: goalDetails,
            skills: Skill.allCases.filter { skills.contains($0) },
            level: level ?? .beginner,
            dailyMinutes: dailyMinutes,
            reminderHour: comps.hour ?? 19,
            reminderMinute: comps.minute ?? 0,
            aiProvider: provider,
            aiModel: model
        )
    }
}

struct OnboardingFlow: View {
    @Environment(AppState.self) private var app
    @State private var draft = OnboardingDraft()
    @State private var step: Step = .welcome
    @State private var forward = true

    enum Step: Int, CaseIterable {
        case welcome, target, goal, skills, level, daily, ai, restriction, generating, preview
    }

    private var showsHeader: Bool { ![.welcome, .generating, .preview].contains(step) }

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader { header }
            ScrollView {
                content
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                    .id(step)
                    .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .scrollDismissesKeyboard(.interactively)
            if step != .generating { footer }
        }
        .id(draft.appLanguage)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: step)
    }

    // MARK: Başlık

    private var header: some View {
        HStack(spacing: 14) {
            Button { go(back: true) } label: {
                Image(systemName: "chevron.left").font(.title3.bold()).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.gray.opacity(0.18))
                    Capsule().fill(LinearGradient.brand)
                        .frame(width: geo.size.width * Double(step.rawValue) / Double(Step.restriction.rawValue))
                }
            }
            .frame(height: 14)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    // MARK: İçerik

    @ViewBuilder
    private var content: some View {
        switch step {
        case .welcome: WelcomeStep(draft: draft)
        case .target: TargetStep(draft: draft)
        case .goal: GoalStep(draft: draft)
        case .skills: SkillsStep(draft: draft)
        case .level: LevelStep(draft: draft)
        case .daily: DailyStep(draft: draft)
        case .ai: AIStep(draft: draft)
        case .restriction: RestrictionStep()
        case .generating: GeneratingStep(draft: draft) { go(back: false) }
        case .preview: PlanPreviewStep(draft: draft)
        }
    }

    // MARK: Alt buton

    private var canContinue: Bool {
        switch step {
        case .target: return draft.target != nil
        case .goal: return draft.goal != nil
        case .skills: return !draft.skills.isEmpty
        case .level: return draft.level != nil
        default: return true
        }
    }

    private var footerTitle: String {
        switch step {
        case .welcome: return T("Başlayalım", "Let's start")
        case .ai: return draft.apiKey.isEmpty ? T("Şimdilik atla", "Skip for now") : T("Devam", "Continue")
        case .restriction: return T("Planımı oluştur ✨", "Create my plan ✨")
        case .preview: return T("Hadi başlayalım! 🚀", "Let's go! 🚀")
        default: return T("Devam", "Continue")
        }
    }

    private var footer: some View {
        Button(footerTitle) {
            if step == .preview, let plan = draft.plan {
                app.finishOnboarding(profile: draft.makeProfile(), plan: plan)
            } else {
                go(back: false)
            }
        }
        .buttonStyle(ChunkyButtonStyle(color: step == .preview ? .success : .brand))
        .disabled(!canContinue)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .padding(.top, 8)
    }

    private func go(back: Bool) {
        if step == .ai && !back { KeychainHelper.save(draft.apiKey, account: draft.provider.rawValue) }
        if step == .restriction && !back { Task { _ = await NotificationService.requestAuthorization() } }
        forward = !back
        let next = step.rawValue + (back ? -1 : 1)
        if let s = Step(rawValue: next) { step = s }
    }
}

// MARK: - Adımlar

private struct StepTitle: View {
    var emoji: String
    var title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(emoji).font(.system(size: 44))
            Text(title).font(.title.weight(.heavy))
            if let subtitle { Text(subtitle).font(.callout).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 8)
    }
}

private struct WelcomeStep: View {
    @Bindable var draft: OnboardingDraft

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                Circle().fill(LinearGradient.brand).frame(width: 150, height: 150).blur(radius: 30).opacity(0.5)
                Text("🦉🌍").font(.system(size: 72))
            }
            .padding(.top, 40)

            VStack(spacing: 8) {
                Text("LinguaPath").font(.system(size: 40, weight: .black, design: .rounded))
                    .foregroundStyle(LinearGradient.brand)
                Text(T("Amacına göre şekillenen, yapay zekâ destekli kişisel dil koçun.",
                       "Your AI-powered personal language coach, shaped around your goal."))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(T("Uygulama dili", "App language")).font(.caption.bold()).foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    ForEach(AppLanguage.allCases) { lang in
                        SelectableCard(selected: draft.appLanguage == lang) {
                            SharedStore.shared.appLanguage = lang
                            draft.appLanguage = lang
                            if let t = draft.target, !lang.learnableLanguages.contains(t) { draft.target = nil }
                        } content: {
                            HStack {
                                Text(lang.flag).font(.title)
                                Text(lang.nativeName).font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }

                Text(T("Sana nasıl hitap edelim? (isteğe bağlı)", "What should we call you? (optional)"))
                    .font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 8)
                TextField(T("Adın", "Your name"), text: $draft.name)
                    .padding(14)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

private struct TargetStep: View {
    @Bindable var draft: OnboardingDraft

    var body: some View {
        VStack(spacing: 12) {
            StepTitle(emoji: "🗺️", title: T("Hangi dili öğrenmek istiyorsun?", "Which language do you want to learn?"))
            ForEach(draft.appLanguage.learnableLanguages) { lang in
                SelectableCard(selected: draft.target == lang) { draft.target = lang } content: {
                    HStack(spacing: 14) {
                        Text(lang.flag).font(.system(size: 40))
                        VStack(alignment: .leading) {
                            Text(lang.localizedName).font(.title3.bold())
                            Text("\(lang.nativeName) · \(lang.hello)").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if draft.target == lang { Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Color.brand) }
                    }
                }
            }
        }
    }
}

private struct GoalStep: View {
    @Bindable var draft: OnboardingDraft
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StepTitle(emoji: "🎯", title: T("Neden \(draft.target?.localizedName ?? "") öğrenmek istiyorsun?", "Why do you want to learn \(draft.target?.localizedName ?? "")?"),
                      subtitle: T("Programını tamamen buna göre hazırlayacağız.", "We'll build your whole program around this."))
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(LearningGoal.allCases) { goal in
                    SelectableCard(selected: draft.goal == goal) { draft.goal = goal } content: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: goal.icon).font(.title2).foregroundStyle(Color.brand)
                            Text(goal.title).font(.subheadline.bold()).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text(goal.subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                    }
                }
            }
            if draft.goal != nil {
                Text(T("Biraz daha anlatır mısın? (isteğe bağlı)", "Tell us a bit more (optional)")).font(.caption.bold()).foregroundStyle(.secondary).padding(.top, 8)
                TextField(T("Ör. Haziran'da Roma'ya gidiyorum, restoranlarda rahat konuşmak istiyorum", "e.g. Going to Rome in June, want to chat easily in restaurants"),
                          text: $draft.goalDetails, axis: .vertical)
                    .lineLimit(2...4)
                    .padding(14)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

private struct SkillsStep: View {
    @Bindable var draft: OnboardingDraft

    var body: some View {
        VStack(spacing: 12) {
            StepTitle(emoji: "🧩", title: T("Neleri geliştirmek istersin?", "What do you want to improve?"),
                      subtitle: T("Birden fazla seçebilirsin.", "You can pick more than one."))
            ForEach(Skill.allCases) { skill in
                let selected = draft.skills.contains(skill)
                SelectableCard(selected: selected, color: skill.color) {
                    if selected { draft.skills.remove(skill) } else { draft.skills.insert(skill) }
                } content: {
                    HStack(spacing: 14) {
                        Image(systemName: skill.icon)
                            .font(.title2).foregroundStyle(.white)
                            .frame(width: 48, height: 48)
                            .background(skill.color, in: RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading) {
                            Text(skill.title).font(.headline)
                            Text(skill.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                            .font(.title2).foregroundStyle(selected ? skill.color : .secondary)
                    }
                }
            }
            Button(T("Hepsini seç", "Select all")) { draft.skills = Set(Skill.allCases) }
                .font(.subheadline.bold())
                .padding(.top, 4)
        }
    }
}

private struct LevelStep: View {
    @Bindable var draft: OnboardingDraft

    var body: some View {
        VStack(spacing: 10) {
            StepTitle(emoji: "📶", title: T("\(draft.target?.localizedName ?? "") seviyen ne?", "What's your \(draft.target?.localizedName ?? "") level?"))
            ForEach(ProficiencyLevel.allCases) { level in
                SelectableCard(selected: draft.level == level) { draft.level = level } content: {
                    HStack {
                        Text(level.cefr).font(.headline.monospaced()).foregroundStyle(Color.brand).frame(width: 40)
                        Text(level.title).font(.body.weight(.medium))
                        Spacer()
                    }
                }
            }
        }
    }
}

private struct DailyStep: View {
    @Bindable var draft: OnboardingDraft
    private let options: [(Int, String, String)] = [
        (5, "🌱", "Rahat"), (10, "🙂", "Normal"), (15, "💪", "Ciddi"), (20, "🔥", "Yoğun"), (30, "🚀", "Çılgın")
    ]
    private let optionsEN = ["Casual", "Regular", "Serious", "Intense", "Insane"]

    var body: some View {
        VStack(spacing: 10) {
            StepTitle(emoji: "⏱️", title: T("Günlük hedefin ne olsun?", "What's your daily goal?"),
                      subtitle: T("Her gün en az bir ders + bu kadar dakika = seri devam eder.", "At least one lesson + this many minutes a day keeps your streak alive."))
            ForEach(Array(options.enumerated()), id: \.offset) { index, item in
                SelectableCard(selected: draft.dailyMinutes == item.0) { draft.dailyMinutes = item.0 } content: {
                    HStack {
                        Text(item.1).font(.title2)
                        Text(T(item.2, optionsEN[index])).font(.headline)
                        Spacer()
                        Text(T("\(item.0) dk / gün", "\(item.0) min / day")).foregroundStyle(.secondary)
                    }
                }
            }
            DatePicker(T("Günlük hatırlatıcı", "Daily reminder"), selection: $draft.reminderTime, displayedComponents: .hourAndMinute)
                .font(.headline)
                .card()
                .padding(.top, 8)
        }
    }
}

private struct AIStep: View {
    @Bindable var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StepTitle(emoji: "🤖", title: T("Yapay zekânı bağla", "Connect your AI"),
                      subtitle: T("Dersler, plan, sohbet partneri ve yazma/konuşma geri bildirimi kendi API anahtarınla çalışır.",
                                  "Lessons, your plan, the conversation partner and feedback run on your own API key."))
            AIConfigForm(provider: $draft.provider, model: $draft.model, apiKey: $draft.apiKey)
        }
    }
}

private struct RestrictionStep: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StepTitle(emoji: "🔒", title: T("Kendine bir söz ver", "Make yourself a promise"),
                      subtitle: T("İstersen dersini yapmadığın günlerde dikkatini dağıtan uygulamaları kilitleyelim. Bunu daha sonra Ayarlar'dan da açabilirsin.",
                                  "Optionally, we can lock distracting apps on days you skip your lesson. You can also set this later in Settings."))
            RestrictionConfigView()
        }
    }
}

private struct GeneratingStep: View {
    var draft: OnboardingDraft
    var onDone: () -> Void
    @State private var tipIndex = 0
    @State private var rotate = false

    private var tips: [String] {
        [
            T("Amacını analiz ediyorum…", "Analyzing your goal…"),
            T("Seviyene uygun konuları seçiyorum…", "Picking topics for your level…"),
            T("Becerilerine göre dersleri dağıtıyorum…", "Distributing lessons across your skills…"),
            T("Gerçek hayattan senaryolar ekliyorum…", "Adding real-life scenarios…"),
            T("Son rötuşlar…", "Final touches…")
        ]
    }

    var body: some View {
        VStack(spacing: 28) {
            Spacer(minLength: 80)
            ZStack {
                Circle().stroke(LinearGradient.brand, style: StrokeStyle(lineWidth: 8, lineCap: .round, dash: [20, 14]))
                    .frame(width: 140, height: 140)
                    .rotationEffect(.degrees(rotate ? 360 : 0))
                    .animation(.linear(duration: 3).repeatForever(autoreverses: false), value: rotate)
                Text(draft.target?.flag ?? "🌍").font(.system(size: 64))
            }
            Text(T("Kişisel planın hazırlanıyor", "Building your personal plan")).font(.title2.bold())
            Text(tips[tipIndex]).foregroundStyle(.secondary).id(tipIndex).transition(.opacity)
        }
        .frame(maxWidth: .infinity)
        .onAppear { rotate = true }
        .task {
            let ticker = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.2))
                    withAnimation { tipIndex = min(tipIndex + 1, tips.count - 1) }
                }
            }
            let profile = draft.makeProfile()
            do {
                draft.plan = try await AIService.shared.generatePlan(for: profile)
                draft.planError = nil
            } catch {
                draft.plan = PlanFactory.fallbackPlan(for: profile)
                draft.planError = error.localizedDescription
            }
            ticker.cancel()
            onDone()
        }
    }
}

private struct PlanPreviewStep: View {
    var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let plan = draft.plan {
                Text("🎉").font(.system(size: 50))
                Text(plan.title).font(.title.weight(.heavy))
                Text(plan.summary).foregroundStyle(.secondary)

                if let error = draft.planError {
                    Label(T("Yapay zekâya ulaşılamadı, temel plan oluşturuldu: \(error)", "Couldn't reach the AI, created a basic plan: \(error)"),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                        .card()
                }

                if !plan.weeklyFocus.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(T("İlk haftalarda neler yapabileceksin", "What you'll be able to do soon")).font(.headline)
                        ForEach(plan.weeklyFocus, id: \.self) { item in
                            Label(item, systemImage: "checkmark.seal.fill").font(.subheadline)
                                .foregroundStyle(.primary)
                        }
                    }
                    .card()
                }

                ForEach(Array(plan.units.enumerated()), id: \.element.id) { index, unit in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(T("ÜNİTE \(index + 1)", "UNIT \(index + 1)")).font(.caption.weight(.heavy)).foregroundStyle(Color.brand)
                        Text(unit.title).font(.headline)
                        if !unit.description.isEmpty { Text(unit.description).font(.caption).foregroundStyle(.secondary) }
                        ForEach(unit.lessons) { lesson in
                            HStack(spacing: 8) {
                                Image(systemName: lesson.skill.icon).foregroundStyle(lesson.skill.color).frame(width: 20)
                                Text(lesson.title).font(.subheadline)
                                Spacer()
                                Text("\(lesson.estimatedMinutes)'").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .card()
                }
            }
        }
    }
}
