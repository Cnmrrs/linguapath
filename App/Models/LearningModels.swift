import Foundation
import CryptoKit

// MARK: - Kullanıcı profili

/// Öğrenilen dillerden biri ve o dildeki seviye
struct LanguageEntry: Codable, Equatable, Hashable, Identifiable {
    var code: TargetLanguage
    var level: ProficiencyLevel
    var id: String { code.rawValue }
}

struct UserProfile: Codable, Equatable {
    var name: String = ""
    var appLanguage: AppLanguage
    /// Aktif dil
    var target: TargetLanguage
    var goal: LearningGoal
    var goalDetails: String = ""
    var skills: [Skill]
    var level: ProficiencyLevel
    var dailyMinutes: Int = 10
    var reminderHour: Int = 19
    var reminderMinute: Int = 0
    var aiProvider: AIProviderKind = .claude
    var aiModel: String = AIProviderKind.claude.defaultModel
    /// Öğrenilen tüm diller (aktif dil dahil)
    var languages: [LanguageEntry] = []
    /// Kiril alfabesi için Latin harfleriyle gösterim
    var translit: TranslitMode = .both

    /// Latin harfleri bu dil için açık mı?
    var latinOn: Bool { target.usesCyrillic && translit != .off }

    /// `languages` boşsa aktif dili ekler, aktif dilin seviyesini eşitler
    mutating func normalizeLanguages() {
        if languages.isEmpty { languages = [LanguageEntry(code: target, level: level)] }
        if let i = languages.firstIndex(where: { $0.code == target }) { languages[i].level = level }
        else { languages.insert(LanguageEntry(code: target, level: level), at: 0) }
    }
}

// MARK: - Çalışma planı

struct StudyPlan: Codable, Equatable {
    var title: String
    var summary: String
    var weeklyFocus: [String]
    var units: [PlanUnit]
    var createdAt: Date = Date()
}

struct PlanUnit: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var description: String
    var lessons: [LessonSpec]
}

struct LessonSpec: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var skill: Skill
    var topic: String
    var objectives: [String]
    var estimatedMinutes: Int
    var completed: Bool = false
    var bestScore: Int? = nil
    /// Plan dışı hızlı pratik dersi mi?
    var isAdHoc: Bool = false

    static func quickPractice(skill: Skill, profile: UserProfile) -> LessonSpec {
        LessonSpec(
            title: T("Hızlı \(skill.title) pratiği", "Quick \(skill.title) practice"),
            skill: skill,
            topic: "Quick \(skill.rawValue) practice with fresh, varied content tied to the learner's goal (\(profile.goal.rawValue)).",
            objectives: [],
            estimatedMinutes: max(5, profile.dailyMinutes / 2),
            isAdHoc: true
        )
    }

    static func review(mistakes: [String], profile: UserProfile) -> LessonSpec {
        LessonSpec(
            title: T("Hatalarını tekrar et", "Review your mistakes"),
            skill: profile.skills.contains(.grammar) ? .grammar : (profile.skills.first ?? .grammar),
            topic: "Targeted review of the learner's recent mistakes. Re-practise each of these with new examples: " + mistakes.prefix(12).joined(separator: " | "),
            objectives: [],
            estimatedMinutes: max(5, profile.dailyMinutes / 2),
            isAdHoc: true
        )
    }
}

// MARK: - Yapay zekâdan gelen plan (DTO)

struct PlanDTO: Decodable {
    var title: String
    var summary: String?
    var weeklyFocus: [String]?
    var units: [UnitDTO]

    func toPlan(profile: UserProfile) -> StudyPlan {
        StudyPlan(title: title, summary: summary ?? "", weeklyFocus: weeklyFocus ?? [], units: units.map { $0.toUnit(profile: profile) })
    }
}

struct UnitsDTO: Decodable {
    var units: [UnitDTO]
}

struct UnitDTO: Decodable {
    var title: String
    var description: String?
    var lessons: [LessonDTO]

