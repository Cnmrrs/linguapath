import Foundation
import UserNotifications

/// Günlük hatırlatıcılar ve "serin tehlikede" bildirimleri.
/// Tekrarlayan bildirim yerine önümüzdeki 7 gün ayrı ayrı planlanır;
/// böylece hedef tamamlanan günün bildirimi iptal edilebilir.
enum NotificationService {
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func reschedule(profile: UserProfile, goalMetToday: Bool, streak: Int) {
        let center = UNUserNotificationCenter.current()
        center.getPendingNotificationRequests { requests in
            let ours = requests.map(\.identifier).filter { $0.hasPrefix("reminder-") || $0.hasPrefix("risk-") }
            center.removePendingNotificationRequests(withIdentifiers: ours)

            let cal = Calendar.current
            let store = SharedStore.shared
            for offset in 0..<7 {
                guard let day = cal.date(byAdding: .day, value: offset, to: Date()) else { continue }
                if offset == 0 && goalMetToday { continue }
                let key = SharedStore.dayKey(day)

                // Hatırlatıcı
                if let fire = cal.date(bySettingHour: profile.reminderHour, minute: profile.reminderMinute, second: 0, of: day), fire > Date() {
                    let content = UNMutableNotificationContent()
                    content.title = T("\(profile.target.flag) Ders zamanı!", "\(profile.target.flag) Lesson time!")
                    content.body = MotivationLibrary.daily(for: profile)
                    content.sound = .default
                    content.userInfo = ["route": "lesson"]
                    schedule(id: "reminder-\(key)", content: content, date: fire, center: center)
                }

                // Son saatten 1 saat önce: seri / kilit uyarısı
                let deadlineHour = store.restrictionEnabled && store.restrictionMode == .deadline ? store.deadlineHour : 22
                let deadlineMinute = store.restrictionEnabled && store.restrictionMode == .deadline ? store.deadlineMinute : 0
                if let deadline = cal.date(bySettingHour: deadlineHour, minute: deadlineMinute, second: 0, of: day),
                   let risk = cal.date(byAdding: .hour, value: -1, to: deadline), risk > Date() {
                    let content = UNMutableNotificationContent()
                    content.title = T("🔥 Serin tehlikede!", "🔥 Your streak is at risk!")
                    if store.restrictionEnabled {
                        content.body = T("1 saat içinde dersini yapmazsan seçtiğin uygulamalar kilitlenecek. Şimdi \(profile.dailyMinutes) dakikanı ayır!",
                                         "Do your lesson within the hour or your selected apps will be locked. Take \(profile.dailyMinutes) minutes now!")
                    } else {
                        content.body = streak > 0
                            ? T("\(streak) günlük serini kaybetme! Sadece \(profile.dailyMinutes) dakika.", "Don't lose your \(streak)-day streak! Just \(profile.dailyMinutes) minutes.")
                            : T("Bugün yeni bir seri başlatmak için harika bir gün.", "Today is a great day to start a new streak.")
                    }
                    content.sound = .default
                    content.interruptionLevel = .timeSensitive
                    content.userInfo = ["route": "lesson"]
                    schedule(id: "risk-\(key)", content: content, date: risk, center: center)
                }
            }
        }
    }

    static func cancelToday() {
        let key = SharedStore.dayKey(Date())
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["reminder-\(key)", "risk-\(key)"])
    }

    private static func schedule(id: String, content: UNNotificationContent, date: Date, center: UNUserNotificationCenter) {
        let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }
}
