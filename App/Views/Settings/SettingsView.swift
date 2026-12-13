import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var app
    @State private var confirmReset = false
    @State private var reminder = Date()
    @AppStorage("lp-sfx") private var soundEffects = true

    var body: some View {
        NavigationStack {
            Form {
                AccountSection()
                if let profile = app.profile {
                    Section {
                        NavigationLink {
                            LanguagesView()
                        } label: {
                            LabeledContent(T("Dillerim", "My Languages"), value: profile.languages.map(\.code.flag).joined(separator: " "))
                        }
                        NavigationLink {
                            EditLearningView(profile: profile)
                        } label: {
                            LabeledContent(T("Seviye ve amaç", "Level & goal"), value: "\(profile.level.cefr) · \(profile.goal.title)")
                        }
                        if profile.languages.contains(where: { $0.code.usesCyrillic }) {
                            Picker(T("Latin harfleri", "Latin letters"), selection: Binding(
                                get: { profile.translit }, set: { app.setTranslit($0) })) {
                                ForEach(TranslitMode.allCases) { Text($0.title).tag($0) }
                            }
                        }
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
                    } header: {
                        Text(T("Öğrenme", "Learning"))
                    } footer: {
                        if profile.languages.contains(where: { $0.code.usesCyrillic }) {
                            Text(T("Kiril alfabesini öğrenene kadar Rusça kelimeleri Latin harfleriyle de gör ve öyle yaz.", "See Russian words in Latin letters too, and type them that way, until you learn Cyrillic."))
                        }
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
                                app.updateProfile(p)
                                if p.target.rawValue == newLang.rawValue {
                                    // Arayüz dili öğrenilen dille aynı olamaz: başka bir dile geç
                                    let next = p.languages.map(\.code).first { $0.rawValue != newLang.rawValue } ?? newLang.learnableLanguages[0]
                                    Task {
                                        await app.switchLanguage(to: next)
                                        app.removeLanguage(p.target)
                                    }
                                }
                            })) {
                            ForEach(AppLanguage.allCases) { Text("\($0.flag) \($0.nativeName)").tag($0) }
                        }
                    }

                    AppearanceSection()

                    Section {
                        Toggle(isOn: $soundEffects) {
                            Label(T("Ses efektleri", "Sound effects"), systemImage: "speaker.wave.2.fill")
                        }
                        .onChange(of: soundEffects) { _, on in if on { SoundFX.play(.select) } }
                    } footer: {
                        Text(T("Doğru, yanlış, ders bitti ve mikrofon sesleri.", "Sounds for correct, wrong, lesson complete and the mic."))
                    }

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
            Section(T("Aktif dil", "Active language")) {
                LabeledContent(T("Dil", "Language"), value: "\(profile.target.flag) \(profile.target.localizedName)")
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
                    let needsPlan = old?.goal != profile.goal || old?.skills != profile.skills
                        || old?.level != profile.level || old?.goalDetails != profile.goalDetails
                    if needsPlan { Task { await app.regeneratePlan(replaceOnFailure: false) } }
                    dismiss()
                } label: {
                    Text(T("Kaydet ve planımı güncelle", "Save and update my plan")).frame(maxWidth: .infinity).bold()
                }
            } footer: {
                Text(T("Amaç, seviye veya beceriler değişirse yapay zekâ sana yeni bir plan hazırlar.", "If goal, level or skills change, the AI builds you a new plan."))
            }
        }
        .navigationTitle(T("Seviye ve amaç", "Level & goal"))
    }
}

// MARK: - Dillerim (birden fazla dil)

struct LanguagesView: View {
    @Environment(AppState.self) private var app
    @State private var adding: TargetLanguage?
    @State private var level: ProficiencyLevel = .beginner

    var body: some View {
        if let profile = app.profile {
            let available = profile.appLanguage.learnableLanguages.filter { c in !profile.languages.contains { $0.code == c } }
            Form {
                Section {
                    ForEach(profile.languages) { entry in
                        Button {
                            Task { await app.switchLanguage(to: entry.code) }
                        } label: {
                            HStack(spacing: 12) {
                                Text(entry.code.flag).font(.title2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.code.localizedName).font(.body.weight(entry.code == profile.target ? .semibold : .regular))
                                        .foregroundStyle(entry.code == profile.target ? Color.brand : .primary)
                                    Text("\(entry.level.cefr) · \(entry.level.title)").font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if entry.code == profile.target {
                                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Color.brand)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(entry.code == profile.target ? .isSelected : [])
                        .deleteDisabled(entry.code == profile.target)
                    }
                    .onDelete { offsets in
                        for i in offsets { app.removeLanguage(profile.languages[i].code) }
                    }
                } footer: {
                    Text(T("Bir dile dokunarak ona geç. Her dilin kendi planı ve seviyesi var; seri ve XP ortaktır. Kaldırmak için sola kaydır.",
                           "Tap a language to switch to it. Each language has its own plan and level; streak and XP are shared. Swipe left to remove."))
                }

                if !available.isEmpty {
                    Section(T("Dil ekle", "Add a language")) {
                        ForEach(available) { code in
                            Button {
                                adding = adding == code ? nil : code
                            } label: {
                                HStack(spacing: 12) {
                                    Text(code.flag).font(.title2)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(code.localizedName)
                                        Text(code.nativeName).font(.subheadline).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: adding == code ? "checkmark" : "plus")
                                        .foregroundStyle(adding == code ? Color.brand : .secondary)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if let adding {
                        Section {
                            Picker(T("\(adding.localizedName) seviyen", "Your \(adding.localizedName) level"), selection: $level) {
                                ForEach(ProficiencyLevel.allCases) { Text("\($0.cefr) · \($0.title)").tag($0) }
                            }
                            Button {
                                let code = adding
                                self.adding = nil
                                Task { await app.addLanguage(code, level: level) }
                            } label: {
                                Text(T("\(adding.localizedName) ekle ve başla", "Add \(adding.localizedName) and start")).frame(maxWidth: .infinity).bold()
                            }
                        }
                    }
                }
            }
            .navigationTitle(T("Dillerim", "My Languages"))
        }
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