    func toUnit(profile: UserProfile) -> PlanUnit {
        PlanUnit(title: title, description: description ?? "", lessons: lessons.map { $0.toSpec(profile: profile) })
    }
}

struct LessonDTO: Decodable {
    var title: String
    var skill: String?
    var topic: String?
    var objectives: [String]?
    var estimatedMinutes: Int?

    func toSpec(profile: UserProfile) -> LessonSpec {
        let parsed = Skill(rawValue: (skill ?? "").lowercased().trimmingCharacters(in: .whitespaces))
        return LessonSpec(
            title: title,
            skill: parsed ?? profile.skills.first ?? .grammar,
            topic: topic ?? title,
            objectives: objectives ?? [],
            estimatedMinutes: min(30, max(5, estimatedMinutes ?? profile.dailyMinutes))
        )
    }
}

// MARK: - Ders içeriği

enum ExerciseKind: String, Codable, CaseIterable {
    case learn, grammarTip, multipleChoice, translate, fillBlank, reorder, reading, listening, speaking, writing

    /// "multiple_choice", "Multiple Choice" gibi varyasyonları da tanı
    static func parse(_ raw: String) -> ExerciseKind? {
        let key = raw.lowercased().filter { $0.isLetter }
        return allCases.first { $0.rawValue.lowercased() == key }
    }
}

struct ReadingQuestion: Codable, Hashable {
    var question: String
    var options: [String]
    var answer: String
}

struct VocabItem: Codable, Hashable {
    var word: String
    var meaning: String
    var example: String?
}

struct Exercise: Decodable, Identifiable {
    var id = UUID()
    var type: ExerciseKind
    var instruction: String
    var prompt: String
    var options: [String]?
    var answer: String?
    var acceptableAnswers: [String]?
    var words: [String]?
    var passage: String?
    var questions: [ReadingQuestion]?
    var explanation: String?
    // "learn" (öğretici kart)
    var word: String?
    var meaning: String?
    var example: String?
    var exampleMeaning: String?
    var note: String?

    /// Öğretici kart mı (kontrol edilmez, puanlanmaz)?
    var isTeaching: Bool { type == .learn || type == .grammarTip }

    private enum CodingKeys: String, CodingKey {
        case type, instruction, prompt, options, answer, acceptableAnswers, words, passage, questions, explanation
        case word, meaning, example, exampleMeaning, note
    }

    /// Yapay zekâ "learn" kartı üretmediğinde kelime listesinden öğretici kart
    init(learn v: VocabItem) {
        type = .learn
        instruction = ""
        prompt = ""
        word = v.word
        meaning = v.meaning
        example = v.example
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawType = try c.decode(String.self, forKey: .type)
        guard let kind = ExerciseKind.parse(rawType) else {
            throw DecodingError.dataCorruptedError(forKey: .type, in: c, debugDescription: "Unknown type \(rawType)")
        }
        type = kind
        instruction = try c.decodeIfPresent(String.self, forKey: .instruction) ?? ""
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        options = try c.decodeIfPresent([String].self, forKey: .options)
        answer = try c.decodeIfPresent(String.self, forKey: .answer)
        acceptableAnswers = try c.decodeIfPresent([String].self, forKey: .acceptableAnswers)
        words = try c.decodeIfPresent([String].self, forKey: .words)
        passage = try c.decodeIfPresent(String.self, forKey: .passage)
        questions = try c.decodeIfPresent([ReadingQuestion].self, forKey: .questions)
        explanation = try c.decodeIfPresent(String.self, forKey: .explanation)
        word = try? c.decodeIfPresent(String.self, forKey: .word)
        meaning = try? c.decodeIfPresent(String.self, forKey: .meaning)
        example = try? c.decodeIfPresent(String.self, forKey: .example)
        exampleMeaning = try? c.decodeIfPresent(String.self, forKey: .exampleMeaning)
        note = try? c.decodeIfPresent(String.self, forKey: .note)
    }

