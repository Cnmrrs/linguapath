import Foundation
import AVFoundation

/// Kısa ses efektleri. Sesler kodla üretilir (dosya yok), ilk kullanımda önbelleğe alınır.
/// Sessiz moda saygı duyar (.ambient) ve diğer seslerle karışır.
@MainActor
enum SoundFX {
    enum Sound: CaseIterable {
        case tap, select, correct, wrong, learn, combo, complete, start, micOn, micOff, send, receive, ready
    }

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "lp-sfx") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "lp-sfx") }
    }

    private static var players: [Sound: AVAudioPlayer] = [:]

    static func play(_ sound: Sound) {
        guard enabled else { return }
        let session = AVAudioSession.sharedInstance()
        // Kayıt ya da seslendirme sırasında oturumu değiştirme
        if session.category != .playAndRecord && session.category != .playback {
            try? session.setCategory(.ambient, options: [.mixWithOthers])
        }
        if players[sound] == nil, let p = try? AVAudioPlayer(data: wav(notes(sound))) {
            p.volume = 0.55
            p.prepareToPlay()
            players[sound] = p
        }
        guard let p = players[sound] else { return }
        p.currentTime = 0
        p.play()
    }

    // MARK: - Sentez (web sürümüyle aynı notalar)

    private struct Note { var freq: Double; var at: Double; var dur: Double; var wave: Wave = .sine; var vol: Double = 0.5; var slide: Double? = nil }
    private enum Wave { case sine, triangle, square }

    private static func notes(_ s: Sound) -> [Note] {
        switch s {
        case .tap: return [Note(freq: 880, at: 0, dur: 0.05, wave: .triangle, vol: 0.25)]
        case .select: return [Note(freq: 660, at: 0, dur: 0.07, wave: .triangle, vol: 0.3, slide: 990)]
        case .correct: return [Note(freq: 784, at: 0, dur: 0.12), Note(freq: 1175, at: 0.09, dur: 0.22)]
        case .wrong: return [Note(freq: 220, at: 0, dur: 0.16, wave: .square, vol: 0.18, slide: 180), Note(freq: 165, at: 0.12, dur: 0.22, wave: .square, vol: 0.18, slide: 140)]
        case .learn: return [Note(freq: 523, at: 0, dur: 0.1, wave: .triangle, vol: 0.4), Note(freq: 784, at: 0.07, dur: 0.16, wave: .triangle, vol: 0.4)]
        case .combo: return [880, 1109, 1319, 1760].enumerated().map { Note(freq: $1, at: Double($0) * 0.05, dur: 0.12, vol: 0.38) }
        case .complete: return [523, 659, 784, 1047, 1319].enumerated().map { Note(freq: $1, at: Double($0) * 0.09, dur: $0 == 4 ? 0.5 : 0.18, wave: .triangle, vol: 0.45) }
        case .start: return [Note(freq: 392, at: 0, dur: 0.1, vol: 0.4), Note(freq: 587, at: 0.08, dur: 0.18, vol: 0.4)]
        case .micOn: return [Note(freq: 740, at: 0, dur: 0.09, vol: 0.4, slide: 1110)]
        case .micOff: return [Note(freq: 1110, at: 0, dur: 0.09, vol: 0.35, slide: 700)]
        case .send: return [Note(freq: 600, at: 0, dur: 0.09, vol: 0.3, slide: 1200)]
        case .receive: return [Note(freq: 988, at: 0, dur: 0.07, vol: 0.28), Note(freq: 1319, at: 0.06, dur: 0.1, vol: 0.25)]
        case .ready: return [Note(freq: 659, at: 0, dur: 0.1, vol: 0.35), Note(freq: 988, at: 0.08, dur: 0.2, vol: 0.35)]
        }
    }

    private static func wav(_ notes: [Note], rate: Double = 44_100) -> Data {
        let total = (notes.map { $0.at + $0.dur }.max() ?? 0.1) + 0.03
        let count = Int(total * rate)
        var samples = [Double](repeating: 0, count: count)
        for n in notes {
            let start = Int(n.at * rate), len = Int(n.dur * rate)
            var phase = 0.0
            for i in 0..<len where start + i < count {
                let t = Double(i) / rate
                let f = n.slide.map { n.freq * pow($0 / n.freq, t / n.dur) } ?? n.freq
                phase += 2 * .pi * f / rate
                let raw: Double
                switch n.wave {
                case .sine: raw = sin(phase)
                case .triangle: raw = 2 / .pi * asin(sin(phase))
                case .square: raw = sin(phase) >= 0 ? 1 : -1
                }
                // Hızlı giriş, üstel sönüm
                let attack = min(1, t / 0.012)
                let decay = exp(-5 * t / n.dur)
                samples[start + i] += raw * n.vol * attack * decay
            }
        }
        var pcm = Data(capacity: count * 2)
        for v in samples {
            var s = Int16(max(-1, min(1, v)) * 32_000).littleEndian
            withUnsafeBytes(of: &s) { pcm.append(contentsOf: $0) }
        }
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + pcm.count))
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate) * 2); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(pcm.count))
        d.append(pcm)
        return d
    }
}
