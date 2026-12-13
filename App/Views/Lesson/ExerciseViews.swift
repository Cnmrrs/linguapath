import SwiftUI

struct ExerciseContainer: View {
    let exercise: Exercise
    let target: TargetLanguage
    @Binding var response: ExerciseResponse?
    let locked: Bool
    /// Konuşma bitince otomatik kontrol için
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !exercise.isTeaching {
                // Stitch › Lesson: küçük tür karesi + yönerge; asıl soru alttaki kartta büyük yazılır
                HStack(spacing: 10) {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28)
                        .background(Color.accentFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(kindTitle).font(.caption2.weight(.semibold)).textCase(.uppercase)
                        if !exercise.instruction.isEmpty { Text(exercise.instruction).font(.subheadline) }
                    }
                    .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }

            switch exercise.type {
            case .learn:
                LearnCardView(exercise: exercise, target: target)
            case .grammarTip:
                GrammarTipView(exercise: exercise, target: target)
            case .multipleChoice:
                ChoiceExerciseView(prompt: exercise.prompt, options: exercise.options ?? [], target: target, response: $response, locked: locked)
            case .fillBlank:
                if let options = exercise.options, !options.isEmpty {
                    ChoiceExerciseView(prompt: exercise.prompt, options: options, target: target, response: $response, locked: locked, fillBlank: true)
                } else {
                    TextAnswerView(prompt: exercise.prompt, target: target, placeholder: T("Boşluğu doldur", "Fill in the blank"), response: $response, locked: locked)
                    LatinInputHint(target: target)
                }
            case .translate:
                TextAnswerView(prompt: exercise.prompt, target: target, placeholder: T("Çevirini yaz", "Type your translation"), response: $response, locked: locked)
                LatinInputHint(target: target)
            case .reorder:
                ReorderExerciseView(prompt: exercise.prompt, words: exercise.words ?? [], response: $response, locked: locked)
            case .reading:
                ReadingExerciseView(passage: exercise.passage ?? "", questions: exercise.questions ?? [], target: target, response: $response, locked: locked)
            case .listening:
                ListeningExerciseView(sentence: exercise.prompt, target: target, response: $response, locked: locked)
                LatinInputHint(target: target)
            case .speaking:
                SpeakingExerciseView(prompt: exercise.prompt, target: target, response: $response, locked: locked, onSubmit: onSubmit)
            case .writing:
                WritingExerciseView(prompt: exercise.prompt, response: $response, locked: locked)
                LatinInputHint(target: target)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var icon: String {
        switch exercise.type {
        case .learn: return "sparkles"
        case .grammarTip: return "lightbulb.fill"
        case .multipleChoice: return "list.bullet"
        case .translate: return "character.bubble.fill"
        case .fillBlank: return "rectangle.and.pencil.and.ellipsis"
        case .reorder: return "arrow.left.arrow.right"
        case .reading: return "book.fill"
        case .listening: return "ear.fill"
        case .speaking: return "mic.fill"
        case .writing: return "pencil.line"
        }
    }

    private var kindTitle: String {
        switch exercise.type {
        case .learn: return T("YENİ KELİME", "NEW WORD")
        case .grammarTip: return T("GRAMER İPUCU", "GRAMMAR TIP")
        case .multipleChoice: return T("ÇOKTAN SEÇMELİ", "MULTIPLE CHOICE")
        case .translate: return T("ÇEVİRİ", "TRANSLATE")
        case .fillBlank: return T("BOŞLUK DOLDURMA", "FILL THE BLANK")
        case .reorder: return T("CÜMLE KUR", "BUILD THE SENTENCE")
        case .reading: return T("OKUMA", "READING")
        case .listening: return T("DİNLEME", "LISTENING")
        case .speaking: return T("KONUŞMA", "SPEAKING")
        case .writing: return T("YAZMA", "WRITING")
        }
    }
}

// MARK: - Gramer ipucu

struct GrammarTipView: View {
    let exercise: Exercise
    let target: TargetLanguage
    @Environment(\.translitMode) private var mode

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "lightbulb.max.fill").font(.title2).foregroundStyle(Color.gold)
                Text(exercise.instruction.isEmpty ? T("Gramer ipucu", "Grammar tip") : Translit.inline(exercise.instruction, mode))
                    .font(.title2.weight(.bold))
            }
            Text(Translit.inline(exercise.prompt.replacingOccurrences(of: "\\n", with: "\n"), mode))
                .font(.body)
                .lineSpacing(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            if let e = exercise.explanation, !e.isEmpty {
                Text(Translit.inline(e, mode)).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Soru kartı

struct PromptCard: View {
    let text: String
    let target: TargetLanguage
    var speakable = true
    /// Boşluk doldurmada seçilen kelime; boşluk vurgu renginde altı çizili gösterilir
    var blank: String? = nil
    @Environment(\.translitMode) private var mode

    private var content: Text {
        let shown = Translit.display(text, mode)
        guard let blank, let r = shown.range(of: "___") else { return Text(shown) }
        let word = blank.isEmpty ? "\u{2003}\u{2003}" : Translit.display(blank, mode)
        return Text(shown[..<r.lowerBound]) + Text(word).foregroundColor(.brand).underline(true, color: .brand) + Text(shown[r.upperBound...])
    }

    /// `both` modunda Latin okunuş (boşluk doldurulmuşsa seçilen kelimeyle)
    private var latinLine: String? {
        let full = blank.map { text.replacingOccurrences(of: "___", with: $0.isEmpty ? "…" : $0) } ?? text
        return mode == .both && Translit.hasCyrillic(full) ? Translit.latin(full) : nil
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                content.font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
                if let latinLine { Text(latinLine).font(.body.weight(.medium)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            if speakable { SpeakButton(text: text.replacingOccurrences(of: "___", with: "…"), language: target, size: 16) }
        }
        .padding(4)
        .card()
    }
}

// MARK: - Çoktan seçmeli / boşluk

struct ChoiceExerciseView: View {
    let prompt: String
    let options: [String]
    let target: TargetLanguage
    @Binding var response: ExerciseResponse?
    let locked: Bool
    var fillBlank = false

    private var selected: String? {
        if case .choice(let s) = response { return s }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !prompt.isEmpty {
                PromptCard(text: prompt, target: target, speakable: !fillBlank || selected == nil, blank: fillBlank ? (selected ?? "") : nil)
            }
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                SelectableCard(selected: selected == option) {
                    guard !locked else { return }
                    SoundFX.play(.select)
                    response = .choice(option)
                } content: {
                    HStack(spacing: 12) {
                        TLText(text: option, font: selected == option ? .headline : .body, subFont: .caption)
                            .foregroundStyle(selected == option ? Color.brand : Color.primary)
                        Spacer()
                        RadioMark(on: selected == option)
                    }
                }
                .disabled(locked)
            }
        }
    }
}

// MARK: - Metin cevabı (çeviri vb.)

struct TextAnswerView: View {
    let prompt: String
    let target: TargetLanguage
    let placeholder: String
    @Binding var response: ExerciseResponse?
    let locked: Bool
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PromptCard(text: prompt, target: target)
            TextField(placeholder, text: $text, axis: .vertical)
                .lineLimit(3...6)
                .focused($focused)
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled()
                .padding(.horizontal, 16).padding(.vertical, 14)
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous).stroke(focused ? Color.brand : .clear, lineWidth: 2))
                .disabled(locked)
                .onChange(of: text) { _, v in response = .text(v) }
            Text(T("İpucu: Klavyende \(target.localizedName) klavyesini ekleyebilirsin.", "Tip: You can add a \(target.localizedName) keyboard."))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .onAppear { focused = true }
    }
}

