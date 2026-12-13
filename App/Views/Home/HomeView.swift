import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var app
    @State private var screenTime = ScreenTimeManager.shared
    @State private var unlockConfirm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    chips
                    if SharedStore.shared.isLocked && !app.goalMetToday { lockedBanner }
                    dailyCard
                    continueCard
                    if let plan = app.plan {
                        Text(T("Yol haritan", "Your Path")).font(.title2.weight(.bold))
                            .padding(.top, 16).padding(.leading, 4)
                        PlanPathView(plan: plan)
                    }
                    extendButton
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(Color.groupedBackground)
            .toolbar(.hidden, for: .navigationBar)
            .task { await app.loadDailyMotivation() }
            .refreshable { app.syncShared() }
        }
    }

    // MARK: Başlık (web: tarih + büyük başlık)

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            Text(greeting).font(.largeTitle.weight(.bold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 8)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var chips: some View {
        HStack(spacing: 8) {
            StatPill(icon: "flame.fill", value: "\(app.currentStreak)", color: app.goalMetToday ? .flame : .secondary)
                .accessibilityLabel(T("Seri: \(app.currentStreak) gün", "Streak: \(app.currentStreak) days"))
            StatPill(icon: "diamond.fill", value: "\(app.progress.gems)", color: .gem)
                .accessibilityLabel(T("Elmas: \(app.progress.gems)", "Gems: \(app.progress.gems)"))
            StatPill(icon: "bolt.fill", value: "\(app.progress.totalXP)", color: .gold)
                .accessibilityLabel("XP: \(app.progress.totalXP)")
            if let p = app.profile {
                HStack(spacing: 6) {
                    Text(p.target.flag)
                    Text(p.level.cefr).font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 12).frame(minHeight: 32)
                .background(Color.card, in: Capsule())
            }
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

    // MARK: Günlük hedef kartı

    private var dailyCard: some View {
        HStack(spacing: 16) {
            ZStack {
                RingView(progress: app.dailyProgress, lineWidth: 12, color: app.goalMetToday ? .success : .brand)
                VStack(spacing: 0) {
                    if app.goalMetToday {
                        Image(systemName: "checkmark").font(.title.bold()).foregroundStyle(Color.success)
                    } else {
                        Text("\(app.minutesToday)").font(.title2.bold()).monospacedDigit()
                        Text("/ \(app.dailyGoalMinutes) " + T("dk", "min")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 96, height: 96)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(T("Bugün \(app.minutesToday) / \(app.dailyGoalMinutes) dakika", "Today \(app.minutesToday) of \(app.dailyGoalMinutes) minutes"))

            VStack(alignment: .leading, spacing: 4) {
                Text(T("Bugünkü hedef", "Today's Goal")).eyebrow()
                Text(app.goalMetToday ? T("Hedef tamam", "Goal complete")
                                      : T("\(app.minutesLeftToday) dakika kaldı", "\(app.minutesLeftToday) minutes to go"))
                    .font(.headline)
                Text(app.progress.motivationText ?? (app.profile.map { MotivationLibrary.daily(for: $0) } ?? ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .card()
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let name = app.profile?.name ?? ""
        let suffix = name.isEmpty ? "" : ", \(name)"
        switch hour {
        case 5..<12: return T("Günaydın\(suffix)", "Good morning\(suffix)")
        case 12..<18: return T("İyi günler\(suffix)", "Good afternoon\(suffix)")
        default: return T("İyi akşamlar\(suffix)", "Good evening\(suffix)")
        }
    }

    // MARK: Sıradaki ders — imza öğesi, becerinin renginde

    @ViewBuilder
    private var continueCard: some View {
        if let next = app.nextLesson {
            Button { app.activeLesson = next } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(T("Sıradaki ders", "Up Next")).font(.footnote.weight(.semibold)).textCase(.uppercase)
                        Spacer()
                        Label("\(next.estimatedMinutes) " + T("dk", "min"), systemImage: "clock").font(.subheadline)
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    Text(next.title).font(.title.weight(.bold)).multilineTextAlignment(.leading)
                    if !next.objectives.isEmpty {
                        Text(next.objectives.prefix(2).joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.white.opacity(0.92)).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    HStack {
                        Label(next.skill.title, systemImage: next.skill.icon)
                            .font(.subheadline)
                            .padding(.horizontal, 12).frame(minHeight: 30)
                            .background(.black.opacity(0.18), in: Capsule())
                        Spacer()
                        Label(T("Başla", "Start"), systemImage: "play.fill")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 20).frame(minHeight: 44)
                            .background(.white, in: Capsule())
                    }
                    .padding(.top, 12)
                }
                .foregroundStyle(.white)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(next.skill.color, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityHint(T("Dersi başlatır", "Starts the lesson"))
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
                Label(app.isExtendingPlan ? T("Oluşturuluyor…", "Creating…") : T("Planı uzat (+2 ünite)", "Extend Plan (+2 Units)"), systemImage: "plus.circle.fill")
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

// MARK: - Ders yolu (web ile aynı: ünite başına gruplu liste)

struct PlanPathView: View {
    @Environment(AppState.self) private var app
    let plan: StudyPlan

    var body: some View {
        VStack(spacing: 12) {
            ForEach(Array(plan.units.enumerated()), id: \.element.id) { unitIndex, unit in
                VStack(spacing: 0) {
                    unitHeader(unit, index: unitIndex)
                    ForEach(Array(unit.lessons.enumerated()), id: \.element.id) { lessonIndex, lesson in
                        if lessonIndex > 0 { Divider().padding(.leading, 58) }
                        row(lesson)
                    }
                }
                .padding(.vertical, 4)
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            }
        }
    }

    private func unitHeader(_ unit: PlanUnit, index: Int) -> some View {
        let done = unit.lessons.filter(\.completed).count
        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                RingView(progress: Double(done) / Double(max(1, unit.lessons.count)), lineWidth: 5)
                Text("\(index + 1)").font(.subheadline.weight(.bold))
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(T("Ünite \(index + 1) · \(done)/\(unit.lessons.count)", "Unit \(index + 1) · \(done)/\(unit.lessons.count)")).eyebrow()
                Text(unit.title).font(.headline)
                if !unit.description.isEmpty {
                    Text(unit.description).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
        .accessibilityElement(children: .combine)
    }

    private func row(_ lesson: LessonSpec) -> some View {
        let isCurrent = lesson.id == app.nextLesson?.id
        let isLocked = !lesson.completed && !isCurrent
        return Button {
            guard !isLocked else { Haptics.error(); return }
            app.activeLesson = lesson
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(lesson.completed ? Color.successFill : (isCurrent ? lesson.skill.color : Color.fill2))
                    Image(systemName: lesson.completed ? "checkmark" : (isLocked ? "lock.fill" : "play.fill"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(isLocked ? Color.secondary : Color.white)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 2) {
                    Text(lesson.title)
                        .font(isCurrent ? .body.weight(.semibold) : .body)
                        .foregroundStyle(isLocked ? .secondary : .primary)
                        .multilineTextAlignment(.leading)
                    Label("\(lesson.skill.title) · \(lesson.estimatedMinutes) " + T("dk", "min"), systemImage: lesson.skill.icon)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let score = lesson.bestScore, lesson.completed {
                    Text("\(score)").font(.footnote.weight(.semibold)).monospacedDigit().foregroundStyle(Color.success)
                } else if isCurrent {
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 56)
        }
        .buttonStyle(PressableStyle())
        .accessibilityValue(lesson.completed ? T("Tamamlandı", "Completed") : (isLocked ? T("Kilitli", "Locked") : T("Sıradaki", "Next")))
    }
}
