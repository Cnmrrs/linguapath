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
    /// Aktif olmayan dillerin planları (dil kodu → plan). Web ile aynı "plans" alanı.
    var plans: [String: StudyPlan] = [:]
    var progress = LearningProgress()

    var selectedTab: Tab = .home
    var activeLesson: LessonSpec?
    var openFreeTutor = false
    var isExtendingPlan = false
    var isRegeneratingPlan = false
    var toast: String?

    // MARK: - Ders ön yükleme: sıradaki ders arka planda hazırlanır, açınca anında başlar
    @ObservationIgnored private var lessonCache: [String: LessonContent] = [:]
    @ObservationIgnored private var lessonTasks: [String: Task<LessonContent, Error>] = [:]
    @ObservationIgnored private var prefetchTask: Task<Void, Never>?

    private func lessonKey(_ spec: LessonSpec) -> String {
        "\(profile?.target.rawValue ?? ""):\(profile?.level.rawValue ?? ""):\(profile?.appLanguage.rawValue ?? ""):\(spec.id.uuidString)"
    }

    /// Önbellekte varsa anında, yoksa (sürüyorsa aynı isteği bekleyerek) dersi getirir.
    func lessonContent(for spec: LessonSpec) async throws -> LessonContent {
        let key = lessonKey(spec)
        if let cached = lessonCache.removeValue(forKey: key) { return cached }
        return try await lessonTask(for: spec, key: key).value
    }

    private func lessonTask(for spec: LessonSpec, key: String) -> Task<LessonContent, Error> {
        if let running = lessonTasks[key] { return running }
        guard let profile else { return Task { throw AIError.emptyResponse } }
        let mistakes = progress.recentMistakes
        let task = Task { try await AIService.shared.generateLesson(spec: spec, profile: profile, mistakes: mistakes) }
        lessonTasks[key] = task
        Task { _ = try? await task.value; lessonTasks[key] = nil }
        return task
    }

    func prefetchNextLesson(delay: Double = 1.2) {
        prefetchTask?.cancel()
        prefetchTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled, let profile = self.profile, AIService.shared.hasKey(for: profile),
                  let next = self.nextLesson else { return }
            let key = self.lessonKey(next)
            guard self.lessonCache[key] == nil, self.lessonTasks[key] == nil else { return }
            if let content = try? await self.lessonTask(for: next, key: key).value {
                self.lessonCache[key] = content
                if self.lessonCache.count > 4, let old = self.lessonCache.keys.first(where: { $0 != key }) { self.lessonCache.removeValue(forKey: old) }
            }
        }
    }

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
        var plans: [String: StudyPlan]?
        var progress: LearningProgress
        var rev: Double?
        var owner: String?
        var ownerGuest: Bool?
    }

    /// Son değişikliğin zamanı (Unix ms). Web ile aynı: büyük olan kazanır.
    private(set) var rev: Double = 0
    /// Yerel verinin ait olduğu Firebase kullanıcısı.
    private var owner: String?
    private var ownerGuest = false

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let saved = try? JSONDecoder().decode(SaveData.self, from: data) else { return }
        profile = saved.profile
        plan = saved.plan
        plans = saved.plans ?? [:]
        progress = saved.progress
        rev = saved.rev ?? 0
        owner = saved.owner
        ownerGuest = saved.ownerGuest ?? false
    }

    private func persistLocal() {
        let data = SaveData(profile: profile, plan: plan, plans: plans, progress: progress, rev: rev, owner: owner, ownerGuest: ownerGuest)
        if let encoded = try? JSONEncoder().encode(data) {
            try? encoded.write(to: fileURL, options: .atomic)
        }
    }

    func save() {
        rev = (Date().timeIntervalSince1970 * 1000).rounded()
        persistLocal()
        syncShared()
        schedulePush()
    }

    // MARK: - Bulut senkronu (web ile aynı users/{uid} belgesi)

    var cloud: CloudService { CloudService.shared }
    @ObservationIgnored private var pushTask: Task<Void, Never>?
    @ObservationIgnored private var progressExtras: [String: Any] = [:]
    @ObservationIgnored private var canPush = false
    @ObservationIgnored private var lastPull = Date.distantPast

    /// Açılışta: oturum yoksa sessizce misafir hesabı açar, sonra buluttan çeker.
    func startCloud() async {
        guard FirebaseConfig.isConfigured else { return }
        if cloud.user == nil { try? await cloud.signInAnonymously() }
        await pullFromCloud()
    }

    func pullFromCloud() async {
        guard let user = cloud.user else { return }
        lastPull = Date()
        cloud.syncing = true
        defer { cloud.syncing = false }
        do {
            let remote = try await cloud.loadUserDoc()
            let remoteRev = (remote?["rev"] as? NSNumber)?.doubleValue ?? 0
            let localUsable = profile != nil && (owner == nil || owner == user.uid || ownerGuest)
            if let remote, remote["profile"] is [String: Any], !(owner == user.uid && rev > remoteRev) {
                applyRemote(remote, rev: remoteRev, user: user)
            } else if localUsable {
                owner = user.uid; ownerGuest = user.isAnonymous
                persistLocal()
                canPush = true
                try await pushNow()
            }
            canPush = true
            cloud.lastSync = Date()
            cloud.lastError = nil
            await restoreKeys()
        } catch {
            cloud.lastError = error.localizedDescription
        }
    }

    private func applyRemote(_ remote: [String: Any], rev remoteRev: Double, user: CloudUser) {
        func decode<T: Decodable>(_ type: T.Type, _ any: Any?) -> T? {
            guard let any, !(any is NSNull), JSONSerialization.isValidJSONObject(any),
                  let data = try? JSONSerialization.data(withJSONObject: any) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        guard let newProfile = decode(UserProfile.self, remote["profile"]) else { return }
        profile = newProfile
        plan = decode(StudyPlan.self, remote["plan"])
        plans = decode([String: StudyPlan].self, remote["plans"]) ?? [:]
        let remoteProgress = remote["progress"] as? [String: Any] ?? [:]
        progress = decode(LearningProgress.self, remoteProgress) ?? LearningProgress()
        let known = Set((jsonObject(LearningProgress()) as? [String: Any] ?? [:]).keys).union(["lastGoalDay", "motivationDay", "motivationText"])
        progressExtras = remoteProgress.filter { !known.contains($0.key) }
        SharedStore.shared.appLanguage = newProfile.appLanguage
        rev = remoteRev
        owner = user.uid
        ownerGuest = user.isAnonymous
        persistLocal()
        syncShared()
    }

    private func jsonObject<T: Encodable>(_ value: T) -> Any {
        guard let data = try? JSONEncoder().encode(value) else { return NSNull() }
        return (try? JSONSerialization.jsonObject(with: data)) ?? NSNull()
    }

    private func schedulePush() {
        guard canPush, cloud.user != nil else { return }
        pushTask?.cancel()
        pushTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled else { return }
            try? await self?.pushNow()
        }
    }

    func pushNow() async throws {
        guard let profile, cloud.user != nil else { return }
        var progressDict = progressExtras
        for (k, v) in jsonObject(progress) as? [String: Any] ?? [:] { progressDict[k] = v }
        let data: [String: Any] = [
            "profile": jsonObject(profile),
            "plan": plan.map { jsonObject($0) } ?? NSNull(),
            "plans": jsonObject(plans),
            "progress": progressDict,
            "rev": rev
        ]
        cloud.syncing = true
        defer { cloud.syncing = false }
        do {
            try await cloud.saveUserDoc(data)
            cloud.lastSync = Date()
            cloud.lastError = nil
        } catch {
            cloud.lastError = error.localizedDescription
            throw error
        }
    }

    /// Hesapta saklanan API anahtarlarını bu cihazda eksikse geri yükler.
    private func restoreKeys() async {
        guard let settings = await cloud.loadSettings(), let keys = settings["keys"] as? [String: Any] else { return }
        for kind in AIProviderKind.allCases {
            if let key = keys[kind.rawValue] as? String, !key.isEmpty,
               (KeychainHelper.load(account: kind.rawValue) ?? "").isEmpty {
                KeychainHelper.save(key, account: kind.rawValue)
            }
        }
    }

    /// API anahtarını cihaza (Keychain) ve hesabın gizli ayar belgesine kaydeder.
    func storeAPIKey(_ key: String, provider: AIProviderKind) {
        KeychainHelper.save(key, account: provider.rawValue)
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { await cloud.saveKey(trimmed, provider: provider.rawValue) }
    }

    /// Giriş başarılı olduktan sonra çağrılır: hesabın verisini çeker ya da misafir verisini hesaba taşır.
    func didSignIn() async {
        canPush = false
        await pullFromCloud()
    }

    func signOut() {
        pushTask?.cancel()
        Task {
            try? await pushNow()
            cloud.signOut()
            resetAll()
            await startCloud()
        }
    }

    func deleteAccount() async throws {
        pushTask?.cancel()
        canPush = false
        try await cloud.deleteAccount()
        resetAll()
        await startCloud()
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
    /// Son 7 günde beceri başına dakika (İlerleme › Beceriler)
    var weekSkillMinutes: [Skill: Int] {
        var out: [Skill: Int] = [:]
        for back in 0..<7 {
            let date = Calendar.current.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            for (k, v) in progress.days[SharedStore.dayKey(date)]?.sk ?? [:] { if let s = Skill(rawValue: k) { out[s, default: 0] += v } }
        }
        return out.mapValues { $0 / 60 }
    }

    /// Tamamlanan derslerdeki ortalama en iyi puan; ders yoksa nil
    func accuracy(for skill: Skill) -> Int? {
        let scores = allLessons.filter { $0.skill == skill }.compactMap(\.bestScore)
        return scores.isEmpty ? nil : scores.reduce(0, +) / scores.count
    }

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
        var p = profile
        p.normalizeLanguages()
        self.profile = p
        self.plan = plan
        self.plans = [:]
        save()
        ScreenTimeManager.shared.reschedule()
        SoundFX.play(.start)
        prefetchNextLesson(delay: 0.5)
    }

    // MARK: - Çoklu dil

    /// Aktif dili değiştirir: mevcut planı saklar, hedef dilin planını getirir (yoksa hazırlar).
    func switchLanguage(to code: TargetLanguage) async {
        guard var p = profile, code != p.target || plan == nil else { return }
        p.normalizeLanguages()
        if let plan, code != p.target { plans[p.target.rawValue] = plan }
        let entry = p.languages.first { $0.code == code } ?? LanguageEntry(code: code, level: .beginner)
        if !p.languages.contains(where: { $0.code == code }) { p.languages.append(entry) }
        p.target = code
        p.level = entry.level
        profile = p
        plan = plans.removeValue(forKey: code.rawValue)
        progress.motivationDay = nil
        save()
        toast = T("\(code.flag) \(code.localizedName) aktif", "\(code.flag) \(code.localizedName) is active")
        if plan == nil { await regeneratePlan(replaceOnFailure: true) }
    }

    func addLanguage(_ code: TargetLanguage, level: ProficiencyLevel) async {
        guard var p = profile else { return }
        if !p.languages.contains(where: { $0.code == code }) { p.languages.append(LanguageEntry(code: code, level: level)) }
        profile = p
        await switchLanguage(to: code)
    }

    func removeLanguage(_ code: TargetLanguage) {
        guard var p = profile, code != p.target else { return }
        p.languages.removeAll { $0.code == code }
        plans.removeValue(forKey: code.rawValue)
        profile = p
        save()
    }

    func setTranslit(_ mode: TranslitMode) {
        profile?.translit = mode
        save()
    }

    func updateProfile(_ newProfile: UserProfile) {
        SharedStore.shared.appLanguage = newProfile.appLanguage
        var p = newProfile
        p.normalizeLanguages()
        // Arayüz dili öğrenilen dillerden biri olamaz
        p.languages.removeAll { $0.code.rawValue == p.appLanguage.rawValue && $0.code != p.target }
        for l in plans.keys where !p.languages.contains(where: { $0.code.rawValue == l }) { plans.removeValue(forKey: l) }
        if profile?.goal != p.goal || profile?.skills != p.skills { plans = [:] } // diğer dillerin planları yeni amaçla yeniden hazırlanır
        profile = p
        save()
    }

    /// Planı yeniden oluşturur. `replaceOnFailure` true ise yapay zekâ başarısız olduğunda yedek plan kullanılır.
    func regeneratePlan(replaceOnFailure: Bool) async {
        guard let profile else { return }
        isRegeneratingPlan = true
        defer { isRegeneratingPlan = false }
        do {
            plan = try await AIService.shared.generatePlan(for: profile)
            SoundFX.play(.ready)
            toast = T("✨ Yeni kişisel planın hazır!", "✨ Your new personal plan is ready!")
        } catch {
            if replaceOnFailure || plan == nil { plan = PlanFactory.fallbackPlan(for: profile) }
            toast = error.localizedDescription
        }
        save()
        prefetchNextLesson()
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
            SoundFX.play(.ready)
            prefetchNextLesson()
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
        addActivity(xp: xp, seconds: seconds, lessons: 1, skill: spec.skill)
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
        addActivity(xp: xp, seconds: min(seconds, 30 * 60), lessons: 0, skill: .speaking)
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

    private func addActivity(xp: Int, seconds: Int, lessons: Int, skill: Skill? = nil) {
        var day = today
        day.xp += xp
        day.seconds += seconds
        day.lessons += lessons
        if let skill { day.sk[skill.rawValue, default: 0] += seconds }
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
            if Date().timeIntervalSince(lastPull) > 20 { Task { await pullFromCloud() } }
        case .background:
            if canPush { pushTask?.cancel(); Task { try? await pushNow() } }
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
        plans = [:]
        progress = LearningProgress()
        // Buluttaki eski veri geri gelmesin: sıfırlama, belgeden daha yeni sayılır.
        rev = (Date().timeIntervalSince1970 * 1000).rounded()
        owner = cloud.user?.uid
        ownerGuest = cloud.user?.isAnonymous ?? false
        progressExtras = [:]
        canPush = cloud.user != nil
        persistLocal()
        SharedStore.shared.snapshot = WidgetSnapshot()
        WidgetCenter.shared.reloadAllTimelines()
    }
}
