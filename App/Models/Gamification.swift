import Foundation

struct DayLog: Codable, Equatable {
    var xp = 0
    var seconds = 0
    var lessons = 0
    /// Beceri başına süre (saniye); Bugün halkasının dilimleri. Web ile aynı "sk" alanı.
    var sk: [String: Int] = [:]
}

struct LearningProgress: Codable, Equatable {
    var totalXP = 0
    var gems = 50
    var streak = 0
    var bestStreak = 0
    var lastGoalDay: String?
    var streakFreezes = 1
    var days: [String: DayLog] = [:]
    var achievements: [String] = []
    var recentMistakes: [String] = []
    var tutorMessages = 0
    var writingsDone = 0
    var speakingDone = 0
    var perfectLessons = 0
    var lessonsCompleted = 0
    var motivationDay: String?
    var motivationText: String?
}

enum Achievement: String, CaseIterable, Identifiable {
    case firstLesson, streak3, streak7, streak30, streak100, xp500, xp2000, perfect, perfect10, tutor20, writer5, speaker20, lessons25

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .firstLesson: return "flag.checkered"
        case .streak3: return "flame"
        case .streak7: return "flame.fill"
        case .streak30: return "flame.circle.fill"
        case .streak100: return "crown.fill"
        case .xp500: return "bolt.fill"
        case .xp2000: return "bolt.circle.fill"
        case .perfect: return "star.fill"
        case .perfect10: return "sparkles"
        case .tutor20: return "bubble.left.and.bubble.right.fill"
        case .writer5: return "pencil.and.outline"
        case .speaker20: return "waveform"
        case .lessons25: return "trophy.fill"
        }
    }

    var title: String {
        switch self {
        case .firstLesson: return T("İlk adım", "First step")
        case .streak3: return T("Kıvılcım", "Spark")
        case .streak7: return T("Bir hafta!", "One week!")
        case .streak30: return T("Alev alev", "On fire")
        case .streak100: return T("Efsane", "Legend")
        case .xp500: return T("Enerjik", "Energized")
        case .xp2000: return T("XP avcısı", "XP hunter")
        case .perfect: return T("Kusursuz", "Flawless")
        case .perfect10: return T("Mükemmeliyetçi", "Perfectionist")
        case .tutor20: return T("Sohbet ustası", "Chatterbox")
        case .writer5: return T("Kalem ustası", "Wordsmith")
        case .speaker20: return T("Bülbül", "Nightingale")
        case .lessons25: return T("Azimli", "Determined")
        }
    }

    var detail: String {
        switch self {
        case .firstLesson: return T("İlk dersini tamamla", "Complete your first lesson")
        case .streak3: return T("3 günlük seri", "3-day streak")
        case .streak7: return T("7 günlük seri", "7-day streak")
        case .streak30: return T("30 günlük seri", "30-day streak")
        case .streak100: return T("100 günlük seri", "100-day streak")
        case .xp500: return T("500 XP topla", "Earn 500 XP")
        case .xp2000: return T("2000 XP topla", "Earn 2000 XP")
        case .perfect: return T("Hatasız bir ders", "A lesson with no mistakes")
        case .perfect10: return T("10 hatasız ders", "10 flawless lessons")
        case .tutor20: return T("Sohbet partnerine 20 mesaj", "20 messages to your tutor")
        case .writer5: return T("5 yazma görevi", "5 writing tasks")
        case .speaker20: return T("20 konuşma alıştırması", "20 speaking exercises")
        case .lessons25: return T("25 ders tamamla", "Complete 25 lessons")
        }
    }

    func isUnlocked(by p: LearningProgress) -> Bool {
        switch self {
        case .firstLesson: return p.lessonsCompleted >= 1
        case .streak3: return p.bestStreak >= 3
        case .streak7: return p.bestStreak >= 7
        case .streak30: return p.bestStreak >= 30
        case .streak100: return p.bestStreak >= 100
        case .xp500: return p.totalXP >= 500
        case .xp2000: return p.totalXP >= 2000
        case .perfect: return p.perfectLessons >= 1
        case .perfect10: return p.perfectLessons >= 10
        case .tutor20: return p.tutorMessages >= 20
        case .writer5: return p.writingsDone >= 5
        case .speaker20: return p.speakingDone >= 20
        case .lessons25: return p.lessonsCompleted >= 25
        }
    }
}

enum LevelSystem {
    /// 0 XP → 1, 50 → 2, 200 → 3, 450 → 4, 800 → 5 ...
    static func level(for xp: Int) -> Int { Int((Double(xp) / 50.0).squareRoot()) + 1 }
    static func xpForLevel(_ level: Int) -> Int { 50 * (level - 1) * (level - 1) }
    static func progress(for xp: Int) -> Double {
        let l = level(for: xp)
        let lo = xpForLevel(l), hi = xpForLevel(l + 1)
        return Double(xp - lo) / Double(max(1, hi - lo))
    }
}

