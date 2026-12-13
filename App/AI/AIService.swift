import Foundation

enum EvalMode {
    case translation, listening, speaking, writing
}

/// Uygulamanın yapay zekâ ile yaptığı tüm işler: plan, ders, değerlendirme, sohbet, motivasyon.
final class AIService {
    static let shared = AIService()

    func hasKey(for profile: UserProfile) -> Bool {
        !(KeychainHelper.load(account: profile.aiProvider.rawValue) ?? "").isEmpty
    }

    private func client(_ p: UserProfile) throws -> AIClient {
        guard let key = KeychainHelper.load(account: p.aiProvider.rawValue), !key.isEmpty else { throw AIError.missingKey }
        return AIClientFactory.make(provider: p.aiProvider, model: p.aiModel, apiKey: key)
    }

    func testConnection(provider: AIProviderKind, model: String, apiKey: String) async throws -> String {
        let c = AIClientFactory.make(provider: provider, model: model, apiKey: apiKey)
        return try await c.complete(system: "You are a helpful assistant.",
                                    messages: [AIMessage(role: .user, content: "Reply with exactly the word: OK")],
                                    expectJSON: false, maxTokens: 1000)
    }

    // MARK: - Profil bağlamı

    private func profileContext(_ p: UserProfile) -> String {
        var lines = [
            "LEARNER PROFILE",
            "- Native/interface language: \(p.appLanguage.englishName). Write ALL instructions, titles, explanations, meanings and feedback in \(p.appLanguage.englishName).",
            "- Target language being learned: \(p.target.englishName) (\(p.target.nativeName)).",
            "- Current level: \(p.level.cefr) (CEFR) — \(p.level.englishDescription).",
            "- Main reason for learning: \(p.goal.promptDescription)",
            "- Skills they want to focus on: \(p.skills.map(\.rawValue).joined(separator: ", ")).",
            "- Daily study time: \(p.dailyMinutes) minutes."
        ]
        if !p.goalDetails.trimmingCharacters(in: .whitespaces).isEmpty {
            lines.append("- Their goal in their own words: \"\(p.goalDetails)\"")
        }
        if !p.name.isEmpty { lines.append("- Name: \(p.name)") }
        return lines.joined(separator: "\n")
    }

    private let planSchema = """
    {"title": string, "summary": string, "weeklyFocus": [string],
     "units": [{"title": string, "description": string,
       "lessons": [{"title": string, "skill": "speaking" | "writing" | "reading" | "grammar",
                    "topic": string, "objectives": [string], "estimatedMinutes": number}]}]}
    """

    // MARK: - Plan

    func generatePlan(for p: UserProfile) async throws -> StudyPlan {
        let ui = p.appLanguage.englishName
        let system = "You are a world-class language curriculum designer and an encouraging personal coach. You design highly personalized, goal-driven study plans. You always answer with strict JSON."
        let user = """
        \(profileContext(p))

        TASK: Build a personalized study plan: 4 units × 5 lessons (20 lessons), from easiest to hardest, matched to the learner's level.
        RULES:
        - Every lesson must directly serve the learner's reason for learning, using realistic situations they will actually face.
        - Each lesson has exactly one "skill" chosen ONLY from: \(p.skills.map(\.rawValue).joined(separator: ", ")). Distribute lessons across these skills and vary them so consecutive lessons differ when possible.
        - "estimatedMinutes" close to \(p.dailyMinutes) (between 5 and 30).
        - "title", "description", "summary", "objectives", "weeklyFocus" in \(ui). Short \(p.target.englishName) phrases may appear in titles.
        - "topic": a precise English description of the lesson content (vocabulary themes, grammar points, situations) for a lesson generator.
        - "summary": 2-3 warm, motivating sentences explaining why this plan fits their goal.
        - "weeklyFocus": 3-4 concrete things they will be able to do after the first weeks.

        JSON schema:
        \(planSchema)
        """
        let text = try await client(p).complete(system: system, messages: [AIMessage(role: .user, content: user)], expectJSON: true, maxTokens: 8000)
        let dto = try JSONExtractor.decode(PlanDTO.self, from: text)
        let plan = dto.toPlan(profile: p)
        guard !plan.units.isEmpty else { throw AIError.emptyResponse }
        return plan
    }

