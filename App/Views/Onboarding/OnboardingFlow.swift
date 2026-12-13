import SwiftUI
import Observation

@Observable
final class OnboardingDraft {
    var name = ""
    var appLanguage: AppLanguage = SharedStore.shared.appLanguage
    /// Seçilen diller (sırayla); ilki aktif dil olur
    var targets: [TargetLanguage] = []
    var levels: [TargetLanguage: ProficiencyLevel] = [:]
    var target: TargetLanguage? { targets.first }
    var goal: LearningGoal?
    var goalDetails = ""
    var skills: Set<Skill> = []
    var dailyMinutes = 10
    var reminderTime: Date = Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: Date()) ?? Date()
    var provider: AIProviderKind = .claude
    var model = AIProviderKind.claude.defaultModel
    var apiKey = KeychainHelper.load(account: AIProviderKind.claude.rawValue) ?? ""
    var plan: StudyPlan?
    var planError: String?

    func makeProfile() -> UserProfile {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        let codes = targets.isEmpty ? [appLanguage.learnableLanguages[0]] : targets
        let langs = codes.map { LanguageEntry(code: $0, level: levels[$0] ?? .beginner) }
        return UserProfile(
            name: name.trimmingCharacters(in: .whitespaces),
            appLanguage: appLanguage,
            target: codes[0],
            goal: goal ?? .personal,
            goalDetails: goalDetails,
            skills: Skill.allCases.filter { skills.contains($0) },
            level: langs[0].level,
            dailyMinutes: dailyMinutes,
            reminderHour: comps.hour ?? 19,
            reminderMinute: comps.minute ?? 0,
            aiProvider: provider,
            aiModel: model,
            languages: langs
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
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 24)
                    .id(step)
                    .transition(.asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                                            removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .scrollDismissesKeyboard(.interactively)
            .floatingBottomBar { if step != .generating { footer } }
        }
        .background(Color.groupedBackground.ignoresSafeArea())
        .id(draft.appLanguage)
        .animation(.spring(response: 0.4, dampingFraction: 1), value: step)
    }

    // MARK: Başlık

    private var header: some View {
        HStack(spacing: 12) {
            Button { go(back: true) } label: { GlassCircleIcon(systemName: "chevron.left") }
            .accessibilityLabel(T("Geri", "Back"))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemFill))
                    Capsule().fill(Color.brand)
                        .frame(width: geo.size.width * Double(step.rawValue) / Double(Step.restriction.rawValue))
                }
            }
            .frame(height: 4)
            Text("\(min(step.rawValue, Step.restriction.rawValue))/\(Step.restriction.rawValue)")
                .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                .frame(minWidth: 32, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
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
        case .target: return !draft.targets.isEmpty
        case .goal: return draft.goal != nil
        case .skills: return !draft.skills.isEmpty
        case .level: return draft.targets.allSatisfy { draft.levels[$0] != nil }
        default: return true
        }
    }

    private var footerTitle: String {
        switch step {
        case .welcome: return T("Başlayalım", "Let's Start")
        case .ai: return draft.apiKey.isEmpty ? T("Şimdilik atla", "Skip for now") : T("Devam", "Continue")
        case .restriction: return T("Planımı oluştur", "Create My Plan")
        case .preview: return T("Hadi başlayalım", "Let's Go")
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
        .buttonStyle(GlassProminentButtonStyle())
        .disabled(!canContinue)
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func go(back: Bool) {
        if step == .ai && !back { app.storeAPIKey(draft.apiKey, provider: draft.provider) }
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
            Text(title).font(.largeTitle.weight(.bold))
            if let subtitle { Text(subtitle).font(.body).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 8)
    }
}

private struct WelcomeStep: View {
    @Bindable var draft: OnboardingDraft
    @State private var showAuth = false

    var body: some View {
        VStack(spacing: 24) {
            AppGlyph(size: 88)
                .padding(.top, 24)

            VStack(spacing: 8) {
                Text(T("Hoş geldin", "Welcome")).font(.largeTitle.weight(.bold))
                Text(T("Birkaç soruyla sana özel bir öğrenme planı hazırlayalım.",
                       "A few questions and we'll build a learning plan just for you."))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(T("Uygulama dili", "App language")).eyebrow().padding(.leading, 16)
                HStack(spacing: 12) {
                    ForEach(AppLanguage.allCases) { lang in
                        SelectableCard(selected: draft.appLanguage == lang) {
                            SharedStore.shared.appLanguage = lang
                            draft.appLanguage = lang
                            draft.targets.removeAll { !lang.learnableLanguages.contains($0) }
                        } content: {
                            HStack {
                                Text(lang.flag).font(.title)
                                Text(lang.nativeName).font(.headline)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }

                Text(T("Sana nasıl hitap edelim?", "What should we call you?"))
                    .eyebrow().padding(.leading, 16).padding(.top, 12)
                TextField(T("Adın (isteğe bağlı)", "Your name (optional)"), text: $draft.name)
                    .textContentType(.givenName)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 50)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))

                Button(T("Hesabım var, giriş yap", "I Have an Account")) { showAuth = true }
                    .font(.body)
                    .tint(Color.brand)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.top, 8)
            }
        }
        .sheet(isPresented: $showAuth) { AuthSheet() }
    }
}

