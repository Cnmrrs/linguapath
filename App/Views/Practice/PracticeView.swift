import SwiftUI

struct PracticeView: View {
    @Environment(AppState.self) private var app
    @State private var path: [TutorScenario] = []

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let profile = app.profile {
                        tutorSection(profile)
                        skillSection(profile)
                        reviewSection(profile)
                    }
                }
                .padding()
            }
            .navigationTitle(T("Pratik", "Practice"))
            .navigationDestination(for: TutorScenario.self) { TutorChatView(scenario: $0) }
            .onChange(of: app.openFreeTutor) { _, open in
                if open { path = [.free()]; app.openFreeTutor = false }
            }
            .onAppear {
                if app.openFreeTutor { path = [.free()]; app.openFreeTutor = false }
            }
        }
    }

    private func tutorSection(_ profile: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("🤖 Yapay zekâ sohbet partneri", "🤖 AI conversation partner")).font(.title3.bold())
            Text(T("Amacına uygun gerçek hayat senaryolarında konuş. Hatalarını anında düzeltir.", "Talk through real-life scenarios for your goal. Get instant corrections."))
                .font(.subheadline).foregroundStyle(.secondary)

            NavigationLink(value: TutorScenario.free()) {
                HStack {
                    Text("💬").font(.largeTitle)
                    VStack(alignment: .leading) {
                        Text(T("Serbest sohbet", "Free conversation")).font(.headline)
                        Text(T("İstediğin her şey hakkında konuş", "Talk about anything you like")).font(.caption).opacity(0.9)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                }
                .foregroundStyle(.white)
                .padding()
                .background(LinearGradient.brand, in: RoundedRectangle(cornerRadius: 18))
            }
            .buttonStyle(.plain)

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(TutorScenario.scenarios(for: profile.goal)) { scenario in
                    NavigationLink(value: scenario) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(scenario.emoji).font(.largeTitle)
                            Text(scenario.title).font(.subheadline.bold()).foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
                        .card(padding: 14)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func skillSection(_ profile: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("⚡️ Hızlı beceri antrenmanı", "⚡️ Quick skill workout")).font(.title3.bold())
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(Skill.allCases) { skill in
                    Button {
                        app.activeLesson = .quickPractice(skill: skill, profile: profile)
                    } label: {
                        HStack {
                            Image(systemName: skill.icon).font(.title3).foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(skill.color, in: RoundedRectangle(cornerRadius: 10))
                            Text(skill.title).font(.subheadline.bold()).foregroundStyle(.primary)
                            Spacer()
                        }
                        .card(padding: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func reviewSection(_ profile: UserProfile) -> some View {
        if !app.progress.recentMistakes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(T("🔁 Hata tekrarı", "🔁 Mistake review")).font(.title3.bold())
                Button {
                    app.activeLesson = .review(mistakes: app.progress.recentMistakes, profile: profile)
                } label: {
                    HStack {
                        Image(systemName: "arrow.counterclockwise.circle.fill").font(.largeTitle).foregroundStyle(Color.flame)
                        VStack(alignment: .leading) {
                            Text(T("\(app.progress.recentMistakes.count) hatanı tekrar et", "Review \(app.progress.recentMistakes.count) mistakes")).font(.headline)
                            Text(T("Zayıf noktalarına özel yeni alıştırmalar", "Fresh exercises targeting your weak spots")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .card()
                }
                .buttonStyle(.plain)
            }
        }
    }
}
