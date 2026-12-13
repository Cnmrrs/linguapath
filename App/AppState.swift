import SwiftUI
import WidgetKit
import Observation

struct LessonReward: Equatable {
    var xp: Int
    var gems: Int
    var accuracy: Double
    var seconds: Int
    var goalJustMet: Bool
    var streak: Int
    var newAchievements: [Achievement]
}

@MainActor
@Observable
final class AppState {
    enum Tab: Hashable { case home, practice, stats, settings }

    var profile: UserProfile?
    var plan: StudyPlan?
    var progress = LearningProgress()

    var selectedTab: Tab = .home
    var activeLesson: LessonSpec?
    var openFreeTutor = false
    var isExtendingPlan = false
    var isRegeneratingPlan = false
    var toast: String?

    private let fileURL: URL

    init() {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppGroup.id)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = base.appendingPathComponent("linguapath-state.json")
        load()
        refreshStreak()
    }

    // MARK: - Kalıcılık

    private struct SaveData: Codable {
        var profile: UserProfile?
        var plan: StudyPlan?
        var progress: LearningProgress
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode(SaveData.self, from: data) else { return }
        profile = saved.profile
        plan = saved.plan
        progress = saved.progress
    }

    func save() {
        let data = SaveData(profile: profile, plan: plan, progress: progress)
        if let encoded = try? JSONEncoder().encode(data) {
            try? encoded.write(to: fileURL, options: .atomic)
        }
        syncShared()
    }

    // MARK: - Türetilmiş değerler

    var todayKey: String { SharedStore.dayKey(Date()) }
    private func dayKey(offset: Int) -> String {
        SharedStore.dayKey(Calendar.current.date(byAdding: .day, value: offset, to: Date()) ?? Date())
    }
    var yesterdayKey: String { dayKey(offset: -1) }
    var today: DayLog { progress.days[todayKey] ?? DayLog() }
    var minutesToday: Int { today.seconds / 60 }
    var dailyGoalMinutes: Int { profile?.dailyMinutes ?? 10 }
    var goalMetToday: Bool { progress.lastGoalDay == todayKey }
    var minutesLeftToday: Int { goalMetToday ? 0 : max(0, dailyGoalMinutes - minutesToday) }
    var dailyProgress: Double {
        goalMetToday ? 1 : min(0.99, Double(today.seconds) / Double(max(1, dailyGoalMinutes * 60)))
    }
    var level: Int { LevelSystem.level(for: progress.totalXP) }
    var allLessons: [LessonSpec] { plan?.units.flatMap { $0.lessons } ?? [] }
    var nextLesson: LessonSpec? { allLessons.first { !$0.completed } }
    var currentStreak: Int {
        (progress.lastGoalDay == todayKey || progress.lastGoalDay == yesterdayKey) ? progress.streak : 0
    }

    /// Son 7 günün XP'si (eskiden yeniye)
    var lastSevenDays: [(label: String, xp: Int, minutes: Int, isToday: Bool)] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: SharedStore.shared.appLanguage == .turkish ? "tr_TR" : "en_US")
        formatter.dateFormat = "EEE"
        return (0..<7).reversed().map { back in
            let date = Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            let log = progress.days[SharedStore.dayKey(date)] ?? DayLog()
            return (formatter.string(from: date), log.xp, log.seconds / 60, back == 0)
        }
    }

    // MARK: - Onboarding & plan

    func finishOnboarding(profile: UserProfile, plan: StudyPlan) {
        SharedStore.shared.appLanguage = profile.appLanguage
        self.profile = profile
        self.plan = plan
        save()
        ScreenTimeManager.shared.reschedule()
    }

    func updateProfile(_ newProfile: UserProfile) {
        SharedStore.shared.appLanguage = newProfile.appLanguage
        profile = newProfile
        save()
    }

    /// Planı yeniden oluşturur. `replaceOnFailure` true ise yapay zekâ başarısız olduğunda yedek plan kullanılır.
    func regeneratePlan(replaceOnFailure: Bool) async {
        guard let profile else { return }
        isRegeneratingPlan = true
        defer { isRegeneratingPlan = false }
        do {
            plan = try await AIService.shared.generatePlan(for: profile)
            toast = T("✨ Yeni kişisel planın hazır!", "✨ Your new personal plan is ready!")
        } catch {
            if replaceOnFailure || plan == nil { plan = PlanFactory.fallbackPlan(for: profile) }
            toast = error.localizedDescription
        }
        save()
    }

    func extendPlan() async {
        guard let profile, var current = plan else { return }
        isExtendingPlan = true
        defer { isExtendingPlan = false }
        do {
            let units = try await AIService.shared.generateNextUnits(plan: current, profile: profile, mistakes: progress.recentMistakes)
            current.units.append(contentsOf: units)
            plan = current
            save()
        } catch {
            toast = error.localizedDescription
        }
    }

    func startNextLesson() {
        guard profile != nil else { return }
        if let next = nextLesson { activeLesson = next }
        else if let profile { activeLesson = .quickPractice(skill: profile.skills.first ?? .grammar, profile: profile) }
    }

    // MARK: - İlerleme kaydı

    func recordLesson(spec: LessonSpec, correct: Int, total: Int, seconds: Int, mistakes: [String], writingDone: Int, speakingDone: Int) -> LessonReward {
        let accuracy = total == 0 ? 1 : Double(correct) / Double(total)
        let perfect = total > 0 && correct == total
        var xp = 10 + correct * 5 + (perfect ? 15 : 0)
        if currentStreak >= 7 { xp = Int(Double(xp) * 1.2) }
        let gems = 5 + (perfect ? 10 : 0)

        if var current = plan {
            for u in current.units.indices {
                if let l = current.units[u].lessons.firstIndex(where: { $0.id == spec.id }) {
                    current.units[u].lessons[l].completed = true
                    current.units[u].lessons[l].bestScore = max(current.units[u].lessons[l].bestScore ?? 0, Int(accuracy * 100))
                }
            }
            plan = current
        }

        progress.lessonsCompleted += 1
        if perfect { progress.perfectLessons += 1 }
        progress.writingsDone += writingDone
        progress.speakingDone += speakingDone
        progress.recentMistakes = Array((mistakes + progress.recentMistakes).prefix(30))
        progress.gems += gems

        let wasMet = goalMetToday
        addActivity(xp: xp, seconds: seconds, lessons: 1)
        let unlocked = checkAchievements()
        save()

        return LessonReward(xp: xp, gems: gems, accuracy: accuracy, seconds: seconds,
                            goalJustMet: !wasMet && goalMetToday, streak: currentStreak, newAchievements: unlocked)
    }

    func recordTutorSession(seconds: Int, userMessages: Int) {
        guard seconds > 20 || userMessages > 0 else { return }
        let xp = min(userMessages * 5, 60)
        progress.tutorMessages += userMessages
        let wasMet = goalMetToday
        addActivity(xp: xp, seconds: min(seconds, 30 * 60), lessons: 0)
        let unlocked = checkAchievements()
        if !wasMet && goalMetToday { toast = T("🎉 Günlük hedef tamamlandı!", "🎉 Daily goal complete!") }
        else if let first = unlocked.first { toast = "🏆 \(first.title)" }
        save()
    }

    func clearMistakes() {
        progress.recentMistakes = []
        save()
    }

    func setWordOfDay(_ item: VocabItem) {
        var snap = SharedStore.shared.snapshot
        snap.word = item.word
        snap.wordMeaning = item.meaning
        snap.wordExample = item.example ?? ""
        SharedStore.shared.snapshot = snap
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func addActivity(xp: Int, seconds: Int, lessons: Int) {
        var day = today
        day.xp += xp
        day.seconds += seconds
        day.lessons += lessons
        progress.days[todayKey] = day
        progress.totalXP += xp
        evaluateGoal()

        // 90 günden eski kayıtları temizle
        let cutoff = dayKey(offset: -90)
        progress.days = progress.days.filter { $0.key >= cutoff }
    }

    /// Günlük hedef: en az 1 ders + hedef dakika
    private func evaluateGoal() {
        guard !goalMetToday else { return }
        let d = today
        guard d.lessons >= 1, d.seconds >= dailyGoalMinutes * 60 else { return }
        progress.streak = progress.lastGoalDay == yesterdayKey ? progress.streak + 1 : 1
        progress.lastGoalDay = todayKey
        progress.bestStreak = max(progress.bestStreak, progress.streak)
        progress.gems += 10
        LiveActivityManager.shared.endCountdown()
    }

    /// Uygulama açıldığında seriyi kontrol eder; tek bir gün kaçırıldıysa seri dondurucu kullanır.
    func refreshStreak() {
        guard let last = progress.lastGoalDay, last != todayKey, last != yesterdayKey, progress.streak > 0 else { return }
        if last == dayKey(offset: -2), progress.streakFreezes > 0 {
            progress.streakFreezes -= 1
            progress.lastGoalDay = yesterdayKey
            toast = T("❄️ Seri dondurucu kullanıldı, \(progress.streak) günlük serin korundu!", "❄️ Streak freeze used — your \(progress.streak)-day streak is safe!")
        } else {
            progress.streak = 0
        }
        save()
    }

    static let freezeCost = 100

    func buyStreakFreeze() -> Bool {
        guard progress.gems >= Self.freezeCost, progress.streakFreezes < 3 else { return false }
        progress.gems -= Self.freezeCost
        progress.streakFreezes += 1
        save()
        return true
    }

    func emergencyUnlock() -> Bool {
        guard progress.gems >= ScreenTimeManager.emergencyUnlockCost else { return false }
        progress.gems -= ScreenTimeManager.emergencyUnlockCost
        ScreenTimeManager.shared.emergencyUnlock()
        save()
        return true
    }

    @discardableResult
    func checkAchievements() -> [Achievement] {
        var unlocked: [Achievement] = []
        for a in Achievement.allCases where !progress.achievements.contains(a.rawValue) && a.isUnlocked(by: progress) {
            progress.achievements.append(a.rawValue)
            progress.gems += 20
            unlocked.append(a)
        }
        return unlocked
    }

    // MARK: - Motivasyon

    func loadDailyMotivation() async {
        guard let profile, progress.motivationDay != todayKey else { return }
        let text: String
        if AIService.shared.hasKey(for: profile),
           let ai = try? await AIService.shared.dailyMotivation(profile: profile, streak: currentStreak, totalXP: progress.totalXP,
                                                                goalMetYesterday: progress.lastGoalDay == yesterdayKey),
           !ai.isEmpty {
            text = ai
        } else {
            text = MotivationLibrary.daily(for: profile)
        }
        progress.motivationText = text
        progress.motivationDay = todayKey
        save()
    }

    // MARK: - Widget / Siri / Ekran Süresi senkronu

    func syncShared() {
        guard let profile else { return }
        let store = SharedStore.shared
        var s = store.snapshot
        s.day = todayKey
        s.streak = progress.streak
        s.bestStreak = progress.bestStreak
        s.xpToday = today.xp
        s.minutesToday = minutesToday
        s.lessonsToday = today.lessons
        s.dailyMinutesGoal = profile.dailyMinutes
        s.goalMetDay = progress.lastGoalDay
        s.targetFlag = profile.target.flag
        s.targetName = profile.target.localizedName
        s.nextLessonTitle = nextLesson?.title ?? T("Plan tamamlandı 🎉", "Plan complete 🎉")
        s.nextLessonSkillIcon = nextLesson?.skill.icon ?? "star.fill"
        s.totalXP = progress.totalXP
        s.level = level
        s.gems = progress.gems
        s.motivation = progress.motivationText ?? ""
        s.deadlineHour = store.restrictionEnabled && store.restrictionMode == .deadline ? store.deadlineHour : 23
        s.deadlineMinute = store.restrictionEnabled && store.restrictionMode == .deadline ? store.deadlineMinute : 59
        store.snapshot = s
        WidgetCenter.shared.reloadAllTimelines()

        if goalMetToday {
            LessonLock.clear()
            NotificationService.cancelToday()
            LiveActivityManager.shared.endCountdown()
        } else {
            ScreenTimeManager.shared.enforceNow()
        }
        NotificationService.reschedule(profile: profile, goalMetToday: goalMetToday, streak: currentStreak)
    }

    func handleScenePhase(_ phase: ScenePhase) {
        guard let profile else { return }
        switch phase {
        case .active:
            refreshStreak()
            syncShared()
        case .background:
            if !goalMetToday {
                LiveActivityManager.shared.startCountdownIfNeeded(profile: profile, streak: currentStreak, minutesLeft: minutesLeftToday)
            }
        default:
            break
        }
    }

    func resetAll() {
        LessonLock.clear()
        LiveActivityManager.shared.endCountdown()
        KeychainHelper.deleteAll()
        SharedStore.shared.restrictionEnabled = false
        ScreenTimeManager.shared.reschedule()
        try? FileManager.default.removeItem(at: fileURL)
        profile = nil
        plan = nil
        progress = LearningProgress()
        SharedStore.shared.snapshot = WidgetSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
