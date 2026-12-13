import SwiftUI
import UserNotifications

@main
struct LinguaPathApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()
    @State private var router = AppRouter.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .overlay(alignment: .top) { NetworkActivityBar() }
                .environment(appState)
                .environment(router)
                .onOpenURL { router.handle($0) }
        }
    }
}

/// Bildirime dokunulunca derse yönlendirme
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if response.notification.request.content.userInfo["route"] as? String == "lesson" {
            await MainActor.run { AppRouter.shared.pending = .lesson }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

struct RootView: View {
    @Environment(AppState.self) private var app
    @AppStorage(AppearancePrefs.themeKey) private var theme = AppTheme.system.rawValue
    @Environment(AppRouter.self) private var router
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var app = app
        Group {
            if app.profile == nil {
                OnboardingFlow()
            } else {
                MainTabView()
            }
        }
        .id(app.profile?.appLanguage ?? SharedStore.shared.appLanguage)
        .tint(.brand)
        .preferredColorScheme(AppTheme(rawValue: theme)?.colorScheme)
        .task { await app.startCloud() }
        .onChange(of: scenePhase) { _, phase in app.handleScenePhase(phase) }
        .onChange(of: router.pending) { _, route in handle(route) }
        .onAppear { handle(router.pending) }
        .fullScreenCover(item: $app.activeLesson) { spec in
            LessonView(spec: spec)
        }
        .overlay(alignment: .top) { ToastView(message: $app.toast) }
    }

    private func handle(_ route: AppRouter.Route?) {
        guard let route, app.profile != nil else { return }
        router.pending = nil
        switch route {
        case .lesson:
            if app.activeLesson == nil { app.startNextLesson() }
        case .tutor:
            app.activeLesson = nil
            app.selectedTab = .practice
            app.openFreeTutor = true
        case .stats:
            app.selectedTab = .stats
        }
    }
}

struct MainTabView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        @Bindable var app = app
        TabView(selection: $app.selectedTab) {
            HomeView()
                .tabItem { Label(T("Bugün", "Today"), systemImage: "house.fill") }
                .tag(AppState.Tab.home)
            PracticeView()
                .tabItem { Label(T("Pratik", "Practice"), systemImage: "bubble.left.and.bubble.right.fill") }
                .tag(AppState.Tab.practice)
            StatsView()
                .tabItem { Label(T("İlerleme", "Progress"), systemImage: "chart.bar.fill") }
                .tag(AppState.Tab.stats)
            SettingsView()
                .tabItem { Label(T("Ayarlar", "Settings"), systemImage: "gearshape.fill") }
                .tag(AppState.Tab.settings)
        }
        .tint(Color.brand)
        .minimizingTabBar()
    }
}