    func generateNextUnits(plan: StudyPlan, profile p: UserProfile, mistakes: [String]) async throws -> [PlanUnit] {
        let done = plan.units.flatMap { $0.lessons }.map { "\($0.title) [\($0.skill.rawValue)] score:\($0.bestScore ?? 0)" }
        let system = "You are a language curriculum designer continuing a learner's personalized plan. Answer with strict JSON."
        let user = """
        \(profileContext(p))

        Lessons already completed (title [skill] score%):
        \(done.suffix(25).joined(separator: "\n"))

        Recent mistakes to address:
        \(mistakes.prefix(15).joined(separator: "\n"))

        TASK: Create the NEXT 2 units × 5 lessons. Build on what was learned, slightly increase difficulty, recycle weak points, keep everything tied to the learner's goal. Skills only from: \(p.skills.map(\.rawValue).joined(separator: ", ")). Texts in \(p.appLanguage.englishName), "topic" in English.
        JSON schema: {"units": [{"title": string, "description": string, "lessons": [{"title": string, "skill": string, "topic": string, "objectives": [string], "estimatedMinutes": number}]}]}
        """
        let text = try await client(p).complete(system: system, messages: [AIMessage(role: .user, content: user)], expectJSON: true, maxTokens: 6000)
        let dto = try JSONExtractor.decode(UnitsDTO.self, from: text)
        return dto.units.map { $0.toUnit(profile: p) }
    }

    // MARK: - Ders

    private func exerciseMix(for skill: Skill) -> String {
        switch skill {
        case .speaking:
            return "Mostly \"speaking\" (3-4 items) and \"listening\" (2-3 items), plus 1-2 \"multipleChoice\" about useful phrases for the situation. Add one short \"grammarTip\" only if a key structure is needed."
        case .writing:
            return "1 \"grammarTip\", several \"translate\" (mostly interface language → target language) and \"reorder\", 1-2 \"fillBlank\", and END with exactly 1 \"writing\" task."
        case .reading:
            return "1-2 \"reading\" items (each with 3 questions), plus \"multipleChoice\" vocabulary from the passage, 1-2 \"translate\" (target language → interface language) and 1 \"fillBlank\"."
        case .grammar:
            return "Start with 1 clear \"grammarTip\", then \"fillBlank\", \"multipleChoice\", \"reorder\" and \"translate\" items practising exactly that structure; end with 1 \"listening\"."
        }
    }