/// Yapay zekâ yokken veya ek olarak kullanılan yerel motivasyon cümleleri
enum MotivationLibrary {
    static func daily(for p: UserProfile) -> String {
        let lang = p.target.localizedName
        let options: [String]
        switch p.goal {
        case .travel:
            options = [T("✈️ Her ders, yolculuğunda bir derdi daha azaltıyor. Bugün de bir adım!", "✈️ Every lesson removes one more worry from your trip. One more step today!"),
                       T("🧳 Bavul hazır değil ama \(lang)n hazır olacak!", "🧳 Your suitcase may not be ready, but your \(lang) will be!")]
        case .career:
            options = [T("💼 Bir sonraki toplantında fark yaratacak cümleler bugün öğreniliyor.", "💼 The sentences that'll make a difference in your next meeting are learned today."),
                       T("📈 Kariyerine en iyi yatırım: günde \(p.dailyMinutes) dakika.", "📈 Best investment in your career: \(p.dailyMinutes) minutes a day.")]
        case .exam:
            options = [T("🎯 Sınav günü, bugünkü küçük çalışmalarının toplamı olacak.", "🎯 Exam day will be the sum of today's small efforts."),
                       T("📝 Bir gün daha = bir puan daha. Devam!", "📝 One more day = one more point. Keep going!")]
        case .relocation:
            options = [T("🏡 Yeni evinde kendini evinde hissetmek dille başlar.", "🏡 Feeling at home in your new home starts with the language."),
                       T("🗝️ Her kelime yeni hayatının bir anahtarı.", "🗝️ Every word is a key to your new life.")]
        case .education:
            options = [T("📚 Bugünkü ders, yarınki derslerini kolaylaştıracak.", "📚 Today's lesson makes tomorrow's classes easier."),
                       T("🎓 Akademik başarı tutarlılıkla gelir. Hadi!", "🎓 Academic success comes from consistency. Let's go!")]
        case .relationships:
            options = [T("❤️ Sevdiklerinle onların dilinde konuşmak paha biçilmez.", "❤️ Speaking to loved ones in their language is priceless."),
                       T("🤗 Bugün öğreneceğin bir cümle birini gülümsetebilir.", "🤗 A sentence you learn today could make someone smile.")]
        case .culture:
            options = [T("🎬 Altyazısız izleyeceğin o güne bir ders daha yaklaş.", "🎬 Get one lesson closer to watching without subtitles."),
                       T("🎵 Şarkıların sözlerini anlamaya başladığında bize teşekkür edersin.", "🎵 You'll thank us when you understand the lyrics.")]
        case .personal:
            options = [T("🧠 Beynin için bugünün egzersizi hazır!", "🧠 Today's workout for your brain is ready!"),
                       T("🌱 Küçük adımlar, büyük değişim. Bugün de devam.", "🌱 Small steps, big change. Keep going today.")]
        }
        return options.randomElement() ?? options[0]
    }

    static func afterLesson(accuracy: Double, goal: LearningGoal) -> String {
        if accuracy >= 0.95 { return T("Kusursuz! Bu tempoyla hedefine erkenden ulaşacaksın. 🌟", "Flawless! At this pace you'll reach your goal early. 🌟") }
        if accuracy >= 0.75 { return T("Harika iş! \(goal.title) hedefine bir adım daha yaklaştın. 💪", "Great job! One step closer to your \(goal.title) goal. 💪") }
        if accuracy >= 0.5 { return T("İyi gidiyorsun! Hatalar öğrenmenin ta kendisi — onları tekrar edeceğiz. 🙌", "Doing well! Mistakes are how you learn — we'll review them. 🙌") }
        return T("Zor bir dersti ama bıraktın mı? Hayır! Yarın daha kolay gelecek. 🔥", "Tough one, but did you quit? No! It'll feel easier tomorrow. 🔥")
    }
}

// MARK: - Esnek çözümleme (web belgesinde eksik alanlar olabilir)

extension DayLog {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(xp: c.value(.xp, 0), seconds: c.value(.seconds, 0), lessons: c.value(.lessons, 0), sk: c.value(.sk, [String: Int]()))
    }
}

extension LearningProgress {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        totalXP = c.value(.totalXP, 0); gems = c.value(.gems, 50); streak = c.value(.streak, 0)
        bestStreak = c.value(.bestStreak, 0); lastGoalDay = c.value(.lastGoalDay, String?.none)
        streakFreezes = c.value(.streakFreezes, 1); days = c.value(.days, [String: DayLog]())
        achievements = c.value(.achievements, [String]()); recentMistakes = c.value(.recentMistakes, [String]())
        tutorMessages = c.value(.tutorMessages, 0); writingsDone = c.value(.writingsDone, 0)
        speakingDone = c.value(.speakingDone, 0); perfectLessons = c.value(.perfectLessons, 0)
        lessonsCompleted = c.value(.lessonsCompleted, 0); motivationDay = c.value(.motivationDay, String?.none)
        motivationText = c.value(.motivationText, String?.none)
    }
}