private struct TargetStep: View {
    @Bindable var draft: OnboardingDraft

    var body: some View {
        VStack(spacing: 8) {
            StepTitle(emoji: "🗺️", title: T("Hangi dilleri öğrenmek istiyorsun?", "Which languages do you want to learn?"),
                      subtitle: T("Birden fazla seçebilirsin. İlk seçtiğinle başlarsın; diğerlerine istediğin an geçersin.", "Pick one or more. You start with the first; switch to the others anytime."))
            ForEach(draft.appLanguage.learnableLanguages) { lang in
                let index = draft.targets.firstIndex(of: lang)
                SelectableCard(selected: index != nil) {
                    if let index { draft.targets.remove(at: index) } else { draft.targets.append(lang) }
                } content: {
                    HStack(spacing: 14) {
                        Text(lang.flag).font(.system(size: 28))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lang.localizedName).font(.body.weight(.medium))
                            Text(lang.usesCyrillic ? "\(lang.nativeName) · \(lang.hello) · \(T("Latin harfleriyle de gösterilir", "also shown in Latin letters"))" : "\(lang.nativeName) · \(lang.hello)")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let index, draft.targets.count > 1 {
                            Text("\(index + 1)").font(.footnote.weight(.bold)).foregroundStyle(.white)
                                .frame(width: 24, height: 24).background(Color.accentFill, in: Circle())
                        } else {
                            Image(systemName: index != nil ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(index != nil ? Color.accentFill : Color(.tertiaryLabel))
                        }
                    }
                }
                .accessibilityAddTraits(index != nil ? .isSelected : [])
            }
        }
    }
}

private struct GoalStep: View {
    @Bindable var draft: OnboardingDraft
    private var names: String { draft.targets.map(\.localizedName).joined(separator: ", ") }
    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StepTitle(emoji: "🎯", title: T("Neden \(names) öğrenmek istiyorsun?", "Why do you want to learn \(names)?"),
                      subtitle: T("Programını tamamen buna göre hazırlayacağız.", "We'll build your whole program around this."))
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(LearningGoal.allCases) { goal in
                    SelectableCard(selected: draft.goal == goal) { draft.goal = goal } content: {
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: goal.icon).font(.body.weight(.semibold))
                                .foregroundStyle(draft.goal == goal ? .white : Color.brand)
                                .frame(width: 36, height: 36)
                                .background(draft.goal == goal ? Color.accentFill : Color.accentSoft, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                                .padding(.bottom, 4)
                            Text(goal.title).font(.subheadline.weight(.semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                            Text(goal.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, minHeight: 100, alignment: .topLeading)
                    }
                }
            }
            if draft.goal != nil {
                Text(T("Biraz daha anlatır mısın? (isteğe bağlı)", "Tell us a bit more (optional)")).eyebrow().padding(.leading, 16).padding(.top, 12)
                TextField(T("Ör. Haziran'da Roma'ya gidiyorum, restoranlarda rahat konuşmak istiyorum", "e.g. Going to Rome in June, want to chat easily in restaurants"),
                          text: $draft.goalDetails, axis: .vertical)
                    .lineLimit(2...4)
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            }
        }
    }
}

private struct SkillsStep: View {
    @Bindable var draft: OnboardingDraft

    var body: some View {
        VStack(spacing: 8) {
            StepTitle(emoji: "🧩", title: T("Neleri geliştirmek istersin?", "What do you want to improve?"),
                      subtitle: T("Birden fazla seçebilirsin.", "You can pick more than one."))
            ForEach(Skill.allCases) { skill in
                let selected = draft.skills.contains(skill)
                SelectableCard(selected: selected) {
                    if selected { draft.skills.remove(skill) } else { draft.skills.insert(skill) }
                } content: {
                    HStack(spacing: 14) {
                        SkillBadge(skill: skill, size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(skill.title).font(.body.weight(.medium))
                            Text(skill.subtitle).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: selected ? "checkmark.square.fill" : "square")
                            .font(.title3).foregroundStyle(selected ? Color.accentFill : Color(.tertiaryLabel))
                    }
                }
            }
            Button(T("Hepsini seç", "Select All")) { draft.skills = Set(Skill.allCases) }
                .font(.body)
                .tint(Color.brand)
                .frame(minHeight: 44)
        }
    }
}

