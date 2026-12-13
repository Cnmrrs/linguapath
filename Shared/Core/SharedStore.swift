import Foundation

enum AppGroup {
    /// Xcode'da kendi App Group kimliğinle değiştir (tüm hedeflerde aynı olmalı).
    static let id = "group.com.linguapath.app"
}

/// Widget'lar, Siri, Canlı Etkinlikler ve Ekran Süresi eklentisinin okuduğu özet.
struct WidgetSnapshot: Codable, Equatable {
    var day: String = SharedStore.dayKey(Date())
    var streak: Int = 0
    var bestStreak: Int = 0
    var xpToday: Int = 0
    var minutesToday: Int = 0
    var lessonsToday: Int = 0
    var dailyMinutesGoal: Int = 10
    /// Günlük hedefin en son tamamlandığı gün (yyyy-MM-dd)
    var goalMetDay: String? = nil
    var targetFlag: String = "🇬🇧"
    var targetName: String = "English"
    var nextLessonTitle: String = ""
    var nextLessonSkillIcon: String = "book.fill"
    var totalXP: Int = 0
    var level: Int = 1
    var gems: Int = 0
    var motivation: String = ""
    var word: String = ""
    var wordMeaning: String = ""
    var wordExample: String = ""
    var deadlineHour: Int = 21
    var deadlineMinute: Int = 0

    func isToday(_ date: Date) -> Bool { day == SharedStore.dayKey(date) }
    func goalMet(on date: Date) -> Bool { goalMetDay == SharedStore.dayKey(date) }
    func minutes(on date: Date) -> Int { isToday(date) ? minutesToday : 0 }
    func xp(on date: Date) -> Int { isToday(date) ? xpToday : 0 }

    /// Seri, son hedef bugün ya da dün tamamlandıysa geçerlidir.
    func displayedStreak(on date: Date) -> Int {
        guard let last = goalMetDay else { return 0 }
        let today = SharedStore.dayKey(date)
        let yesterday = SharedStore.dayKey(Calendar.current.date(byAdding: .day, value: -1, to: date) ?? date)
        return (last == today || last == yesterday) ? streak : 0
    }

    func progress(on date: Date) -> Double {
        if goalMet(on: date) { return 1 }
        return min(0.99, Double(minutes(on: date)) / Double(max(1, dailyMinutesGoal)))
    }

    static let preview: WidgetSnapshot = {
        var s = WidgetSnapshot()
        s.streak = 12; s.bestStreak = 20; s.minutesToday = 6; s.dailyMinutesGoal = 15
        s.targetFlag = "🇫🇷"; s.targetName = "Fransızca"; s.nextLessonTitle = "Kafede sipariş"
        s.goalMetDay = SharedStore.dayKey(Calendar.current.date(byAdding: .day, value: -1, to: Date())!)
        s.word = "la boulangerie"; s.wordMeaning = "fırın"; s.wordExample = "Je vais à la boulangerie."
        return s
    }()
}

final class SharedStore {
    static let shared = SharedStore()

    let defaults: UserDefaults

    private enum Key {
        static let appLanguage = "appLanguage"
        static let snapshot = "widgetSnapshot"
        static let restrictionEnabled = "restrictionEnabled"
        static let restrictionMode = "restrictionMode"
        static let deadlineHour = "deadlineHour"
        static let deadlineMinute = "deadlineMinute"
        static let selection = "activitySelection"
        static let emergencyUnlockDay = "emergencyUnlockDay"
        static let isLocked = "isLocked"
    }

    init() {
        defaults = UserDefaults(suiteName: AppGroup.id) ?? .standard
    }

    var appLanguage: AppLanguage {
        get {
            if let raw = defaults.string(forKey: Key.appLanguage), let lang = AppLanguage(rawValue: raw) { return lang }
            return Locale.current.language.languageCode?.identifier == "tr" ? .turkish : .english
        }
        set { defaults.set(newValue.rawValue, forKey: Key.appLanguage) }
    }

    var snapshot: WidgetSnapshot {
        get {
            guard let data = defaults.data(forKey: Key.snapshot),
                  let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return WidgetSnapshot() }
            return snap
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: Key.snapshot) }
        }
    }

    // MARK: Kısıtlama ayarları

    var restrictionEnabled: Bool {
        get { defaults.bool(forKey: Key.restrictionEnabled) }
        set { defaults.set(newValue, forKey: Key.restrictionEnabled) }
    }

    var restrictionMode: RestrictionMode {
        get { RestrictionMode(rawValue: defaults.string(forKey: Key.restrictionMode) ?? "") ?? .deadline }
        set { defaults.set(newValue.rawValue, forKey: Key.restrictionMode) }
    }

    var deadlineHour: Int {
        get { defaults.object(forKey: Key.deadlineHour) as? Int ?? 21 }
        set { defaults.set(newValue, forKey: Key.deadlineHour) }
    }

    var deadlineMinute: Int {
        get { defaults.object(forKey: Key.deadlineMinute) as? Int ?? 0 }
        set { defaults.set(newValue, forKey: Key.deadlineMinute) }
    }

    /// Kodlanmış FamilyActivitySelection
    var activitySelectionData: Data? {
        get { defaults.data(forKey: Key.selection) }
        set { defaults.set(newValue, forKey: Key.selection) }
    }

    var emergencyUnlockDay: String? {
        get { defaults.string(forKey: Key.emergencyUnlockDay) }
        set { defaults.set(newValue, forKey: Key.emergencyUnlockDay) }
    }

    func isEmergencyUnlocked(on date: Date) -> Bool {
        emergencyUnlockDay == SharedStore.dayKey(date)
    }

    var isLocked: Bool {
        get { defaults.bool(forKey: Key.isLocked) }
        set { defaults.set(newValue, forKey: Key.isLocked) }
    }

    // MARK: Yardımcılar

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func dayKey(_ date: Date) -> String {
        dayFormatter.timeZone = .current
        return dayFormatter.string(from: date)
    }
}