    /// Hata tekrarı için kısa özet (İngilizce/hedef dil karışık olabilir; yalnızca yapay zekâya gider)
    var mistakeSummary: String {
        let ans = answer ?? ""
        return "\(type.rawValue): \(prompt.prefix(80)) → \(ans.prefix(80))"
    }

    /// Bu egzersiz geçerli mi (gerekli alanlar dolu mu)?
    var isValid: Bool {
        switch type {
        case .learn: return !(word ?? "").isEmpty && !(meaning ?? "").isEmpty
        case .grammarTip: return !prompt.isEmpty
        case .multipleChoice: return (options?.count ?? 0) >= 2 && answer != nil
        case .fillBlank, .translate, .listening, .speaking: return answer != nil && !prompt.isEmpty
        case .reorder: return answer != nil && !(words ?? []).isEmpty
        case .reading: return passage != nil && !(questions ?? []).isEmpty
        case .writing: return !prompt.isEmpty
        }
    }
}

/// Bozuk tek bir öğe tüm dersi düşürmesin diye
struct FailableDecodable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

struct LessonContent: Decodable {
    var intro: String
    var vocabulary: [VocabItem]
    var exercises: [Exercise]

    private enum CodingKeys: String, CodingKey { case intro, vocabulary, exercises }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        intro = try c.decodeIfPresent(String.self, forKey: .intro) ?? ""
        vocabulary = (try? c.decodeIfPresent([VocabItem].self, forKey: .vocabulary)) ?? []
        let raw = try c.decodeIfPresent([FailableDecodable<Exercise>].self, forKey: .exercises) ?? []
        exercises = raw.compactMap { $0.value }.filter { $0.isValid }
        // Önce öğret, sonra sor: model öğretici kart üretmediyse kelimeleri başa koy
        if !exercises.isEmpty, !exercises.contains(where: { $0.type == .learn }), !vocabulary.isEmpty {
            exercises.insert(contentsOf: vocabulary.map { Exercise(learn: $0) }, at: 0)
        }
    }
}

// MARK: - Değerlendirme ve sohbet

struct AIFeedback: Decodable {
    var correct: Bool
    var score: Int?
    var feedback: String?
    var corrected: String?

    private enum CodingKeys: String, CodingKey { case correct, score, feedback, corrected }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        correct = (try? c.decode(Bool.self, forKey: .correct)) ?? false
        if let i = try? c.decode(Int.self, forKey: .score) { score = i }
        else if let d = try? c.decode(Double.self, forKey: .score) { score = Int(d) }
        else { score = nil }
        feedback = try? c.decode(String.self, forKey: .feedback)
        corrected = try? c.decode(String.self, forKey: .corrected)
    }
}

struct TutorTurn: Decodable {
    var reply: String
    var translation: String?
    var correction: String?
}

struct TutorScenario: Identifiable, Hashable {
    var id: String
    var emoji: String
    var title: String
    /// İngilizce rol yapma talimatı
    var setup: String

    static func free() -> TutorScenario {
        TutorScenario(id: "free", emoji: "💬", title: T("Serbest sohbet", "Free conversation"),
                      setup: "Free, friendly conversation. Ask the learner about their life, interests and their reason for learning, and keep it engaging.")
    }

