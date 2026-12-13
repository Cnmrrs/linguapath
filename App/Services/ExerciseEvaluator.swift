import Foundation

enum ExerciseResponse: Equatable {
    case text(String)
    case choice(String)
    case answers([String])
    /// "Şu an konuşamıyorum" gibi atlama
    case skipped

    var isEmpty: Bool {
        switch self {
        case .text(let s), .choice(let s): return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .answers(let a): return a.isEmpty || a.contains("")
        case .skipped: return false
        }
    }
}

struct CheckResult: Equatable {
    var correct: Bool
    var countsTowardScore = true
    var feedback: String?
    var correctAnswer: String?
    var corrected: String?
    var score: Int?
}

enum TextMatcher {
    static func normalize(_ s: String) -> String {
        // Kiril ve Latin harfleriyle yazılan cevaplar eşdeğer sayılır ("спасибо" = "spasibo")
        let base = Translit.hasCyrillic(s) ? Translit.latin(s.replacingOccurrences(of: "ь", with: "").replacingOccurrences(of: "Ь", with: "")) : s
        let folded = base.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        let cleaned = folded.unicodeScalars.map { CharacterSet.punctuationCharacters.contains($0) || CharacterSet.symbols.contains($0) ? " " : String($0) }.joined()
        return cleaned.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func matches(_ a: String, _ b: String) -> Bool { normalize(a) == normalize(b) }

    /// Kelime bazlı benzerlik 0...1
    static func similarity(_ a: String, _ b: String) -> Double {
        let x = normalize(a).split(separator: " ").map(String.init)
        let y = normalize(b).split(separator: " ").map(String.init)
        if x.isEmpty && y.isEmpty { return 1 }
        if x.isEmpty || y.isEmpty { return 0 }
        var prev = Array(0...y.count)
        for i in 1...x.count {
            var cur = [i] + Array(repeating: 0, count: y.count)
            for j in 1...y.count {
                cur[j] = x[i - 1] == y[j - 1] ? prev[j - 1] : min(prev[j - 1], prev[j], cur[j - 1]) + 1
            }
            prev = cur
        }
        return 1 - Double(prev[y.count]) / Double(max(x.count, y.count))
    }
}

enum ExerciseEvaluator {
    static func evaluate(_ ex: Exercise, response: ExerciseResponse, profile: UserProfile) async -> CheckResult {
        let answer = ex.answer ?? ""
        switch ex.type {
        case .grammarTip, .learn:
            return CheckResult(correct: true, countsTowardScore: false)

        case .multipleChoice:
            guard case .choice(let picked) = response else { return wrong(answer, ex) }
            return TextMatcher.matches(picked, answer) ? right(ex) : wrong(answer, ex)

        case .fillBlank:
            let picked: String
            switch response { case .choice(let s), .text(let s): picked = s; default: picked = "" }
            if TextMatcher.matches(picked, answer) { return right(ex) }
            if ex.options?.isEmpty ?? true { return await textual(ex, user: picked, mode: .translation, profile: profile) }
            return wrong(answer, ex)

        case .reorder:
            guard case .text(let built) = response else { return wrong(answer, ex) }
            if TextMatcher.matches(built, answer) || (ex.acceptableAnswers ?? []).contains(where: { TextMatcher.matches(built, $0) }) { return right(ex) }
            return wrong(answer, ex)

        case .translate:
            guard case .text(let typed) = response else { return wrong(answer, ex) }
            return await textual(ex, user: typed, mode: .translation, profile: profile)

        case .listening:
            guard case .text(let typed) = response else { return wrong(answer, ex) }
            return await textual(ex, user: typed, mode: .listening, profile: profile)

        case .reading:
            guard case .answers(let picked) = response, let questions = ex.questions else { return wrong("", ex) }
            let correctCount = zip(picked, questions).filter { TextMatcher.matches($0, $1.answer) }.count
            let missed = zip(picked, questions).filter { !TextMatcher.matches($0, $1.answer) }.map { "• \($1.question)\n  → \($1.answer)" }
            let ok = Double(correctCount) / Double(max(1, questions.count)) >= 0.66
            return CheckResult(correct: ok,
                               feedback: T("\(questions.count) sorudan \(correctCount) doğru.", "\(correctCount) of \(questions.count) correct.") + (missed.isEmpty ? "" : "\n" + missed.joined(separator: "\n")),
                               correctAnswer: nil, score: Int(Double(correctCount) / Double(max(1, questions.count)) * 100))

        case .speaking:
            if response == .skipped { return CheckResult(correct: true, countsTowardScore: false, feedback: T("Sorun değil, sonra tekrar deneriz.", "No problem, we'll try again later.")) }
            guard case .text(let said) = response else { return wrong(answer, ex) }
            let sim = TextMatcher.similarity(said, answer)
            if sim >= 0.75 {
                return CheckResult(correct: true, feedback: T("Telaffuzun anlaşılır! (%\(Int(sim * 100)) eşleşme)", "Clearly understood! (\(Int(sim * 100))% match)") + note(ex), score: Int(sim * 100))
            }
            return await aiCheck(ex, user: said, mode: .speaking, profile: profile, fallbackCorrect: sim >= 0.5)

        case .writing:
            guard case .text(let written) = response else { return wrong(answer, ex) }
            return await aiCheck(ex, user: written, mode: .writing, profile: profile, fallbackCorrect: true)
        }
    }

    private static func note(_ ex: Exercise) -> String {
        guard let e = ex.explanation, !e.isEmpty else { return "" }
        return "\n" + e
    }

    private static func right(_ ex: Exercise) -> CheckResult {
        CheckResult(correct: true, feedback: ex.explanation)
    }

    private static func wrong(_ answer: String, _ ex: Exercise) -> CheckResult {
        CheckResult(correct: false, feedback: ex.explanation, correctAnswer: answer)
    }

    /// Önce yerel eşleşme, olmazsa yapay zekâ ile anlamsal kontrol
    private static func textual(_ ex: Exercise, user: String, mode: EvalMode, profile: UserProfile) async -> CheckResult {
        let candidates = [ex.answer ?? ""] + (ex.acceptableAnswers ?? [])
        if candidates.contains(where: { TextMatcher.matches(user, $0) }) { return right(ex) }
        let best = candidates.map { TextMatcher.similarity(user, $0) }.max() ?? 0
        return await aiCheck(ex, user: user, mode: mode, profile: profile, fallbackCorrect: best >= 0.85)
    }

    private static func aiCheck(_ ex: Exercise, user: String, mode: EvalMode, profile: UserProfile, fallbackCorrect: Bool) async -> CheckResult {
        do {
            let fb = try await AIService.shared.evaluate(mode: mode, task: "\(ex.instruction)\n\(ex.prompt)", reference: ex.answer, answer: user, profile: profile)
            return CheckResult(correct: fb.correct,
                               feedback: fb.feedback ?? ex.explanation,
                               correctAnswer: fb.correct ? nil : ex.answer,
                               corrected: (fb.corrected?.isEmpty ?? true) || TextMatcher.matches(fb.corrected ?? "", user) ? nil : fb.corrected,
                               score: fb.score)
        } catch {
            return CheckResult(correct: fallbackCorrect,
                               feedback: T("(Çevrimdışı kontrol) ", "(Offline check) ") + (ex.explanation ?? ""),
                               correctAnswer: ex.answer)
        }
    }
}
