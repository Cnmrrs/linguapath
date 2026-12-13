import AppIntents
import Foundation

// MARK: - Siri / Kestirmeler

struct StartLessonIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Today's Lesson"
    static var description = IntentDescription("Opens LinguaPath and starts your next personalized lesson.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.pending = .lesson
        return .result()
    }
}

struct PracticeSpeakingIntent: AppIntent {
    static var title: LocalizedStringResource = "Practice Speaking"
    static var description = IntentDescription("Opens a conversation with your AI language partner.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.pending = .tutor
        return .result()
    }
}

struct StreakStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Check My Streak"
    static var description = IntentDescription("Tells you your current streak and how much is left for today's goal.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = SharedStore.shared.snapshot
        let now = Date()
        let streak = s.displayedStreak(on: now)
        let left = max(0, s.dailyMinutesGoal - s.minutes(on: now))
        let text: String
        if s.goalMet(on: now) {
            text = T("🔥 \(streak) günlük serin var ve bugünkü hedefini tamamladın. Harikasın!",
                     "🔥 You're on a \(streak)-day streak and today's goal is done. Amazing!")
        } else if streak > 0 {
            text = T("🔥 \(streak) günlük serin var. Bugünkü hedefine \(left) dakika kaldı. Hadi, kaybetme!",
                     "🔥 You're on a \(streak)-day streak. \(left) minutes left for today's goal. Don't lose it!")
        } else {
            text = T("Henüz aktif bir serin yok. Bugün \(s.dailyMinutesGoal) dakikalık bir dersle başlayalım mı?",
                     "No active streak yet. Shall we start one with a \(s.dailyMinutesGoal)-minute lesson today?")
        }
        return .result(dialog: IntentDialog(stringLiteral: text))
    }
}

struct WordOfTheDayIntent: AppIntent {
    static var title: LocalizedStringResource = "Word of the Day"
    static var description = IntentDescription("Tells you a word from your latest lesson.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let s = SharedStore.shared.snapshot
        guard !s.word.isEmpty else {
            return .result(dialog: IntentDialog(stringLiteral: T("Önce bir ders yap, sana günün kelimesini söyleyeyim!", "Do a lesson first and I'll give you a word of the day!")))
        }
        let example = s.wordExample.isEmpty ? "" : T(" Örnek: \(s.wordExample)", " Example: \(s.wordExample)")
        return .result(dialog: IntentDialog(stringLiteral: T("\(s.targetFlag) Günün kelimesi: \(s.word) — \(s.wordMeaning).\(example)",
                                                             "\(s.targetFlag) Word of the day: \(s.word) — \(s.wordMeaning).\(example)")))
    }
}

struct LinguaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartLessonIntent(),
            phrases: [
                "Start my lesson in \(.applicationName)",
                "Start a \(.applicationName) lesson",
                "\(.applicationName) dersimi başlat",
                "\(.applicationName) ile ders yap"
            ],
            shortTitle: "Start Lesson",
            systemImageName: "play.circle.fill"
        )
        AppShortcut(
            intent: PracticeSpeakingIntent(),
            phrases: [
                "Practice speaking with \(.applicationName)",
                "\(.applicationName) ile konuşma pratiği yap"
            ],
            shortTitle: "Practice Speaking",
            systemImageName: "mic.circle.fill"
        )
        AppShortcut(
            intent: StreakStatusIntent(),
            phrases: [
                "What's my \(.applicationName) streak",
                "Check my streak in \(.applicationName)",
                "\(.applicationName) serim kaç gün",
                "\(.applicationName) hedefim ne durumda"
            ],
            shortTitle: "My Streak",
            systemImageName: "flame.fill"
        )
        AppShortcut(
            intent: WordOfTheDayIntent(),
            phrases: [
                "\(.applicationName) word of the day",
                "\(.applicationName) günün kelimesi"
            ],
            shortTitle: "Word of the Day",
            systemImageName: "character.book.closed.fill"
        )
    }

    static var shortcutTileColor: ShortcutTileColor = .purple
}