    static func scenarios(for goal: LearningGoal) -> [TutorScenario] {
        switch goal {
        case .travel:
            return [
                .init(id: "hotel", emoji: "🏨", title: T("Otelde check-in", "Hotel check-in"), setup: "You are a hotel receptionist. The learner is checking in."),
                .init(id: "cafe", emoji: "☕️", title: T("Kafede sipariş", "Ordering at a café"), setup: "You are a waiter in a café. Take the learner's order and chat a bit."),
                .init(id: "directions", emoji: "🗺️", title: T("Yol tarifi sorma", "Asking for directions"), setup: "You are a local on the street. The learner is lost and asks for directions."),
                .init(id: "market", emoji: "🛍️", title: T("Pazarda alışveriş", "Shopping at a market"), setup: "You are a market vendor. The learner wants to buy things and maybe bargain.")
            ]
        case .career:
            return [
                .init(id: "interview", emoji: "💼", title: T("İş mülakatı", "Job interview"), setup: "You are an interviewer conducting a job interview for a role the learner wants."),
                .init(id: "meeting", emoji: "📊", title: T("Ekip toplantısı", "Team meeting"), setup: "You are a colleague in a team meeting discussing a project status."),
                .init(id: "smalltalk", emoji: "🤝", title: T("Ofiste sohbet", "Office small talk"), setup: "You are a friendly coworker making small talk at the coffee machine."),
                .init(id: "client", emoji: "📞", title: T("Müşteri görüşmesi", "Client call"), setup: "You are a client on a phone call discussing requirements and a deadline.")
            ]
        case .exam:
            return [
                .init(id: "speakingtest", emoji: "🎓", title: T("Sözlü sınav provası", "Speaking test mock"), setup: "You are an official language examiner running a speaking test part 1 and part 2 style questions. Ask one question at a time."),
                .init(id: "opinion", emoji: "🧠", title: T("Fikir savunma", "Defending an opinion"), setup: "You are an examiner asking the learner to give and justify opinions on social topics."),
                .init(id: "describe", emoji: "🖼️", title: T("Betimleme", "Describing"), setup: "You ask the learner to describe places, people, experiences in detail, as in a speaking exam.")
            ]
        case .relocation:
            return [
                .init(id: "flat", emoji: "🏠", title: T("Ev kiralama", "Renting a flat"), setup: "You are a landlord showing a flat to the learner."),
                .init(id: "doctor", emoji: "🩺", title: T("Doktorda", "At the doctor"), setup: "You are a doctor; the learner describes symptoms."),
                .init(id: "neighbour", emoji: "👋", title: T("Yeni komşu", "New neighbour"), setup: "You are a friendly neighbour meeting the learner who just moved in."),
                .init(id: "office", emoji: "🏛️", title: T("Resmi daire", "Government office"), setup: "You are a clerk at a registration office helping with paperwork.")
            ]
        case .education:
            return [
                .init(id: "professor", emoji: "👩‍🏫", title: T("Hocayla görüşme", "Talking to a professor"), setup: "You are a university professor during office hours."),
                .init(id: "classmate", emoji: "🎒", title: T("Sınıf arkadaşı", "Classmate"), setup: "You are a classmate planning a group project with the learner."),
                .init(id: "seminar", emoji: "📚", title: T("Seminer tartışması", "Seminar discussion"), setup: "You lead a seminar discussion and ask the learner for their views on a reading.")
            ]
        case .relationships:
            return [
                .init(id: "family", emoji: "👨‍👩‍👧", title: T("Aile yemeği", "Family dinner"), setup: "You are a member of the learner's partner's family at a dinner, curious and warm."),
                .init(id: "partner", emoji: "❤️", title: T("Partnerle sohbet", "Chat with partner"), setup: "You are the learner's partner chatting about the day and making weekend plans."),
                .init(id: "friend", emoji: "🎉", title: T("Arkadaş buluşması", "Meeting friends"), setup: "You are a new friend at a party, casual and informal.")
            ]
        case .culture:
            return [
                .init(id: "movie", emoji: "🎬", title: T("Film sohbeti", "Talking movies"), setup: "You are a film fan discussing favourite films and series with the learner."),
                .init(id: "music", emoji: "🎵", title: T("Müzik", "Music"), setup: "You are a music lover talking about artists, songs and concerts."),
                .init(id: "book", emoji: "📖", title: T("Kitap kulübü", "Book club"), setup: "You run a book club and ask the learner about books they like.")
            ]
        case .personal:
            return [
                .init(id: "hobbies", emoji: "🎨", title: T("Hobiler", "Hobbies"), setup: "You chat about hobbies and free time."),
                .init(id: "food", emoji: "🍝", title: T("Yemek & tarifler", "Food & recipes"), setup: "You are a chef friend talking about food and recipes."),
                .init(id: "dreams", emoji: "🌟", title: T("Hayaller & planlar", "Dreams & plans"), setup: "You talk about the learner's dreams, plans and goals.")
            ]
        }
    }
}