    func generateLesson(spec: LessonSpec, profile p: UserProfile, mistakes: [String]) async throws -> LessonContent {
        let ui = p.appLanguage.englishName
        let tl = p.target.englishName
        let count = min(14, max(6, Int(Double(spec.estimatedMinutes) * 0.8)))
        let reviewNote = mistakes.isEmpty || spec.isAdHoc ? "" : "\nAlso weave in 1-2 items that recycle these recent mistakes:\n" + mistakes.prefix(6).joined(separator: "\n")

        let system = "You are an expert \(tl) teacher who creates engaging, accurate, level-appropriate interactive lessons for a language-learning app. Content must be natural, correct \(tl). You always answer with strict JSON."
        let user = """
        \(profileContext(p))

        LESSON
        - Title: \(spec.title)
        - Skill focus: \(spec.skill.rawValue)
        - Topic: \(spec.topic)
        - Objectives: \(spec.objectives.joined(separator: "; "))
        - Length: about \(spec.estimatedMinutes) minutes → exactly \(count) exercises.
        - Exercise mix: \(exerciseMix(for: spec.skill))\(reviewNote)

        LANGUAGE RULES: "instruction", "explanation", "intro", "meaning" and grammar explanations in \(ui). Practice content in \(tl). Difficulty strictly at \(p.level.cefr). Make the situations relevant to the learner's goal.

        Return JSON:
        {
          "intro": "1-2 motivating sentences in \(ui) linking this lesson to the learner's goal",
          "vocabulary": [{"word": "\(tl) word/phrase", "meaning": "\(ui) meaning", "example": "short \(tl) example"}],   // 4-6 items
          "exercises": [ ...exactly \(count) objects... ]
        }

        Exercise object types (field "type"):
        - "grammarTip": {"type","instruction": short title,"prompt": clear explanation in \(ui) with 2-3 \(tl) examples, use \\n for new lines}
        - "multipleChoice": {"type","instruction","prompt","options":[4 strings],"answer": exactly one of the options,"explanation"}
        - "translate": {"type","instruction","prompt": sentence to translate,"answer": best translation,"acceptableAnswers":[other correct translations],"explanation"}
        - "fillBlank": {"type","instruction","prompt": \(tl) sentence with ___ for the gap,"options":[3-4 choices],"answer": the correct choice,"explanation"}
        - "reorder": {"type","instruction","prompt": \(ui) meaning of the sentence,"answer": correct \(tl) sentence,"words": the answer's words shuffled (exactly the tokens of the answer without punctuation, plus 1-2 distractor words),"explanation"}
        - "reading": {"type","instruction","prompt": "","passage": \(tl) text for the level (60-180 words) related to the goal,"questions":[{"question","options":[4],"answer": one of the options}] (3 questions; questions in \(ui) for A0-A2, in \(tl) for B1+)}
        - "listening": {"type","instruction","prompt": \(tl) sentence that the app will read aloud (learner types what they hear),"answer": the same sentence,"explanation": its meaning in \(ui)}
        - "speaking": {"type","instruction","prompt": a \(tl) sentence to say aloud, or (B1+) a short question to answer orally,"answer": the sentence itself or a sample answer,"explanation": meaning / pronunciation tip in \(ui)}
        - "writing": {"type","instruction","prompt": writing task in \(ui) (level-appropriate, 2-6 sentences, goal-related),"answer": a model answer in \(tl)}
        """
        let text = try await client(p).complete(system: system, messages: [AIMessage(role: .user, content: user)], expectJSON: true, maxTokens: 8000)
        let content = try JSONExtractor.decode(LessonContent.self, from: text)
        guard !content.exercises.isEmpty else { throw AIError.emptyResponse }
        return content
    }

    // MARK: - Değerlendirme

    func evaluate(mode: EvalMode, task: String, reference: String?, answer: String, profile p: UserProfile) async throws -> AIFeedback {
        let ui = p.appLanguage.englishName
        let tl = p.target.englishName
        let rubric: String
        switch mode {
        case .translation:
            rubric = "The learner translated or answered a prompt. Mark correct=true if the meaning is right and the grammar is acceptable for level \(p.level.cefr). Ignore capitalization, punctuation and missing accent marks. Synonyms and different word order are fine if natural."
        case .listening:
            rubric = "The learner typed a \(tl) sentence they heard. Mark correct=true if it matches the sentence apart from capitalization, punctuation, accents and at most one small typo."
        case .speaking:
            rubric = "This is a speech-to-text transcript of the learner speaking \(tl) (it may contain recognition errors). If the task was to read a sentence aloud, mark correct=true if the transcript is close to it. If the task was a question, mark correct=true if the answer is understandable, relevant and reasonably correct for level \(p.level.cefr)."
        case .writing:
            rubric = "Evaluate the learner's \(tl) writing for the task at level \(p.level.cefr). score 0-100 (task completion, grammar, vocabulary). correct=true if score >= 60. In 'corrected' give the fully corrected version of THEIR text. In 'feedback' give 2-4 short, encouraging, concrete tips."
        }
        let system = "You are a kind but precise \(tl) teacher grading answers in a language-learning app. Answer with strict JSON."
        let user = """
        Learner level: \(p.level.cefr). Interface language: \(ui).
        \(rubric)

        Task: \(task)
        Reference / expected answer: \(reference ?? "-")
        Learner's answer: \(answer)

        Return JSON: {"correct": boolean, "score": integer 0-100, "feedback": "short encouraging explanation in \(ui)", "corrected": "corrected \(tl) version or null"}
        """
        let text = try await client(p).complete(system: system, messages: [AIMessage(role: .user, content: user)], expectJSON: true, maxTokens: 3000)
        return try JSONExtractor.decode(AIFeedback.self, from: text)
    }