private struct LevelStep: View {
    @Bindable var draft: OnboardingDraft

    var body: some View {
        if draft.targets.count <= 1, let lang = draft.target {
            VStack(spacing: 8) {
                StepTitle(emoji: "📶", title: T("\(lang.localizedName) seviyen ne?", "What's your \(lang.localizedName) level?"))
                ForEach(ProficiencyLevel.allCases) { level in
                    SelectableCard(selected: draft.levels[lang] == level) { draft.levels[lang] = level } content: {
                        HStack {
                            Text(level.cefr).font(.subheadline.weight(.bold)).foregroundStyle(Color.brand)
                                .frame(width: 44, height: 32).background(Color.fill2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            Text(level.title).font(.body.weight(.medium))
                            Spacer()
                        }
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                StepTitle(emoji: "📶", title: T("Seviyelerin ne?", "What are your levels?"),
                          subtitle: T("Her dil için ayrı seç. A0 = hiç bilmiyorum.", "Choose one for each language. A0 = none at all."))
                ForEach(draft.targets) { lang in
                    Text("\(lang.flag) \(lang.localizedName)").eyebrow().padding(.leading, 16).padding(.top, 8)
                    Picker("\(lang.localizedName)", selection: Binding(
                        get: { draft.levels[lang] ?? .beginner },
                        set: { draft.levels[lang] = $0 })) {
                        ForEach(ProficiencyLevel.allCases) { Text($0.cefr).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onAppear { if draft.levels[lang] == nil { draft.levels[lang] = .beginner } }
                    Text((draft.levels[lang] ?? .beginner).title).font(.footnote).foregroundStyle(.secondary).padding(.leading, 16)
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
        VStack(spacing: 8) {
            StepTitle(emoji: "⏱️", title: T("Günlük hedefin ne olsun?", "What's your daily goal?"),
                      subtitle: T("Her gün en az bir ders + bu kadar dakika = seri devam eder.", "At least one lesson + this many minutes a day keeps your streak alive."))
            ForEach(Array(options.enumerated()), id: \.offset) { index, item in
                SelectableCard(selected: draft.dailyMinutes == item.0) { draft.dailyMinutes = item.0 } content: {
                    HStack {
                        Text(item.1).font(.title2)
                        Text(T(item.2, optionsEN[index])).font(.body.weight(.medium))
                        Spacer()
                        Text(T("\(item.0) dk / gün", "\(item.0) min / day")).foregroundStyle(.secondary)
                    }
                }
            }
            DatePicker(T("Günlük hatırlatıcı", "Daily reminder"), selection: $draft.reminderTime, displayedComponents: .hourAndMinute)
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
                Circle().stroke(Color.fill2, lineWidth: 4).frame(width: 112, height: 112)
                Circle().trim(from: 0, to: 0.25).stroke(Color.brand, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .frame(width: 112, height: 112)
                    .rotationEffect(.degrees(rotate ? 360 : 0))
                    .animation(.linear(duration: 1.1).repeatForever(autoreverses: false), value: rotate)
                Text(draft.target?.flag ?? "🌍").font(.system(size: 48))
            }
            Text(T("Kişisel planın hazırlanıyor", "Building your personal plan")).font(.title2.bold())
            Text(tips[tipIndex]).foregroundStyle(.secondary).id(tipIndex).transition(.opacity)
            TimedProgressBar(estimate: 12).padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .onAppear { rotate = true }
        .task {
            let ticker = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2.0))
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
                Text(plan.title).font(.largeTitle.weight(.bold))
                Text(plan.summary).foregroundStyle(.secondary)

                if let error = draft.planError {
                    Label(T("Yapay zekâya ulaşılamadı, temel plan oluşturuldu: \(error)", "Couldn't reach the AI, created a basic plan: \(error)"),
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(Color.warning)
                        .card()
                }

                if !plan.weeklyFocus.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(T("İlk haftalarda neler yapabileceksin", "What you'll be able to do soon")).font(.headline)
                        ForEach(plan.weeklyFocus, id: \.self) { item in
                            Label { Text(item) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.success) }
                                .font(.subheadline)
                        }
                    }
                    .card()
                }

                ForEach(Array(plan.units.enumerated()), id: \.element.id) { index, unit in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(T("Ünite \(index + 1)", "Unit \(index + 1)")).eyebrow()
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