// MARK: - Esnek çözümleme (web sürümüyle aynı Firestore belgesini paylaşmak için)
// Web eksik alan gönderebilir ve kimlikleri UUID olmayabilir; bu yüzden her alan isteğe bağlı okunur.


extension KeyedDecodingContainer {
    func flexibleUUID(_ key: Key) -> UUID {
        guard let raw = try? decodeIfPresent(String.self, forKey: key) else { return UUID() }
        if let id = UUID(uuidString: raw) { return id }
        // UUID olmayan kimlikten (ör. web'in eski kısa kimlikleri) her seferinde aynı UUID'yi türet
        var bytes = Array(SHA256.hash(data: Data(raw.utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        bytes[8] = (bytes[8] & 0x3F) | 0x80
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }
    func value<T: Decodable>(_ key: Key, _ fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
}

extension UserProfile {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let app = c.value(.appLanguage, AppLanguage.turkish)
        self.init(name: c.value(.name, ""),
                  appLanguage: app,
                  target: c.value(.target, app.learnableLanguages.first ?? .english),
                  goal: c.value(.goal, LearningGoal.personal),
                  goalDetails: c.value(.goalDetails, ""),
                  skills: ((try? c.decodeIfPresent([String].self, forKey: .skills)) ?? nil)?.compactMap(Skill.init(rawValue:)) ?? Skill.allCases,
                  level: c.value(.level, ProficiencyLevel.beginner),
                  dailyMinutes: c.value(.dailyMinutes, 10),
                  reminderHour: c.value(.reminderHour, 19),
                  reminderMinute: c.value(.reminderMinute, 0),
                  aiProvider: c.value(.aiProvider, AIProviderKind.claude),
                  aiModel: c.value(.aiModel, AIProviderKind.claude.defaultModel),
                  languages: ((try? c.decodeIfPresent([FailableDecodable<LanguageEntry>].self, forKey: .languages)) ?? nil)?.compactMap { $0.value } ?? [],
                  translit: c.value(.translit, TranslitMode.both))
        normalizeLanguages()
    }
}

extension StudyPlan {
    enum CodingKeys: String, CodingKey { case title, summary, weeklyFocus, units, createdAt }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(title: c.value(.title, ""), summary: c.value(.summary, ""),
                  weeklyFocus: c.value(.weeklyFocus, [String]()), units: c.value(.units, [PlanUnit]()))
        // Web: Unix milisaniye. Eski yerel dosya: referans tarihinden saniye.
        if let n = try? c.decodeIfPresent(Double.self, forKey: .createdAt) {
            createdAt = n > 100_000_000_000 ? Date(timeIntervalSince1970: n / 1000) : Date(timeIntervalSinceReferenceDate: n)
        }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(title, forKey: .title)
        try c.encode(summary, forKey: .summary)
        try c.encode(weeklyFocus, forKey: .weeklyFocus)
        try c.encode(units, forKey: .units)
        try c.encode((createdAt.timeIntervalSince1970 * 1000).rounded(), forKey: .createdAt)
    }
}

extension PlanUnit {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: c.flexibleUUID(.id), title: c.value(.title, ""), description: c.value(.description, ""),
                  lessons: c.value(.lessons, [LessonSpec]()))
    }
}

extension LessonSpec {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: c.flexibleUUID(.id), title: c.value(.title, ""), skill: c.value(.skill, Skill.reading),
                  topic: c.value(.topic, ""), objectives: c.value(.objectives, [String]()),
                  estimatedMinutes: c.value(.estimatedMinutes, 5), completed: c.value(.completed, false),
                  bestScore: c.value(.bestScore, Int?.none), isAdHoc: c.value(.isAdHoc, false))
    }
}
