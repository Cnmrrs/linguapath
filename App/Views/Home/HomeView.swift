import SwiftUI

struct HomeView: View {
    @Environment(AppState.self) private var app
    @State private var screenTime = ScreenTimeManager.shared
    @State private var unlockConfirm = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    topBar
                    if SharedStore.shared.isLocked && !app.goalMetToday { lockedBanner }
                    dailyCard
                    continueCard
                    if let plan = app.plan { PlanPathView(plan: plan) }
                    extendButton
                }
                .padding(.horizontal)
                .padding(.bottom, 30)
            }
            .background(Color(.systemBackground))
            .toolbar(.hidden, for: .navigationBar)
            .task { await app.loadDailyMotivation() }
            .refreshable { app.syncShared() }
        }
    }

    // MARK: Üst çubuk

    private var topBar: some View {
        HStack {
            if let p = app.profile {
                Text(p.target.flag).font(.system(size: 30))
            }
            Spacer()
            StatPill(icon: "flame.fill", value: "\(app.currentStreak)", color: app.goalMetToday ? .flame : .gray)
            StatPill(icon: "diamond.fill", value: "\(app.progress.gems)", color: .gem)
            StatPill(icon: "bolt.fill", value: "\(app.progress.totalXP)", color: .gold)
        }
        .padding(.top, 8)
    }

    // MARK: Kilit uyarısı

    private var lockedBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(T("Uygulamaların kilitli", "Your apps are locked"), systemImage: "lock.fill").font(.headline)
            Text(T("Günlük hedefini tamamla, kilit hemen kalksın. \(app.minutesLeftToday) dakika kaldı.",
                   "Complete your daily goal and they unlock immediately. \(app.minutesLeftToday) minutes left."))
                .font(.subheadline)
            Button {
                unlockConfirm = true
            } label: {
                Text(T("Acil durum: kilidi aç (\(ScreenTimeManager.emergencyUnlockCost) 💎)", "Emergency unlock (\(ScreenTimeManager.emergencyUnlockCost) 💎)"))
                    .font(.caption.bold())
            }
            .buttonStyle(.bordered)
            .tint(.white)
        }
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.danger, .brandPink], startPoint: .leading, endPoint: .trailing), in: RoundedRectangle(cornerRadius: 20))
        .confirmationDialog(T("Bugün için kilidi açmak istediğine emin misin? Serin bu şekilde korunmaz.", "Unlock for today? This won't keep your streak."),
                            isPresented: $unlockConfirm, titleVisibility: .visible) {
            Button(T("Evet, \(ScreenTimeManager.emergencyUnlockCost) 💎 harca", "Yes, spend \(ScreenTimeManager.emergencyUnlockCost) 💎"), role: .destructive) {
                if !app.emergencyUnlock() { app.toast = T("Yeterli elmasın yok 💎", "Not enough gems 💎") }
            }
        }
    }

    // MARK: Günlük hedef kartı

    private var dailyCard: some View {
        HStack(spacing: 18) {
            ZStack {
                RingView(progress: app.dailyProgress, lineWidth: 12)
                VStack(spacing: 0) {
                    if app.goalMetToday {
                        Image(systemName: "checkmark").font(.title.bold()).foregroundStyle(Color.success)
                    } else {
                        Text("\(app.minutesToday)").font(.title2.bold()).monospacedDigit()
                        Text("/\(app.dailyGoalMinutes) " + T("dk", "min")).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 90, height: 90)

            VStack(alignment: .leading, spacing: 6) {
                Text(greeting).font(.headline)
                Text(app.progress.motivationText ?? (app.profile.map { MotivationLibrary.daily(for: $0) } ?? ""))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if app.goalMetToday {
                    Label(T("Bugünkü hedef tamam!", "Today's goal done!"), systemImage: "checkmark.seal.fill")
                        .font(.caption.bold()).foregroundStyle(Color.success)
                }
            }
        }
        .card()
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let name = app.profile?.name ?? ""
        let suffix = name.isEmpty ? "" : ", \(name)"
        switch hour {
        case 5..<12: return T("Günaydın\(suffix)! ☀️", "Good morning\(suffix)! ☀️")
        case 12..<18: return T("İyi günler\(suffix)! 👋", "Good afternoon\(suffix)! 👋")
        default: return T("İyi akşamlar\(suffix)! 🌙", "Good evening\(suffix)! 🌙")
        }
    }

    // MARK: Devam kartı

    @ViewBuilder
    private var continueCard: some View {
        if let next = app.nextLesson {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label(next.skill.title, systemImage: next.skill.icon)
                        .font(.caption.weight(.heavy))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(.white.opacity(0.2), in: Capsule())
                    Spacer()
                    Label("\(next.estimatedMinutes) " + T("dk", "min"), systemImage: "clock").font(.caption.bold())
                }
                Text(next.title).font(.title2.weight(.heavy))
                if !next.objectives.isEmpty {
                    Text(next.objectives.prefix(2).joined(separator: " · ")).font(.subheadline).opacity(0.9).lineLimit(2)
                }
                Button(T("Derse başla", "Start lesson")) { app.activeLesson = next }
                    .buttonStyle(ChunkyButtonStyle(color: .white, foreground: .brand))
            }
            .foregroundStyle(.white)
            .padding(18)
            .background(LinearGradient.brand, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
                    if app.isExtendingPlan { ProgressView().tint(.white) } else { Text(T("Yeni üniteler oluştur ✨", "Create new units ✨")) }
                }
                .buttonStyle(ChunkyButtonStyle())
                .disabled(app.isExtendingPlan)
            }
            .card()
        } else if app.plan != nil, let remaining = remainingInPlan, remaining <= 3 {
            Button {
                Task { await app.extendPlan() }
            } label: {
                Label(app.isExtendingPlan ? T("Oluşturuluyor…", "Creating…") : T("Planı uzat (+2 ünite)", "Extend plan (+2 units)"), systemImage: "plus.circle.fill")
            }
            .buttonStyle(.bordered)
            .disabled(app.isExtendingPlan)
        }
    }

    private var remainingInPlan: Int? {
        let r = app.allLessons.filter { !$0.completed }.count
        return r
    }
}

