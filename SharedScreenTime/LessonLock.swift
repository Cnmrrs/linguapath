import Foundation
import FamilyControls
import ManagedSettings
import DeviceActivity

extension DeviceActivityName {
    static let dailyLesson = DeviceActivityName("linguapath.dailyLesson")
}

extension ManagedSettingsStore.Name {
    static let lessonLock = ManagedSettingsStore.Name("linguapath.lessonLock")
}

/// Seçilen uygulamaları kilitleyip açan ortak mantık.
/// Hem ana uygulama hem de DeviceActivityMonitor eklentisi kullanır.
enum LessonLock {
    static func loadSelection() -> FamilyActivitySelection? {
        guard let data = SharedStore.shared.activitySelectionData else { return nil }
        return try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
    }

    /// Şu an kilit uygulanmalı mı?
    static func shouldLockNow(date: Date = Date()) -> Bool {
        let store = SharedStore.shared
        guard store.restrictionEnabled,
              !store.snapshot.goalMet(on: date),
              !store.isEmergencyUnlocked(on: date) else { return false }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        let nowMinutes = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
        let startMinutes = store.restrictionMode == .strict ? 0 : store.deadlineHour * 60 + store.deadlineMinute
        return nowMinutes >= startMinutes
    }

    static func apply() {
        guard let selection = loadSelection() else { return }
        let store = ManagedSettingsStore(named: .lessonLock)
        store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        store.shield.applicationCategories = selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
        store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        store.shield.webDomainCategories = selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
        SharedStore.shared.isLocked = true
    }

    static func clear() {
        ManagedSettingsStore(named: .lessonLock).clearAllSettings()
        SharedStore.shared.isLocked = false
    }

    static func enforce() {
        if shouldLockNow() { apply() } else { clear() }
    }
}