// MARK: - Cümle kurma

struct ReorderExerciseView: View {
    let prompt: String
    let words: [String]
    @Binding var response: ExerciseResponse?
    let locked: Bool
    @State private var picked: [Int] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            TLText(text: prompt, font: .title3.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).card()

            FlowLayout(spacing: 8) {
                ForEach(picked, id: \.self) { i in
                    chip(words[i], filled: true) {
                        guard !locked else { return }
                        picked.removeAll { $0 == i }
                        update()
                    }
                }
            }
            .frame(minHeight: 100, alignment: .topLeading)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Divider() }

            FlowLayout(spacing: 8) {
                ForEach(Array(words.enumerated()), id: \.offset) { i, word in
                    if picked.contains(i) {
                        chip(word, filled: false, ghost: true) {}
                    } else {
                        chip(word, filled: false) {
                            guard !locked else { return }
                            Haptics.tap()
                            SoundFX.play(.tap)
                            picked.append(i)
                            update()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func update() {
        response = picked.isEmpty ? nil : .text(picked.map { words[$0] }.joined(separator: " "))
    }

    private func chip(_ text: String, filled: Bool, ghost: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TLText(text: text, font: .body, subFont: .caption2, alignment: .center)
                .padding(.horizontal, 16).padding(.vertical, 4).frame(minHeight: 44)
                .foregroundStyle(ghost ? .clear : .primary)
                .opacity(ghost ? 0 : 1)
                .background(ghost ? Color.fill2 : Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .shadow(color: .black.opacity(ghost ? 0 : 0.08), radius: 0, y: 1)
        }
        .buttonStyle(.plain)
        .disabled(ghost)
    }
}

/// Basit akış (satır kaydırmalı) yerleşim
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > maxWidth && x > 0 {
                x = 0; y += rowHeight + spacing; rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX; y += rowHeight + spacing; rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Okuma

struct ReadingExerciseView: View {
    let passage: String
    let questions: [ReadingQuestion]
    let target: TargetLanguage
    @Binding var response: ExerciseResponse?
    let locked: Bool
    @State private var answers: [Int: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SpeakButton(text: passage, language: target, size: 14)
                    SpeakButton(text: passage, language: target, slow: true, size: 14)
                    Spacer()
                }
                TLText(text: passage, font: .body, subFont: .callout.italic()).lineSpacing(5)
            }
            .card()

            ForEach(Array(questions.enumerated()), id: \.offset) { qi, q in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(qi + 1). \(q.question)").font(.headline)
                    ForEach(q.options, id: \.self) { option in
                        SelectableCard(selected: answers[qi] == option) {
                            guard !locked else { return }
                            answers[qi] = option
                            update()
                        } content: {
                            TLText(text: option, font: .subheadline, subFont: .caption)
                        }
                        .disabled(locked)
                    }
                }
            }
        }
    }

    private func update() {
        let list = questions.indices.map { answers[$0] ?? "" }
        response = .answers(list)
    }
}

