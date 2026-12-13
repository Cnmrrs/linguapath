import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Kilitli bir uygulama açılmaya çalışıldığında görünen özel ekran.
class LessonLockShieldConfiguration: ShieldConfigurationDataSource {
    private func makeConfiguration() -> ShieldConfiguration {
        let snap = SharedStore.shared.snapshot
        let remaining = max(0, snap.dailyMinutesGoal - snap.minutes(on: Date()))
        let streak = snap.displayedStreak(on: Date())

        let subtitle = T(
            "Bugünkü \(snap.targetName) hedefin henüz tamamlanmadı (\(remaining) dk kaldı). LinguaPath'i aç, dersini yap — uygulamaların hemen açılsın.\(streak > 0 ? " 🔥 \(streak) günlük serin seni bekliyor!" : "")",
            "Today's \(snap.targetName) goal isn't done yet (\(remaining) min left). Open LinguaPath, do your lesson and your apps unlock right away.\(streak > 0 ? " 🔥 Your \(streak)-day streak is waiting!" : "")"
        )

        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: UIColor(red: 0.12, green: 0.08, blue: 0.30, alpha: 0.92),
            icon: UIImage(systemName: "lock.circle.fill")?.withTintColor(.white, renderingMode: .alwaysOriginal),
            title: ShieldConfiguration.Label(text: T("Önce dersini bitir! \(snap.targetFlag)", "Finish your lesson first! \(snap.targetFlag)"), color: .white),
            subtitle: ShieldConfiguration.Label(text: subtitle, color: UIColor.white.withAlphaComponent(0.85)),
            primaryButtonLabel: ShieldConfiguration.Label(text: T("Tamam, derse gidiyorum", "OK, going to my lesson"), color: .white),
            primaryButtonBackgroundColor: UIColor(red: 0.42, green: 0.30, blue: 0.95, alpha: 1),
            secondaryButtonLabel: nil
        )
    }

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration()
    }
}
