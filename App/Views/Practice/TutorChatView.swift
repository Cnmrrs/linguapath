import SwiftUI

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let isUser: Bool
    var text: String
    var translation: String?
    var correction: String?
    var showTranslation = true
}

struct TutorChatView: View {
    let scenario: TutorScenario
    @Environment(AppState.self) private var app
    @State private var messages: [ChatMessage] = []
    @State private var input = ""
    @State private var isThinking = false
    @State private var errorText: String?
    @State private var recognizer = SpeechRecognizer()
    @State private var startedAt = Date()
    @State private var userMessageCount = 0
    @AppStorage("tutorAutoSpeak") private var autoSpeak = true

    private var target: TargetLanguage { app.profile?.target ?? .english }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        scenarioHeader
                        ForEach($messages) { $message in
                            bubble($message)
                                .id(message.id)
                        }
                        if isThinking {
                            HStack {
                                TypingIndicator()
                                Spacer()
                            }
                            .id("typing")
                        }
                        if let errorText {
                            VStack(spacing: 8) {
                                Text(errorText).font(.footnote).foregroundStyle(Color.danger).multilineTextAlignment(.center)
                                Button(T("Tekrar dene", "Try Again")) { Task { await requestReply() } }.font(.subheadline.weight(.semibold)).tint(Color.brand).frame(minHeight: 44)
                            }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                }
                .background(Color.groupedBackground)
                .onChange(of: messages.count) { _, _ in
                    withAnimation { proxy.scrollTo(messages.last?.id, anchor: .bottom) }
                }
                .onChange(of: isThinking) { _, thinking in
                    if thinking { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } }
                }
                .floatingBottomBar { inputBar }
            }
        }
        .environment(\.translitMode, app.profile?.effectiveTranslit ?? .off)
        .navigationTitle(T("Eğitmen", "Tutor"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Stitch › Tutor: ortada "Eğitmen · senaryo" başlık kapsülü
            ToolbarItem(placement: .principal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(T("Eğitmen", "Tutor")).font(.headline)
                    Text(scenario.title).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                .padding(.horizontal, 16).frame(minHeight: 44)
                .liquidGlass(Capsule())
                .accessibilityElement(children: .combine)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { autoSpeak.toggle() } label: {
                    Image(systemName: autoSpeak ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
                .accessibilityLabel(autoSpeak ? T("Otomatik seslendirmeyi kapat", "Turn Off Auto Speak") : T("Otomatik seslendirmeyi aç", "Turn On Auto Speak"))
            }
        }
        .task {
            startedAt = Date()
            if messages.isEmpty { await requestReply() }
        }
        .onDisappear {
            recognizer.stop()
            Speaker.shared.stop()
            app.recordTutorSession(seconds: Int(Date().timeIntervalSince(startedAt)), userMessages: userMessageCount)
        }
        .onChange(of: recognizer.transcript) { _, v in if recognizer.isRecording { input = v } }
    }

    private var scenarioHeader: some View {
        VStack(spacing: 6) {
            Text("\(startedAt.formatted(.dateTime.weekday(.wide).hour().minute())) · \(target.flag) \(target.localizedName)")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private func bubble(_ message: Binding<ChatMessage>) -> some View {
        let m = message.wrappedValue
        VStack(alignment: m.isUser ? .trailing : .leading, spacing: 4) {
            HStack(alignment: .bottom, spacing: 2) {
                if m.isUser { Spacer(minLength: 40) }
                Group {
                    if m.isUser { Text(m.text).font(.body) } else { TLText(text: m.text, font: .body, subFont: .footnote) }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .foregroundStyle(m.isUser ? .white : .primary)
                .background(m.isUser ? Color.accentFill : Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityHint(m.isUser ? "" : T("Çeviriyi gizlemek veya göstermek için dokun", "Tap to hide or show the translation"))
                .onTapGesture { message.wrappedValue.showTranslation.toggle() }
                if !m.isUser {
                    Button { Speaker.shared.speak(m.text, language: target) } label: {
                        Image(systemName: "speaker.wave.2").font(.body).foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(T("Dinle", "Listen"))
                    Spacer(minLength: 30)
                }
            }
            if !m.isUser, m.showTranslation, let t = m.translation, !t.isEmpty {
                Text(t).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
            }
            if let correction = m.correction, !correction.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(Color.accentFill).frame(width: 8, height: 8)
                    (Text(T("İpucu: ", "Tip: ")).fontWeight(.semibold).foregroundColor(.primary) + Text(Translit.inline(correction, app.profile?.effectiveTranslit ?? .off)))
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Color.card, in: Capsule())
                .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: 0.5))
                .frame(maxWidth: .infinity, alignment: m.isUser ? .trailing : .leading)
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button {
                Task { await recognizer.toggle(locale: target.speechLocale) }
            } label: {
                GlassCircleIcon(systemName: recognizer.isRecording ? "stop.fill" : "mic.fill",
                                tint: recognizer.isRecording ? Color.dangerFill : nil)
                    .symbolEffect(.pulse, isActive: recognizer.isRecording)
            }
            .accessibilityLabel(T("Mikrofon", "Microphone"))
            HStack(alignment: .bottom, spacing: 6) {
                TextField(T("\(target.localizedName) yanıt ver…", "Reply in \(target.localizedName)…"), text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.vertical, 10)
                    .padding(.leading, 14)
                Button {
                    Task { await send() }
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.accentFill, in: Circle())
                }
                .padding(3)
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking)
                .opacity(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isThinking ? 0.3 : 1)
                .accessibilityLabel(T("Gönder", "Send"))
            }
            .frame(minHeight: 48)
            .liquidGlass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassGroup()
    }

    private func send() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        recognizer.stop()
        input = ""
        messages.append(ChatMessage(isUser: true, text: text))
        SoundFX.play(.send)
        userMessageCount += 1
        await requestReply()
    }

    private func requestReply() async {
        guard let profile = app.profile else { return }
        isThinking = true
        errorText = nil
        defer { isThinking = false }

        var history = [AIMessage(role: .user, content: "(Start the role-play now with your first line. Greet me and set the scene.)")]
        history += messages.map { AIMessage(role: $0.isUser ? .user : .assistant, content: $0.text) }

        do {
            let turn = try await AIService.shared.tutorReply(scenario: scenario, history: history, profile: profile)
            if let correction = turn.correction, !correction.isEmpty, let lastUser = messages.lastIndex(where: { $0.isUser }) {
                messages[lastUser].correction = correction
            }
            messages.append(ChatMessage(isUser: false, text: turn.reply, translation: turn.translation))
            SoundFX.play(.receive)
            if autoSpeak { Speaker.shared.speak(turn.reply, language: target) }
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct TypingIndicator: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate * 4
            HStack(spacing: 5) {
                ForEach(0..<3) { i in
                    Circle().fill(Color.secondary).frame(width: 8, height: 8)
                        .opacity(0.3 + 0.7 * abs(sin(t + Double(i) * 0.6)))
                }
            }
        }
        .padding(14)
        .background(Color.card, in: Capsule())
    }
}
