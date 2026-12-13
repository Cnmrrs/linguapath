import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var app
    @State private var screenTime = ScreenTimeManager.shared
    @State private var unlockConfirm = false

    @State private var selectedUnit: Int?
    @State private var showLanguages = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if SharedStore.shared.isLocked && !app.goalMetToday { lockedBanner }
                    goalCard
                    nextLessonSection
                    planSection
                    pathSection
                    extendButton
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 96)
            }
            .background(Color.groupedBackground)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) { startButton }
            .task {
                app.prefetchNextLesson(delay: 2)
                await app.loadDailyMotivation()
            }
            .refreshable { app.syncShared() }
        }
    }

    // MARK: Başlık (Stitch › Today: tarih, büyük başlık, dil çipi)

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)).uppercased())
                    .font(.footnote).foregroundStyle(.secondary)
                Text(T("Bugün", "Today")).font(.largeTitle.weight(.bold))
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer()
            if let p = app.profile {
                // Dil çipi: öğrenilen diller arasında geçiş menüsü
                Menu {
                    Picker(T("Aktif dil", "Active language"), selection: Binding(
                        get: { p.target },
                        set: { code in Task { await app.switchLanguage(to: code) } })) {
                        ForEach(p.languages) { l in
                            Text("\(l.code.flag) \(l.code.localizedName) · \(l.level.cefr)").tag(l.code)
                        }
                    }
                    Divider()
                    Button { showLanguages = true } label: {
                        Label(T("Dil ekle veya düzenle", "Add or Edit Languages"), systemImage: "plus")
                    }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(p.target.flag) \(p.target.rawValue.uppercased())").font(.subheadline.weight(.semibold))
                        Text(p.level.cefr).font(.footnote).foregroundStyle(.secondary)
                        if p.languages.count > 1 {
                            Image(systemName: "chevron.down").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14).frame(height: 44)
                    .liquidGlass(Capsule())
                }
                .accessibilityLabel(T("Dil: \(p.target.localizedName), \(p.level.cefr)", "Language: \(p.target.localizedName), \(p.level.cefr)"))
                .accessibilityHint(T("Diller arasında geçiş yap", "Switch between languages"))
            }
        }
        .padding(.top, 8)
        .sheet(isPresented: $showLanguages) {
            NavigationStack {
                LanguagesView()
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button(T("Bitti", "Done")) { showLanguages = false } } }
            }
        }
    }

    // MARK: Günlük hedef kartı — imza öğesi

    private var goalCard: some View {
        VStack(spacing: 16) {
            HStack {
                Text(T("Günlük Hedef", "Daily Goal")).font(.headline)
                Spacer()
                Text(T("\(app.minutesToday) / \(app.dailyGoalMinutes) dk", "\(app.minutesToday) of \(app.dailyGoalMinutes) min"))
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            TodayRingView(log: app.today, progress: app.dailyProgress, streak: app.currentStreak)
            HStack {
                ForEach(Skill.allCases) { s in
                    VStack(spacing: 4) {
                        Circle().fill(s.color).frame(width: 10, height: 10)
                        Text(s.shortTitle).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
        .card()
    }

    // MARK: Sıradaki ders

    @ViewBuilder
    private var nextLessonSection: some View {
        if app.plan == nil && app.isRegeneratingPlan, let p = app.profile {
            VStack(spacing: 10) {
                Text(T("\(p.target.localizedName) planın hazırlanıyor…", "Building your \(p.target.localizedName) plan…")).font(.headline)
                Text(T("Seviyene göre, en baştan öğreterek ilerleyen bir plan.", "A plan matched to your level that teaches from the ground up."))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                TimedProgressBar(estimate: 12)
            }
            .frame(maxWidth: .infinity)
            .card(padding: 24)
        } else if let next = app.nextLesson {
            VStack(alignment: .leading, spacing: 8) {
                Text(T("Sıradaki Ders", "Next Lesson")).font(.headline).padding(.horizontal, 4)
                Button { app.activeLesson = next } label: {
                    HStack(spacing: 12) {
                        SkillBadge(skill: next.skill, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.title).font(.headline).multilineTextAlignment(.leading)
                            Text("\(next.skill.title) · \(next.estimatedMinutes) " + T("dk", "min"))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
                }
                .buttonStyle(PressableStyle())
                .accessibilityHint(T("Dersi başlatır", "Starts the lesson"))
            }
        }
    }

    // MARK: Günlük plan ve yol haritası

    private var currentUnit: Int {
        app.plan?.units.firstIndex { $0.lessons.contains { !$0.completed } } ?? 0
    }

    @ViewBuilder
    private var planSection: some View {
        if let plan = app.plan, !plan.units.isEmpty {
            let index = min(selectedUnit ?? currentUnit, plan.units.count - 1)
            let unit = plan.units[index]
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(index == currentUnit ? T("Günlük Plan", "Daily Plan") : unit.title).font(.headline)
                    Spacer()
                    Text("\(unit.lessons.filter(\.completed).count)/\(unit.lessons.count)")
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                .padding(.horizontal, 4)
                VStack(spacing: 0) {
                    ForEach(Array(unit.lessons.enumerated()), id: \.element.id) { i, lesson in
                        if i > 0 { Divider().padding(.leading, 16) }
                        LessonRow(lesson: lesson)
                    }
                }
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            }
        }
    }

    @ViewBuilder
    private var pathSection: some View {
        if let plan = app.plan, plan.units.count > 1 {
            let sel = selectedUnit ?? currentUnit
            VStack(alignment: .leading, spacing: 8) {
                Text(T("Yol Haritası", "Your Path")).font(.headline).padding(.horizontal, 4)
                VStack(spacing: 0) {
                    ForEach(Array(plan.units.enumerated()), id: \.element.id) { i, unit in
                        if i > 0 { Divider().padding(.leading, 16) }
                        let done = unit.lessons.filter(\.completed).count
                        Button { withAnimation(.spring(response: 0.35, dampingFraction: 1)) { selectedUnit = i } } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RingView(progress: Double(done) / Double(max(1, unit.lessons.count)), lineWidth: 4)
                                    Text("\(i + 1)").font(.footnote.weight(.bold))
                                }
                                .frame(width: 36, height: 36)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(unit.title).font(.headline).foregroundStyle(i == sel ? Color.brand : Color.primary)
                                        .multilineTextAlignment(.leading)
                                    Text(T("Ünite \(i + 1) · \(done)/\(unit.lessons.count)", "Unit \(i + 1) · \(done)/\(unit.lessons.count)"))
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 8)
                                if i == sel { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.brand) }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 56)
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityAddTraits(i == sel ? .isSelected : [])
                    }
                }
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            }
        }
    }

    // MARK: Yüzen ana eylem (tonlu cam kapsül, sekme çubuğunun üstünde)

    @ViewBuilder
    private var startButton: some View {
        if let next = app.nextLesson {
            Button { app.activeLesson = next } label: {
                Label(T("Derse Başla", "Start Lesson"), systemImage: "play.fill")
            }
            .buttonStyle(GlassProminentButtonStyle(fullWidth: false))
            .padding(.bottom, 8)
        }
    }

    // MARK: Kilit uyarısı

    private var lockedBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(T("Uygulamaların kilitli", "Your apps are locked"), systemImage: "lock.fill")
                .font(.headline).foregroundStyle(Color.danger)
            Text(T("Günlük hedefini tamamla, kilit hemen kalksın. \(app.minutesLeftToday) dakika kaldı.",
                   "Complete your daily goal and they unlock immediately. \(app.minutesLeftToday) minutes left."))
                .font(.subheadline).foregroundStyle(.secondary)
            Button(T("Acil durum kilidini aç (\(ScreenTimeManager.emergencyUnlockCost) 💎)", "Emergency Unlock (\(ScreenTimeManager.emergencyUnlockCost) 💎)")) {
                unlockConfirm = true
            }
            .font(.subheadline.weight(.semibold))
            .tint(Color.danger)
            .frame(minHeight: 44)
        }
        .card()
        .confirmationDialog(T("Bugün için kilidi açmak istediğine emin misin? Serin bu şekilde korunmaz.", "Unlock for today? This won't keep your streak."),
                            isPresented: $unlockConfirm, titleVisibility: .visible) {
            Button(T("\(ScreenTimeManager.emergencyUnlockCost) 💎 harca ve aç", "Spend \(ScreenTimeManager.emergencyUnlockCost) 💎 and Unlock"), role: .destructive) {
                if !app.emergencyUnlock() { app.toast = T("Yeterli elmasın yok 💎", "Not enough gems 💎") }
            }
        }
    }

    @ViewBuilder
    private var extendButton: some View {
        if app.plan != nil && app.nextLesson == nil {
            VStack(spacing: 10) {
                Text("🏆").font(.system(size: 50))
                Text(T("Planı bitirdin!", "You finished the plan!")).font(.title3.bold())
                Text(T("Öğrendiklerine ve hatalarına göre yeni üniteler oluşturalım.", "Let's create new units based on what you learned and your mistakes."))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button {
                    Task { await app.extendPlan() }
                } label: {
                    if app.isExtendingPlan { ProgressView().tint(.white) } else { Text(T("Yeni üniteler oluştur", "Create New Units")) }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(app.isExtendingPlan)
            }
            .card()
        } else if app.plan != nil, let remaining = remainingInPlan, remaining <= 3 {
            Button {
                Task { await app.extendPlan() }
            } label: {
                Label(app.isExtendingPlan ? T("Oluşturuluyor…", "Creating…") : T("Planı Uzat (+2 Ünite)", "Extend Plan (+2 Units)"), systemImage: "plus.circle.fill")
            }
            .buttonStyle(SecondaryButtonStyle())
            .disabled(app.isExtendingPlan)
        }
    }

    private var remainingInPlan: Int? {
        let r = app.allLessons.filter { !$0.completed }.count
        return r
    }
}

