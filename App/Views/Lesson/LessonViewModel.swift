import SwiftUI
import Observation

@MainActor
@Observable
final class LessonViewModel {
    enum Phase: Equatable {
        case loading
        case failed(String)
        case intro
        case exercises
        case finished(LessonReward)
    }

    enum CheckState: Equatable {
        case idle
        case checking
        case done(CheckResult)
    }

    let spec: LessonSpec
    var phase: Phase = .loading
    var content: LessonContent?
    var index = 0
    var response: ExerciseResponse?
    var checkState: CheckState = .idle
    var correctCount = 0
    var gradedCount = 0
    var combo = 0
    var mistakes: [String] = []
    private var writingDone = 0
    private var speakingDone = 0
    private var startedAt = Date()

    init(spec: LessonSpec) {
        self.spec = spec
    }

    var exercises: [Exercise] { content?.exercises ?? [] }
    var current: Exercise? { exercises.indices.contains(index) ? exercises[index] : nil }
    var progressFraction: Double {
        guard !exercises.isEmpty else { return 0 }
        let doneBonus: Double = { if case .done = checkState { return 1 } else { return 0 } }()
        return (Double(index) + doneBonus) / Double(exercises.count)
    }

    var canCheck: Bool {
        guard let ex = current else { return false }
        if ex.isTeaching { return true }
        guard let r = response else { return false }
        return !r.isEmpty
    }

    func load(app: AppState) async {
        guard let profile = app.profile else { return }
        phase = .loading
        do {
            let c = try await app.lessonContent(for: spec)
            content = c
            SoundFX.play(.ready)
            if let word = c.vocabulary.randomElement() { app.setWordOfDay(word) }
            phase = .intro
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func begin(app: AppState) {
        startedAt = Date()
        index = 0
        phase = .exercises
        SoundFX.play(.start)
        if let profile = app.profile {
            LiveActivityManager.shared.startLesson(title: spec.title, flag: profile.target.flag, skillIcon: spec.skill.icon,
                                                   total: exercises.count, streak: app.currentStreak)
        }
    }

    func check(app: AppState) async {
        guard let ex = current, let profile = app.profile else { return }
        if ex.isTeaching {
            SoundFX.play(.learn)
            next(app: app)
            return
        }
        checkState = .checking
        let result = await ExerciseEvaluator.evaluate(ex, response: response ?? .text(""), profile: profile)
        if result.countsTowardScore {
            gradedCount += 1
            if result.correct {
                correctCount += 1
                combo += 1
                Haptics.success()
                SoundFX.play(combo >= 3 && combo % 3 == 0 ? .combo : .correct)
            } else {
                combo = 0
                mistakes.append(ex.mistakeSummary)
                Haptics.error()
                SoundFX.play(.wrong)
            }
        } else {
            SoundFX.play(.tap)
        }
        if ex.type == .writing { writingDone += 1 }
        if ex.type == .speaking, response != .skipped { speakingDone += 1 }
        checkState = .done(result)

        let status = result.correct
            ? (combo >= 3 ? T("🔥 \(combo) doğru üst üste!", "🔥 \(combo) in a row!") : T("✅ Doğru!", "✅ Correct!"))
            : T("Devam! Hatalar öğretir 💪", "Keep going! Mistakes teach 💪")
        LiveActivityManager.shared.updateLesson(completed: index + 1, total: exercises.count, xp: 10 + correctCount * 5,
                                                streak: app.currentStreak, status: status)
    }

    func next(app: AppState) {
        response = nil
        checkState = .idle
        if index + 1 < exercises.count {
            index += 1
        } else {
            finish(app: app)
        }
    }

    private func finish(app: AppState) {
        let maxSeconds = max(spec.estimatedMinutes, 5) * 60 * 2
        let seconds = min(max(Int(Date().timeIntervalSince(startedAt)), 30), maxSeconds)
        let reward = app.recordLesson(spec: spec, correct: correctCount, total: gradedCount, seconds: seconds,
                                      mistakes: mistakes, writingDone: writingDone, speakingDone: speakingDone)
        LiveActivityManager.shared.endLesson(xp: reward.xp, streak: reward.streak)
        phase = .finished(reward)
        SoundFX.play(.complete)
        app.prefetchNextLesson(delay: 2.5)
    }

    func abandon() {
        LiveActivityManager.shared.endLesson(xp: 0, streak: 0, immediately: true)
        Speaker.shared.stop()
    }
}
