import Foundation

// MARK: - Uygulama (arayüz) dili

enum AppLanguage: String, Codable, CaseIterable, Identifiable {
    case turkish = "tr"
    case english = "en"

    var id: String { rawValue }
    var nativeName: String { self == .turkish ? "Türkçe" : "English" }
    var flag: String { self == .turkish ? "🇹🇷" : "🇬🇧" }
    var englishName: String { self == .turkish ? "Turkish" : "English" }

    /// Bu arayüz diliyle öğrenilebilecek diller
    var learnableLanguages: [TargetLanguage] {
        switch self {
        case .turkish: return [.english, .french, .italian, .spanish, .russian]
        case .english: return [.turkish, .french, .italian, .spanish, .russian]
        }
    }
}

// MARK: - Öğrenilen dil

enum TargetLanguage: String, Codable, CaseIterable, Identifiable {
    case english = "en", turkish = "tr", french = "fr", italian = "it", spanish = "es", russian = "ru"

    var id: String { rawValue }

    var flag: String {
        switch self {
        case .english: return "🇬🇧"
        case .turkish: return "🇹🇷"
        case .french: return "🇫🇷"
        case .italian: return "🇮🇹"
        case .spanish: return "🇪🇸"
        case .russian: return "🇷🇺"
        }
    }

    var localizedName: String {
        switch self {
        case .english: return T("İngilizce", "English")
        case .turkish: return T("Türkçe", "Turkish")
        case .french: return T("Fransızca", "French")
        case .italian: return T("İtalyanca", "Italian")
        case .spanish: return T("İspanyolca", "Spanish")
        case .russian: return T("Rusça", "Russian")
        }
    }

    var englishName: String {
        switch self {
        case .english: return "English"
        case .turkish: return "Turkish"
        case .french: return "French"
        case .italian: return "Italian"
        case .spanish: return "Spanish"
        case .russian: return "Russian"
        }
    }

    var nativeName: String {
        switch self {
        case .english: return "English"
        case .turkish: return "Türkçe"
        case .french: return "Français"
        case .italian: return "Italiano"
        case .spanish: return "Español"
        case .russian: return "Русский"
        }
    }

    /// TTS ve konuşma tanıma için yerel ayar
    var speechLocale: String {
        switch self {
        case .english: return "en-US"
        case .turkish: return "tr-TR"
        case .french: return "fr-FR"
        case .italian: return "it-IT"
        case .spanish: return "es-ES"
        case .russian: return "ru-RU"
        }
    }

    /// Latin olmayan alfabe: Latin harfleriyle gösterim ve yazım sunulur
    var usesCyrillic: Bool { self == .russian }

    var hello: String {
        switch self {
        case .english: return "Hello!"
        case .turkish: return "Merhaba!"
        case .french: return "Bonjour !"
        case .italian: return "Ciao!"
        case .spanish: return "¡Hola!"
        case .russian: return "Привет!"
        }
    }
}

// MARK: - Latin harfleriyle yazım (Kiril → Latin)

enum TranslitMode: String, Codable, CaseIterable, Identifiable {
    /// Asıl yazı + altında Latin
    case both
    /// Yalnızca Latin harfleri
    case latin
    case off

    var id: String { rawValue }
    var title: String {
        switch self {
        case .both: return T("İkisi", "Both")
        case .latin: return T("Latin", "Latin")
        case .off: return T("Kapalı", "Off")
        }
    }
}

enum Translit {
    private static let map: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "yo", "ж": "zh", "з": "z", "и": "i", "й": "y",
        "к": "k", "л": "l", "м": "m", "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u", "ф": "f",
        "х": "kh", "ц": "ts", "ч": "ch", "ш": "sh", "щ": "shch", "ъ": "", "ы": "y", "ь": "'", "э": "e", "ю": "yu", "я": "ya"
    ]

    static func hasCyrillic(_ s: String) -> Bool {
        s.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
    }

    /// "Привет" → "Privet" (web sürümüyle aynı tablo)
    static func latin(_ s: String) -> String {
        guard hasCyrillic(s) else { return s }
        var out = ""
        for ch in s {
            let lower = ch.lowercased().first ?? ch
            guard let r = map[lower] else { out.append(ch); continue }
            if ch != lower, let first = r.first {
                out += first.uppercased() + r.dropFirst()
            } else {
                out += r
            }
        }
        return out
    }
}

