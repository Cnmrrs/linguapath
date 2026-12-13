import Foundation
import AVFoundation
import Speech
import Observation
import UIKit

/// Metni sesli okuma (TTS)
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synth = AVSpeechSynthesizer()

    func speak(_ text: String, language: TargetLanguage, slow: Bool = false) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language.speechLocale)
        utterance.rate = slow ? 0.32 : 0.47
        synth.stopSpeaking(at: .immediate)
        synth.speak(utterance)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }
}

/// Konuşma tanıma (cihaz üzerinde / Apple)
@MainActor
@Observable
final class SpeechRecognizer {
    var transcript = ""
    var isRecording = false
    var errorMessage: String?
    /// Kayıt bittiğinde (otomatik veya elle) söylenen metinle çağrılır
    @ObservationIgnored var onFinished: ((String) -> Void)?
    @ObservationIgnored private var silenceTask: Task<Void, Never>?
    @ObservationIgnored private var hardStopTask: Task<Void, Never>?

    /// Konuşmacı sustuktan sonra kaydı otomatik durdurur
    private func armSilence(after seconds: Double) {
        silenceTask?.cancel()
        silenceTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    private let audioEngine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?

    static func authorize() async -> Bool {
        let speechOK = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speechOK else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    func toggle(locale: String) async {
        if isRecording { stop() } else { await start(locale: locale) }
    }

    func start(locale: String) async {
        errorMessage = nil
        guard await Self.authorize() else {
            errorMessage = T("Mikrofon veya konuşma tanıma izni yok. Ayarlar'dan izin ver.", "Microphone or speech recognition permission denied. Enable it in Settings.")
            return
        }
        stop()
        Speaker.shared.stop()
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: locale))
        self.recognizer = recognizer
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = T("Bu dil için konuşma tanıma şu an kullanılamıyor.", "Speech recognition isn't available for this language right now.")
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = false }
            self.request = request

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                request.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            transcript = ""
            isRecording = true
            SoundFX.play(.micOn)
            // Hiç konuşulmazsa 7 sn, her durumda en fazla 20 sn sonra dur
            armSilence(after: 7)
            hardStopTask?.cancel()
            hardStopTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled else { return }
                self?.stop()
            }

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self, self.isRecording else { return }
                    if let result {
                        let text = result.bestTranscription.formattedString
                        if text != self.transcript { self.transcript = text; self.armSilence(after: 1.4) }
                    }
                    if error != nil || (result?.isFinal ?? false) { self.stop() }
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            stop()
        }
    }

    func stop() {
        silenceTask?.cancel(); silenceTask = nil
        hardStopTask?.cancel(); hardStopTask = nil
        let wasRecording = isRecording
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        isRecording = false
        guard wasRecording else { return }
        // Kayıt oturumunu bırak ki seslendirme ve efektler normal hoparlörden çalsın
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        SoundFX.play(.micOff)
        onFinished?(transcript)
    }
}

enum Haptics {
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
}
