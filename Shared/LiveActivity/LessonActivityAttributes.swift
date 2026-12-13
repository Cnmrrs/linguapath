import Foundation
import ActivityKit

/// Canlı Etkinlik: ders sırasında ilerleme veya günlük hedef için geri sayım.
struct LessonActivityAttributes: ActivityAttributes {
    enum Mode: String, Codable, Hashable {
        /// Ders sürüyor: 3/10 soru, kazanılan XP
        case lesson
        /// Günlük hedef tamamlanmadı: son saate geri sayım
        case countdown
    }

    public struct ContentState: Codable, Hashable {
        var mode: Mode
        var completed: Int
        var total: Int
        var xp: Int
        var streak: Int
        var status: String
        var deadline: Date?
    }

    var title: String
    var targetFlag: String
    var skillIcon: String
}
