import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @State private var confirmReset = false
    @State private var reminder = Date()

    var body: some View {
        NavigationStack {
            Form {
                AccountSection()
                if let profile = app.profile {
                    Section(T("Öğrenme", "Learning")) {
                        NavigationLink {
                            EditLearningView(profile: profile)
                        } label: {
                            LabeledContent(T("Dil ve amaç", "Language & goal"), value: "\(profile.target.flag) \(profile.goal.title)")
                        }
                        LabeledContent(T("Seviye", "Level"), value: profile.level.cefr)
                        LabeledContent(T("Günlük hedef", "Daily goal"), value: T("\(profile.dailyMinutes) dk", "\(profile.dailyMinutes) min"))
                        Button {
                            Task { await app.regeneratePlan(replaceOnFailure: false) }
                        } label: {
                            HStack {
                                Label(T("Planı yeniden oluştur", "Regenerate plan"), systemImage: "wand.and.stars")
                                if app.isRegeneratingPlan { Spacer(); ProgressView() }
                            }
                        }
                        .disabled(app.isRegeneratingPlan)
                    }

                    Section {
                        NavigationLink {
                            AISettingsView(profile: profile)
                        } label: {
                            LabeledContent(T("Sağlayıcı", "Provider"), value: "\(profile.aiProvider.displayName) · \(profile.aiModel)")
                        }
                    } header: {
                        Text(T("Yapay zekâ", "AI"))
                    } footer: {
                        if !AIService.shared.hasKey(for: profile) {
                            Text(T("⚠️ API anahtarı eklenmemiş. Dersler için gerekli.", "⚠️ No API key yet. Required for lessons.")).foregroundStyle(Color.danger)
                        }
                    }

                    Section(T("Bildirimler", "Notifications")) {
                        DatePicker(T("Günlük hatırlatıcı", "Daily reminder"), selection: $reminder, displayedComponents: .hourAndMinute)
                            .onChange(of: reminder) { _, newValue in
                                var p = profile
                                let c = Calendar.current.dateComponents([.hour, .minute], from: newValue)
                                p.reminderHour = c.hour ?? 19
                                p.reminderMinute = c.minute ?? 0
                                if p != profile { app.updateProfile(p) }
                            }
                    }

                    Section {
                        NavigationLink {
                            ScrollView { RestrictionConfigView().padding() }
                                .navigationTitle(T("Uygulama kısıtlama", "App restriction"))
                                .onDisappear { app.syncShared() }
                        } label: {
                            LabeledContent(T("Uygulama kısıtlama", "App restriction"),
                                           value: SharedStore.shared.restrictionEnabled ? T("Açık", "On") : T("Kapalı", "Off"))
                        }
                    } footer: {
                        Text(T("Günlük hedefini tamamlamazsan seçtiğin uygulamalar Ekran Süresi ile kilitlenir.", "If you miss your daily goal, chosen apps are locked via Screen Time."))
                    }

                    Section(T("Uygulama dili", "App language")) {
                        Picker(T("Dil", "Language"), selection: Binding(
                            get: { profile.appLanguage },
                            set: { newLang in
                                var p = profile
                                p.appLanguage = newLang
                                if p.target.rawValue == newLang.rawValue {
                                    // Arayüz dili öğrenilen dille aynı olamaz
                                    p.target = newLang.learnableLanguages[0]
                                }
                                let targetChanged = p.target != profile.target
                                app.updateProfile(p)
                                if targetChanged { Task { await app.regeneratePlan(replaceOnFailure: true) } }
                            })) {
                            ForEach(AppLanguage.allCases) { Text("\($0.flag) \($0.nativeName)").tag($0) }
                        }
                    }

                    AppearanceSection()

                    Section(T("Siri & Widget", "Siri & Widgets")) {
                        Label(T("\"Hey Siri, LinguaPath dersimi başlat\"", "\"Hey Siri, start my lesson in LinguaPath\""), systemImage: "mic.fill")
                        Label(T("\"Hey Siri, LinguaPath serim kaç gün\"", "\"Hey Siri, what's my LinguaPath streak\""), systemImage: "flame.fill")
                        Label(T("Ana ekran ve kilit ekranına widget ekleyebilirsin", "Add widgets to your Home and Lock Screen"), systemImage: "square.grid.2x2.fill")
                    }
                    .font(.subheadline)
                }

                Section {
                    Button(T("Tüm verileri sıfırla", "Reset all data"), role: .destructive) { confirmReset = true }
                }
            }
            .navigationTitle(T("Ayarlar", "Settings"))
            .onAppear {
                if let p = app.profile {
                    reminder = Calendar.current.date(bySettingHour: p.reminderHour, minute: p.reminderMinute, second: 0, of: Date()) ?? Date()
                }
            }
            .confirmationDialog(T("Tüm ilerlemen, planın ve API anahtarların silinecek.", "All progress, your plan and API keys will be deleted."),
                                isPresented: $confirmReset, titleVisibility: .visible) {
                Button(T("Sıfırla", "Reset"), role: .destructive) { app.resetAll() }
            }
        }
    }
}

