import SwiftUI

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let isUser: Bool
    var text: String
    var translation: String?
    var correction: String?
    var showTranslation = false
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
                    LazyVStack(spacing: 6) {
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
                    .padding(.horizontal, 12).padding(.vertical, 12)
                }
                .background(Color.groupedBackground)
                .onChange(of: messages.count) { _, _ in
                    withAnimation { proxy.scrollTo(messages.last?.id, anchor: .bottom) }
                }
                .onChange(of: isThinking) { _, thinking in
                    if thinking { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } }
                }
            }
            inputBar
        }
        .navigationTitle("\(scenario.emoji) \(scenario.title)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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
            Text(scenario.emoji).font(.system(size: 34))
            Text(T("Çeviri için mesaja dokun · Hoparlörle dinle · Mikrofonla konuş", "Tap a message for translation · Listen · Speak with the mic"))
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
                VStack(alignment: .leading, spacing: 6) {
                    Text(m.text).font(.body)
                    if m.showTranslation, let t = m.translation {
                        Divider()
                        Text(t).font(.subheadline).foregroundStyle(m.isUser ? .white.opacity(0.85) : .secondary)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .foregroundStyle(m.isUser ? .white : .primary)
                .background(m.isUser ? Color.accentFill : Color.card,
                            in: UnevenRoundedRectangle(topLeadingRadius: 19, bottomLeadingRadius: m.isUser ? 19 : 6,
                                                       bottomTrailingRadius: m.isUser ? 6 : 19, topTrailingRadius: 19, style: .continuous))
                .accessibilityHint(T("Çeviriyi göstermek için dokun", "Tap to show translation"))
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
            if let correction = m.correction, !correction.isEmpty {
                Label(correction, systemImage: "pencil")
                    .font(.footnote)
                    .foregroundStyle(Color.warning)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .frame(maxWidth: .infinity, alignment: m.isUser ? .trailing : .leading)
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button {
                Task { await recognizer.toggle(locale: target.speechLocale) }
            } label: {
                Image(systemName: recognizer.isRecording ? "stop.fill" : "mic.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(recognizer.isRecording ? Color.white : Color.primary)
                    .frame(width: 44, height: 44)
                    .background(recognizer.isRecording ? Color.dangerFill : Color.fill2, in: Circle())
                    .symbolEffect(.pulse, isActive: recognizer.isRecording)
            }
            .accessibilityLabel(T("Mikrofon", "Microphone"))
            HStack(alignment: .bottom, spacing: 6) {
                TextField(T("\(target.localizedName) yaz veya konuş", "Type or speak in \(target.localizedName)"), text: $input, axis: .vertical)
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
            .frame(minHeight: 44)
            .background(Color.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color(.separator), lineWidth: 0.5))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func send() async {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        recognizer.stop()
        input = ""
        messages.append(ChatMessage(isUser: true, text: text))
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
