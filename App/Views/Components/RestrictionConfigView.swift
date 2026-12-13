import SwiftUI
import FamilyControls

/// Ders yapılmazsa kısıtlanacak uygulamaların ayarı (onboarding + ayarlar)
struct RestrictionConfigView: View {
    @State private var screenTime = ScreenTimeManager.shared
    @State private var enabled = SharedStore.shared.restrictionEnabled
    @State private var mode = SharedStore.shared.restrictionMode
    @State private var deadline: Date = {
        let s = SharedStore.shared
        return Calendar.current.date(bySettingHour: s.deadlineHour, minute: s.deadlineMinute, second: 0, of: Date()) ?? Date()
    }()
    @State private var showPicker = false
    @State private var selection = ScreenTimeManager.shared.selection
    @State private var authError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle(isOn: $enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Uygulama kısıtlamasını aç", "Enable app restriction")).font(.headline)
                    Text(T("Günlük hedefini tamamlamazsan seçtiğin uygulamalar kilitlenir.", "If you miss your daily goal, the apps you choose get locked."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .tint(.brand)
            .card()

            if enabled {
                Button {
                    Task {
                        if !screenTime.isAuthorized { await screenTime.requestAuthorization() }
                        if screenTime.isAuthorized { showPicker = true }
                        else { authError = T("Ekran Süresi izni verilmedi. Ayarlar > Ekran Süresi'nden kontrol et.", "Screen Time permission was not granted. Check Settings > Screen Time.") }
                    }
                } label: {
                    HStack {
                        Image(systemName: "apps.iphone").font(.title2).foregroundStyle(Color.brand)
                        VStack(alignment: .leading) {
                            Text(T("Kısıtlanacak uygulamaları seç", "Choose apps to restrict")).font(.headline)
                            Text(screenTime.selectionCount == 0
                                 ? T("Henüz seçilmedi (ör. Instagram, TikTok, oyunlar)", "None yet (e.g. Instagram, TikTok, games)")
                                 : T("\(screenTime.selectionCount) uygulama/kategori seçili", "\(screenTime.selectionCount) apps/categories selected"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .card()
                }
                .buttonStyle(.plain)

                if let authError {
                    Text(authError).font(.caption).foregroundStyle(Color.danger)
                }

                VStack(spacing: 10) {
                    ForEach(RestrictionMode.allCases) { m in
                        SelectableCard(selected: mode == m) { mode = m } content: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(m.title).font(.headline)
                                Text(m.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if mode == .deadline {
                    DatePicker(T("Son saat", "Deadline"), selection: $deadline, displayedComponents: .hourAndMinute)
                        .font(.headline)
                        .card()
                    Text(T("Bu saate kadar günlük hedefini tamamlamazsan uygulamalar gün sonuna kadar (veya dersini bitirene kadar) kilitlenir.",
                           "If you haven't hit your daily goal by this time, apps lock until midnight (or until you finish your lesson)."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .familyActivityPicker(isPresented: $showPicker, selection: $selection)
        .onChange(of: selection) { _, newValue in screenTime.saveSelection(newValue) }
        .onChange(of: enabled) { _, newValue in
            SharedStore.shared.restrictionEnabled = newValue
            if newValue && !screenTime.isAuthorized {
                Task { await screenTime.requestAuthorization(); screenTime.reschedule() }
            } else {
                screenTime.reschedule()
            }
        }
        .onChange(of: mode) { _, newValue in
            SharedStore.shared.restrictionMode = newValue
            screenTime.reschedule()
        }
        .onChange(of: deadline) { _, newValue in
            var comps = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            // DeviceActivity aralığı en az 15 dk olmalı → en geç 23:30
            if (comps.hour ?? 0) == 23 && (comps.minute ?? 0) > 30 { comps.minute = 30 }
            SharedStore.shared.deadlineHour = comps.hour ?? 21
            SharedStore.shared.deadlineMinute = comps.minute ?? 0
            screenTime.reschedule()
        }
    }
}