// MARK: - Ders yolu

struct PlanPathView: View {
    @Environment(AppState.self) private var app
    let plan: StudyPlan
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 22) {
            ForEach(Array(plan.units.enumerated()), id: \.element.id) { unitIndex, unit in
                VStack(spacing: 16) {
                    unitHeader(unit, index: unitIndex)
                    ForEach(Array(unit.lessons.enumerated()), id: \.element.id) { lessonIndex, lesson in
                        node(lesson, offsetIndex: unitIndex * 5 + lessonIndex)
                    }
                }
            }
        }
        .onAppear { pulse = true }
    }

    private func unitHeader(_ unit: PlanUnit, index: Int) -> some View {
        let done = unit.lessons.filter(\.completed).count
        return VStack(alignment: .leading, spacing: 4) {
            Text(T("ÜNİTE \(index + 1)", "UNIT \(index + 1)")).font(.caption.weight(.heavy)).opacity(0.8)
            Text(unit.title).font(.title3.weight(.heavy))
            if !unit.description.isEmpty { Text(unit.description).font(.caption).opacity(0.9).lineLimit(2) }
            ProgressView(value: Double(done), total: Double(max(1, unit.lessons.count))).tint(.white).padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(unitColor(index), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func unitColor(_ i: Int) -> Color {
        [Color.brand, Color(red: 0.15, green: 0.65, blue: 0.55), Color(red: 0.95, green: 0.45, blue: 0.30), Color(red: 0.25, green: 0.55, blue: 0.95)][i % 4]
    }

    private func node(_ lesson: LessonSpec, offsetIndex: Int) -> some View {
        let isCurrent = lesson.id == app.nextLesson?.id
        let isLocked = !lesson.completed && !isCurrent
        let fill: Color = lesson.completed ? .gold : (isCurrent ? lesson.skill.color : Color.gray.opacity(0.3))

        return VStack(spacing: 6) {
            if isCurrent {
                Text(T("BAŞLA", "START"))
                    .font(.caption.weight(.heavy))
                    .foregroundStyle(lesson.skill.color)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.card, in: Capsule())
                    .offset(y: pulse ? -3 : 3)
                    .animation(.easeInOut(duration: 0.9).repeatForever(), value: pulse)
            }
            Button {
                guard !isLocked else { Haptics.error(); return }
                app.activeLesson = lesson
            } label: {
                ZStack {
                    Circle().fill(fill.opacity(0.6)).offset(y: 5)
                    Circle().fill(fill)
                    Image(systemName: lesson.completed ? "checkmark" : (isLocked ? "lock.fill" : lesson.skill.icon))
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundStyle(isLocked ? Color.gray : .white)
                }
                .frame(width: 72, height: 72)
                .overlay {
                    if isCurrent {
                        Circle().stroke(lesson.skill.color.opacity(0.35), lineWidth: 8).frame(width: 90, height: 90)
                            .scaleEffect(pulse ? 1.08 : 0.95)
                            .animation(.easeInOut(duration: 1.1).repeatForever(), value: pulse)
                    }
                }
            }
            .buttonStyle(.plain)
            Text(lesson.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isLocked ? .secondary : .primary)
                .multilineTextAlignment(.center)
                .frame(width: 160)
                .lineLimit(2)
        }
        .offset(x: sin(Double(offsetIndex) * 0.9) * 70)
    }
}
