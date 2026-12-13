import DeviceActivity
import ManagedSettings
import Foundation

/// Uygulama kapalıyken bile sistem tarafından çalıştırılır.
/// Son saat geldiğinde günlük hedef tamamlanmadıysa uygulamaları kilitler,
/// gün sonunda kilidi kaldırır (ertesi gün yeni bir şans).
class LessonLockMonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        guard activity == .dailyLesson else { return }
        LessonLock.enforce()
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity == .dailyLesson else { return }
        LessonLock.clear()
    }
}