// MARK: - Dinleme

struct ListeningExerciseView: View {
    let sentence: String
    let target: TargetLanguage
    @Binding var response: ExerciseResponse?
    let locked: Bool
    @State private var text = ""

    var body: some View {
        VStack(spacing: 20) {
            HStack(spacing: 20) {
                SpeakButton(text: sentence, language: target, size: 34)
                SpeakButton(text: sentence, language: target, slow: true, size: 22)
            }
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)

            TextField(T("Duyduğunu \(target.localizedName) yaz", "Type what you hear in \(target.localizedName)"), text: $text, axis: .vertical)
                .lineLimit(2...5)
                .autocorrectionDisabled()
                .padding(14)
                .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                .disabled(locked)
                .onChange(of: text) { _, v in response = .text(v) }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Speaker.shared.speak(sentence, language: target) }
        }
    }
}

// MARK: - Konuşma

struct SpeakingExerciseView: View {
    let prompt: String
    let target: TargetLanguage
    @Binding var response: ExerciseResponse?
    let locked: Bool
    var onSubmit: (() -> Void)? = nil
    @State private var recognizer = SpeechRecognizer()
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 22) {
            PromptCard(text: prompt, target: target)

            Button {
                Task { await recognizer.toggle(locale: target.speechLocale) }
            } label: {
                ZStack {
                    if recognizer.isRecording {
                        Circle().fill(Color.danger.opacity(0.25)).frame(width: 130, height: 130)
                            .scaleEffect(pulse ? 1.15 : 0.9)
                            .animation(.easeInOut(duration: 0.8).repeatForever(), value: pulse)
                    }
                    Circle().fill(recognizer.isRecording ? Color.dangerFill : Color.accentFill).frame(width: 96, height: 96)
                    Image(systemName: recognizer.isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 38, weight: .bold)).foregroundStyle(.white)
                }
                .frame(height: 140)
            }
            .buttonStyle(.plain)
            .disabled(locked)
            .onAppear { pulse = true }

            Text(recognizer.isRecording ? T("Dinliyorum… bitince durdur", "Listening… tap to stop") : T("Mikrofona dokun ve konuş", "Tap the mic and speak"))
                .font(.subheadline).foregroundStyle(.secondary)

            if !recognizer.transcript.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(T("Algılanan", "Heard")).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    Text(recognizer.transcript).font(.body.weight(.medium))
                }
                .card()
            }

            if let error = recognizer.errorMessage {
                Text(error).font(.caption).foregroundStyle(Color.danger)
            }

            if !locked {
                Button(T("Şu an konuşamıyorum", "Can't speak right now")) {
                    recognizer.stop()
                    response = .skipped
                }
                .font(.footnote.bold())
                .foregroundStyle(.secondary)
            }
        }
        .onChange(of: recognizer.transcript) { _, v in
            if response != .skipped { response = v.isEmpty ? nil : .text(v) }
        }
        .onChange(of: locked) { _, isLocked in if isLocked { recognizer.stop() } }
        .onAppear {
            // Konuşma bitince (sessizlikte otomatik durur) söylenen metni kontrol et
            recognizer.onFinished = { text in
                guard !locked, !text.trimmingCharacters(in: .whitespaces).isEmpty, response != .skipped else { return }
                response = .text(text)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { onSubmit?() }
            }
        }
        .onDisappear { recognizer.onFinished = nil; recognizer.stop() }
    }
}

// MARK: - Yazma

struct WritingExerciseView: View {
    let prompt: String
    @Binding var response: ExerciseResponse?
    let locked: Bool
    @State private var text = ""

    private var wordCount: Int { text.split(whereSeparator: { $0.isWhitespace }).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(prompt).font(.body.weight(.medium)).card()
            ZStack(alignment: .topLeading) {
                if text.isEmpty {
                    Text(T("Buraya yaz…", "Write here…")).foregroundStyle(.tertiary).padding(.top, 8).padding(.leading, 5)
                }
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .autocorrectionDisabled()
                    .frame(minHeight: 180)
                    .disabled(locked)
            }
            .padding(10)
            .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            HStack {
                Text(T("\(wordCount) kelime", "\(wordCount) words")).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Label(T("Yapay zekâ değerlendirecek", "AI will review it"), systemImage: "sparkles").font(.caption).foregroundStyle(Color.brand)
            }
        }
        .onChange(of: text) { _, v in response = .text(v) }
    }
}