// MARK: - Ders satırı (Stitch › Daily Plan: beceri karesi, başlık, süre, durum)

struct LessonRow: View {
    @Environment(AppState.self) private var app
    let lesson: LessonSpec

    var body: some View {
        let isCurrent = lesson.id == app.nextLesson?.id
        let isLocked = !lesson.completed && !isCurrent
        Button {
            guard !isLocked else { Haptics.error(); app.toast = T("Önce önceki dersleri tamamla", "Finish the previous lessons first"); return }
            app.activeLesson = lesson
        } label: {
            HStack(spacing: 12) {
                SkillBadge(skill: lesson.skill, size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(lesson.title)
                        .font(isLocked ? .body : .headline)
                        .foregroundStyle(isLocked ? .secondary : .primary)
                        .multilineTextAlignment(.leading)
                    Text("\(lesson.skill.title) · \(lesson.estimatedMinutes) " + T("dk", "min"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if lesson.completed {
                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.success)
                } else if isCurrent {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                } else {
                    Image(systemName: "lock.fill").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 56)
        }
        .buttonStyle(PressableStyle())
        .accessibilityValue(lesson.completed ? T("Tamamlandı", "Completed") : (isLocked ? T("Kilitli", "Locked") : T("Sıradaki", "Next")))
    }
}
