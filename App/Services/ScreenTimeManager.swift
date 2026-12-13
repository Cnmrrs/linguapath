import Foundation
import FamilyControls
import DeviceActivity
import ManagedSettings
import Observation

/// Ekran Süresi (Family Controls) entegrasyonu: yetki, uygulama seçimi ve günlük zamanlama.
@MainActor
@Observable
final class ScreenTimeManager {
    static let shared = ScreenTimeManager()

    var selection = FamilyActivitySelection()
    var isAuthorized = false

    /// Acil durum kilit açma bedeli (elmas)
    static let emergencyUnlockCost = 50

    init() {
        selection = LessonLock.loadSelection() ?? FamilyActivitySelection()
        isAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
    }

    var selectionCount: Int {
        selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count
    }

    var isLockedNow: Bool { SharedStore.shared.isLocked }

    @discardableResult
    func requestAuthorization() async -> Bool {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
        } catch {
            print("FamilyControls authorization failed: \(error)")
        }
        isAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
        return isAuthorized
    }

    func saveSelection(_ newSelection: FamilyActivitySelection) {
        selection = newSelection
        SharedStore.shared.activitySelectionData = try? JSONEncoder().encode(newSelection)
        reschedule()
    }

    /// Günlük izleme aralığını (yeniden) kurar. Uygulama kapalıyken kilidi
    /// DeviceActivityMonitor eklentisi uygular.
    func reschedule() {
        let center = DeviceActivityCenter()
        center.stopMonitoring([.dailyLesson])

        let store = SharedStore.shared
        guard store.restrictionEnabled, isAuthorized, selectionCount > 0 else {
            LessonLock.clear()
            return
        }

        let strict = store.restrictionMode == .strict
        // DeviceActivity aralıkları en az 15 dk olmalı: son saat en geç 23:30
        let hour = strict ? 0 : min(store.deadlineHour, 23)
        let minute = strict ? 0 : (store.deadlineHour >= 23 ? min(store.deadlineMinute, 30) : store.deadlineMinute)
        let schedule = DeviceActivitySchedule(
            intervalStart: DateComponents(hour: hour, minute: minute),
            intervalEnd: DateComponents(hour: 23, minute: 59),
            repeats: true
        )
        do {
            try center.startMonitoring(.dailyLesson, during: schedule)
        } catch {
            print("DeviceActivity monitoring failed: \(error)")
        }
        enforceNow()
    }

    func enforceNow() {
        guard isAuthorized else { return }
        LessonLock.enforce()
    }

    func emergencyUnlock() {
        SharedStore.shared.emergencyUnlockDay = SharedStore.dayKey(Date())
        LessonLock.clear()
    }
}
