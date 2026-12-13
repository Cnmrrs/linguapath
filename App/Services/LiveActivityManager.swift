import Foundation
import ActivityKit

/// Kilit ekranı ve Dynamic Island için Canlı Etkinlikler.
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private var lessonActivity: Activity<LessonActivityAttributes>?
    private var countdownActivity: Activity<LessonActivityAttributes>?

    private var enabled: Bool { ActivityAuthorizationInfo().areActivitiesEnabled }

    // MARK: Ders

    func startLesson(title: String, flag: String, skillIcon: String, total: Int, streak: Int) {
        guard enabled else { return }
        endLesson(xp: 0, streak: streak, immediately: true)
        let attributes = LessonActivityAttributes(title: title, targetFlag: flag, skillIcon: skillIcon)
        let state = LessonActivityAttributes.ContentState(mode: .lesson, completed: 0, total: total, xp: 0, streak: streak,
                                                          status: T("Ders başladı 💪", "Lesson started 💪"), deadline: nil)
        lessonActivity = try? Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: nil), pushType: nil)
    }

    func updateLesson(completed: Int, total: Int, xp: Int, streak: Int, status: String) {
        guard let activity = lessonActivity else { return }
        let state = LessonActivityAttributes.ContentState(mode: .lesson, completed: completed, total: total, xp: xp, streak: streak, status: status, deadline: nil)
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }

    func endLesson(xp: Int, streak: Int, immediately: Bool = false) {
        guard let activity = lessonActivity else { return }
        lessonActivity = nil
        let state = LessonActivityAttributes.ContentState(mode: .lesson, completed: 1, total: 1, xp: xp, streak: streak,
                                                          status: T("Ders tamamlandı! +\(xp) XP 🎉", "Lesson complete! +\(xp) XP 🎉"), deadline: nil)
        Task {
            await activity.end(ActivityContent(state: state, staleDate: nil),
                               dismissalPolicy: immediately ? .immediate : .after(Date().addingTimeInterval(15 * 60)))
        }
    }

    // MARK: Günlük hedef geri sayımı

    /// Uygulama arka plana geçtiğinde ve hedef tamamlanmadıysa çağrılır.
    func startCountdownIfNeeded(profile: UserProfile, streak: Int, minutesLeft: Int) {
        guard enabled, countdownActivity == nil, Activity<LessonActivityAttributes>.activities.allSatisfy({ $0.content.state.mode != .countdown }) else { return }
        let store = SharedStore.shared
        let cal = Calendar.current
        var deadline = cal.date(bySettingHour: 23, minute: 59, second: 0, of: Date()) ?? Date()
        var status = streak > 0 ? T("🔥 \(streak) günlük serini koru!", "🔥 Keep your \(streak)-day streak!") : T("Bugünkü hedefini tamamla!", "Complete today's goal!")
        if store.restrictionEnabled && store.restrictionMode == .deadline,
           let d = cal.date(bySettingHour: store.deadlineHour, minute: store.deadlineMinute, second: 0, of: Date()), d > Date() {
            deadline = d
            status = T("🔒 Uygulamaların kilitlenmeden dersini yap", "🔒 Do your lesson before apps lock")
        }
        guard deadline > Date() else { return }
        let attributes = LessonActivityAttributes(title: T("Günlük hedef", "Daily goal"), targetFlag: profile.target.flag, skillIcon: "flame.fill")
        let state = LessonActivityAttributes.ContentState(mode: .countdown, completed: max(0, profile.dailyMinutes - minutesLeft), total: profile.dailyMinutes,
                                                          xp: 0, streak: streak, status: status, deadline: deadline)
        countdownActivity = try? Activity.request(attributes: attributes, content: ActivityContent(state: state, staleDate: deadline), pushType: nil)
    }

    func endCountdown() {
        countdownActivity = nil
        for activity in Activity<LessonActivityAttributes>.activities where activity.content.state.mode == .countdown {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