// MARK: - Öğrenme amacı

enum LearningGoal: String, Codable, CaseIterable, Identifiable {
    case travel, career, exam, relocation, education, relationships, culture, personal

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .travel: return "airplane"
        case .career: return "briefcase.fill"
        case .exam: return "graduationcap.fill"
        case .relocation: return "house.fill"
        case .education: return "books.vertical.fill"
        case .relationships: return "heart.fill"
        case .culture: return "film.fill"
        case .personal: return "brain.head.profile"
        }
    }

    var title: String {
        switch self {
        case .travel: return T("Seyahat", "Travel")
        case .career: return T("İş & Kariyer", "Work & Career")
        case .exam: return T("Sınava hazırlık", "Exam prep")
        case .relocation: return T("Yurt dışına taşınma", "Moving abroad")
        case .education: return T("Okul / Üniversite", "School / University")
        case .relationships: return T("Aile, partner, arkadaşlar", "Family, partner, friends")
        case .culture: return T("Film, müzik, kitap", "Movies, music, books")
        case .personal: return T("Kişisel gelişim", "Personal growth")
        }
    }

    var subtitle: String {
        switch self {
        case .travel: return T("Gezerken rahatça iletişim kur", "Get around with confidence")
        case .career: return T("Toplantı, e-posta, mülakat", "Meetings, emails, interviews")
        case .exam: return T("IELTS, TOEFL, DELF, DELE, YDS…", "IELTS, TOEFL, DELF, DELE…")
        case .relocation: return T("Günlük yaşam, resmi işler, komşular", "Daily life, paperwork, neighbours")
        case .education: return T("Derslerde ve akademik metinlerde başarı", "Succeed in classes and academic texts")
        case .relationships: return T("Sevdiklerinle onların dilinde konuş", "Talk to loved ones in their language")
        case .culture: return T("Altyazısız izle, orijinalinden oku", "Watch without subtitles, read originals")
        case .personal: return T("Beyin egzersizi ve yeni bir beceri", "Brain training and a new skill")
        }
    }

    /// Yapay zekâ istemleri için İngilizce açıklama
    var promptDescription: String {
        switch self {
        case .travel: return "Travel: getting around, hotels, restaurants, transport, asking for help, small talk with locals."
        case .career: return "Work & career: meetings, emails, presentations, job interviews, professional small talk."
        case .exam: return "Passing a standardized language exam (e.g. IELTS/TOEFL/DELF/DELE/TORFL): exam task types, accuracy, academic vocabulary."
        case .relocation: return "Moving to a country where the language is spoken: daily life, bureaucracy, renting, doctors, neighbours, shopping."
        case .education: return "Studying at school/university in the language: lectures, academic reading and writing, discussions."
        case .relationships: return "Communicating with a partner, family or friends: emotions, daily conversation, family events, informal speech."
        case .culture: return "Enjoying culture: films, series, music, books, internet content; understanding natural, informal language."
        case .personal: return "Personal growth and brain training: broad everyday language, steady progress, fun topics."
        }
    }

    /// Yedek (çevrimdışı) plan için konular
    var coreTopics: [String] {
        switch self {
        case .travel: return ["Greetings and introductions", "At the airport and hotel", "Ordering food and drinks", "Asking for directions and transport", "Shopping and bargaining", "Emergencies and help"]
        case .career: return ["Introducing yourself professionally", "Writing work emails", "Meetings and opinions", "Phone and video calls", "Job interview", "Presenting results"]
        case .exam: return ["Exam format and core grammar", "Reading strategies", "Essay structure", "Speaking task practice", "Academic vocabulary", "Listening for detail"]
        case .relocation: return ["Settling in and introductions", "Renting a flat", "At the doctor", "Bank and paperwork", "Supermarket and services", "Talking with neighbours"]
        case .education: return ["Classroom language", "Understanding lectures", "Academic reading", "Writing summaries", "Group discussions", "Presentations"]
        case .relationships: return ["Talking about yourself and family", "Feelings and emotions", "Daily routines together", "Making plans", "Family celebrations", "Resolving misunderstandings"]
        case .culture: return ["Talking about films and series", "Music and lyrics", "Books and stories", "Slang and informal speech", "Social media language", "Reviews and opinions"]
        case .personal: return ["Everyday basics", "Hobbies and free time", "Food and cooking", "Weather and seasons", "Stories in the past", "Plans and dreams"]
        }
    }
}