    // MARK: - Sohbet partneri

    func tutorReply(scenario: TutorScenario, history: [AIMessage], profile p: UserProfile) async throws -> TutorTurn {
        let ui = p.appLanguage.englishName
        let tl = p.target.englishName
        let system = """
        You are a friendly native \(tl) speaker acting as a conversation partner and tutor in a language-learning app.
        ROLE-PLAY: \(scenario.setup)
        \(profileContext(p))

        RULES:
        - Speak ONLY \(tl) in "reply". Match level \(p.level.cefr): simple words and short sentences for beginners, richer language for advanced learners.
        - Keep replies short (1-3 sentences) and always end with a question or prompt that keeps the conversation going.
        - Stay in character, be warm and encouraging.
        - "translation": \(ui) translation of your reply.
        - "correction": if the learner's LAST message contains mistakes, a brief, kind \(ui) note showing the corrected sentence; otherwise null.
        Respond ONLY with JSON: {"reply": string, "translation": string, "correction": string or null}
        """
        let text = try await client(p).complete(system: system, messages: history, expectJSON: true, maxTokens: 2000)
        return try JSONExtractor.decode(TutorTurn.self, from: text)
    }

    // MARK: - Motivasyon

    func dailyMotivation(profile p: UserProfile, streak: Int, totalXP: Int, goalMetYesterday: Bool) async throws -> String {
        let system = "You are an upbeat, witty personal language coach. You write very short, personal motivational messages."
        let user = """
        \(profileContext(p))
        Current streak: \(streak) days. Total XP: \(totalXP). Did they hit the goal yesterday: \(goalMetYesterday ? "yes" : "no").
        Write ONE motivational message (max 2 short sentences, 1-2 emojis) in \(p.appLanguage.englishName) that connects today's practice to their personal goal. You may include one tiny \(p.target.englishName) phrase. Plain text only.
        """
        let text = try await client(p).complete(system: system, messages: [AIMessage(role: .user, content: user)], expectJSON: false, maxTokens: 1500)
        return text.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
}

// MARK: - Çevrimdışı yedek plan

enum PlanFactory {
    static func fallbackPlan(for p: UserProfile) -> StudyPlan {
        let topics = p.goal.coreTopics
        let skills = p.skills.isEmpty ? Skill.allCases : p.skills
        var units: [PlanUnit] = []
        var skillIndex = 0
        for u in 0..<4 {
            var lessons: [LessonSpec] = []
            for l in 0..<5 {
                let topic = topics[(u * 5 + l) % topics.count]
                let skill = skills[skillIndex % skills.count]
                skillIndex += 1
                lessons.append(LessonSpec(
                    title: "\(skill.title): \(topic)",
                    skill: skill,
                    topic: "\(topic) — level \(p.level.cefr), unit \(u + 1)",
                    objectives: [],
                    estimatedMinutes: p.dailyMinutes
                ))
            }
            units.append(PlanUnit(
                title: T("Ünite \(u + 1)", "Unit \(u + 1)"),
                description: T("\(p.goal.title) odaklı temel beceriler", "Core skills for \(p.goal.title)"),
                lessons: lessons
            ))
        }
        return StudyPlan(
            title: T("\(p.target.localizedName) — \(p.goal.title) planın", "\(p.target.localizedName) — your \(p.goal.title) plan"),
            summary: T("Bu plan amacına göre hazırlanan temel bir plandır. Yapay zekâ bağlantısı kurulduğunda Ayarlar'dan kişisel planını yeniden oluşturabilirsin.",
                       "This is a basic plan based on your goal. Once AI is connected you can regenerate a fully personalized plan in Settings."),
            weeklyFocus: Array(topics.prefix(3)),
            units: units
        )
    }
}