// MARK: - Öğrenme profili düzenleme

struct EditLearningView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var profile: UserProfile

    var body: some View {
        Form {
            Section(T("Öğrenilen dil", "Learning")) {
                Picker(T("Dil", "Language"), selection: $profile.target) {
                    ForEach(profile.appLanguage.learnableLanguages) { Text("\($0.flag) \($0.localizedName)").tag($0) }
                }
                Picker(T("Seviye", "Level"), selection: $profile.level) {
                    ForEach(ProficiencyLevel.allCases) { Text("\($0.cefr) · \($0.title)").tag($0) }
                }
            }
            Section(T("Amaç", "Goal")) {
                Picker(T("Amaç", "Goal"), selection: $profile.goal) {
                    ForEach(LearningGoal.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                }
                TextField(T("Amacını kendi cümlelerinle anlat", "Describe your goal in your own words"), text: $profile.goalDetails, axis: .vertical)
                    .lineLimit(2...4)
            }
            Section(T("Beceriler", "Skills")) {
                ForEach(Skill.allCases) { skill in
                    Toggle(isOn: Binding(
                        get: { profile.skills.contains(skill) },
                        set: { on in
                            if on { profile.skills.append(skill) } else if profile.skills.count > 1 { profile.skills.removeAll { $0 == skill } }
                            profile.skills = Skill.allCases.filter { profile.skills.contains($0) }
                        })) {
                        Label(skill.title, systemImage: skill.icon)
                    }
                    .tint(skill.color)
                }
            }
            Section(T("Günlük hedef", "Daily goal")) {
                Picker(T("Dakika", "Minutes"), selection: $profile.dailyMinutes) {
                    ForEach([5, 10, 15, 20, 30], id: \.self) { Text(T("\($0) dk", "\($0) min")).tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section {
                Button {
                    let old = app.profile
                    app.updateProfile(profile)
                    let needsPlan = old?.target != profile.target || old?.goal != profile.goal || old?.skills != profile.skills
                        || old?.level != profile.level || old?.goalDetails != profile.goalDetails
                    if needsPlan { Task { await app.regeneratePlan(replaceOnFailure: old?.target != profile.target) } }
                    dismiss()
                } label: {
                    Text(T("Kaydet ve planımı güncelle", "Save and update my plan")).frame(maxWidth: .infinity).bold()
                }
            } footer: {
                Text(T("Dil, amaç, seviye veya beceriler değişirse yapay zekâ sana yeni bir plan hazırlar.", "If language, goal, level or skills change, the AI builds you a new plan."))
            }
        }
        .navigationTitle(T("Dil ve amaç", "Language & goal"))
    }
}

// MARK: - Yapay zekâ ayarları

struct AISettingsView: View {
    @Environment(AppState.self) private var app
    @Environment(\.dismiss) private var dismiss
    let profile: UserProfile
    @State private var provider: AIProviderKind
    @State private var model: String
    @State private var apiKey: String

    init(profile: UserProfile) {
        self.profile = profile
        _provider = State(initialValue: profile.aiProvider)
        _model = State(initialValue: profile.aiModel)
        _apiKey = State(initialValue: KeychainHelper.load(account: profile.aiProvider.rawValue) ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                AIConfigForm(provider: $provider, model: $model, apiKey: $apiKey)
                Button(T("Kaydet", "Save")) {
                    app.storeAPIKey(apiKey, provider: provider)
                    var p = app.profile ?? profile
                    p.aiProvider = provider
                    p.aiModel = model.trimmingCharacters(in: .whitespaces).isEmpty ? provider.defaultModel : model
                    app.updateProfile(p)
                    app.toast = T("✅ Yapay zekâ ayarları kaydedildi", "✅ AI settings saved")
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .padding()
        }
        .navigationTitle(T("Yapay zekâ", "AI"))
    }
}