// MARK: - Beceriler

enum Skill: String, Codable, CaseIterable, Identifiable {
    case speaking, writing, reading, grammar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .speaking: return T("Konuşma", "Speaking")
        case .writing: return T("Yazma", "Writing")
        case .reading: return T("Okuma", "Reading")
        case .grammar: return T("Gramer", "Grammar")
        }
    }

    var subtitle: String {
        switch self {
        case .speaking: return T("Telaffuz, dinleme ve sohbet", "Pronunciation, listening, conversation")
        case .writing: return T("Cümle kurma, mesaj ve metin yazma", "Building sentences, messages, texts")
        case .reading: return T("Metinleri anlama, kelime hazinesi", "Understanding texts, vocabulary")
        case .grammar: return T("Kurallar ve doğru yapı", "Rules and correct structure")
        }
    }

    var icon: String {
        switch self {
        case .speaking: return "mic.fill"
        case .writing: return "pencil.line"
        case .reading: return "book.fill"
        case .grammar: return "text.book.closed.fill"
        }
    }
}

// MARK: - Seviye

enum ProficiencyLevel: String, Codable, CaseIterable, Identifiable {
    case beginner, a1, a2, b1, b2, c1

    var id: String { rawValue }

    var cefr: String {
        switch self {
        case .beginner: return "A0"
        case .a1: return "A1"
        case .a2: return "A2"
        case .b1: return "B1"
        case .b2: return "B2"
        case .c1: return "C1"
        }
    }

    var title: String {
        switch self {
        case .beginner: return T("Sıfırdan başlıyorum", "Complete beginner")
        case .a1: return T("Birkaç kelime biliyorum", "I know a few words")
        case .a2: return T("Basit cümleler kurabiliyorum", "I can make simple sentences")
        case .b1: return T("Günlük konuları konuşabiliyorum", "I can talk about everyday topics")
        case .b2: return T("Rahatça iletişim kuruyorum", "I communicate comfortably")
        case .c1: return T("İleri seviyeyim, cilalamak istiyorum", "Advanced, want to polish")
        }
    }

    var englishDescription: String {
        switch self {
        case .beginner: return "absolute beginner, knows nothing yet"
        case .a1: return "knows some words and very basic phrases"
        case .a2: return "can form simple sentences about familiar topics"
        case .b1: return "can handle everyday conversations"
        case .b2: return "communicates fluently on most topics"
        case .c1: return "advanced, wants nuance and precision"
        }
    }
}

// MARK: - Uygulama kısıtlama modu

enum RestrictionMode: String, Codable, CaseIterable, Identifiable {
    /// Belirlenen saate kadar hedef tamamlanmazsa uygulamalar kilitlenir
    case deadline
    /// Gün başından itibaren kilitli, hedef tamamlanınca açılır
    case strict

    var id: String { rawValue }

    var title: String {
        switch self {
        case .deadline: return T("Son saat modu", "Deadline mode")
        case .strict: return T("Sıkı mod", "Strict mode")
        }
    }

    var subtitle: String {
        switch self {
        case .deadline: return T("Seçtiğin saate kadar dersini yapmadıysan uygulamalar kilitlenir.", "If you haven't done your lesson by the chosen time, apps get locked.")
        case .strict: return T("Uygulamalar her sabah kilitli başlar, günlük hedefini tamamlayınca açılır.", "Apps start locked every morning and unlock once you hit your daily goal.")
        }
    }
}
