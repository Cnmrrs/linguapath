import SwiftUI

struct PracticeView: View {
    @Environment(AppState.self) private var app
    @State private var path: [TutorScenario] = []

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    if let profile = app.profile {
                        tutorSection(profile)
                        skillSection(profile)
                        reviewSection(profile)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Color.groupedBackground)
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
            Text(T("Sohbet partneri", "Conversation Partner")).font(.title2.weight(.bold))
            Text(T("Amacına uygun gerçek hayat senaryolarında konuş. Hatalarını anında düzeltir.", "Talk through real-life scenarios for your goal. Get instant corrections."))
                .font(.subheadline).foregroundStyle(.secondary)

            NavigationLink(value: TutorScenario.free()) {
                HStack(spacing: 12) {
                    Image(systemName: "bubble.left.and.bubble.right.fill").font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(T("Serbest sohbet", "Free Conversation")).font(.headline)
                        Text(T("İstediğin her şey hakkında konuş", "Talk about anything you like")).font(.subheadline).foregroundStyle(.white.opacity(0.92))
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(20)
                .background(Color.accentFill, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            }
            .buttonStyle(PressableStyle())

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(TutorScenario.scenarios(for: profile.goal)) { scenario in
                    NavigationLink(value: scenario) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(scenario.emoji).font(.title)
                            Text(scenario.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: 90, alignment: .topLeading)
                        .padding(14)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }

    private func skillSection(_ profile: UserProfile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("Hızlı antrenman", "Quick Workout")).font(.title2.weight(.bold))
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(Skill.allCases) { skill in
                    Button {
                        app.activeLesson = .quickPractice(skill: skill, profile: profile)
                    } label: {
                        HStack(spacing: 12) {
                            SkillBadge(skill: skill, size: 36)
                            Text(skill.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
    }

    @ViewBuilder
    private func reviewSection(_ profile: UserProfile) -> some View {
        if !app.progress.recentMistakes.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(T("Hata tekrarı", "Mistake Review")).font(.title2.weight(.bold))
                Button {
                    app.activeLesson = .review(mistakes: app.progress.recentMistakes, profile: profile)
                } label: {
                    HStack {
                        Image(systemName: "arrow.counterclockwise").font(.body.weight(.semibold)).foregroundStyle(Color.brand)
                            .frame(width: 36, height: 36)
                            .background(Color.accentSoft, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(T("\(app.progress.recentMistakes.count) hatanı tekrar et", "Review \(app.progress.recentMistakes.count) mistakes")).font(.headline)
                            Text(T("Zayıf noktalarına özel yeni alıştırmalar", "Fresh exercises targeting your weak spots")).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .card()
                }
                .buttonStyle(PressableStyle())
            }
        }
    }
}
