import SwiftUI
import Charts

struct StatsView: View {
    @Environment(AppState.self) private var app
    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    levelCard
                    summaryGrid
                    weekChart
                    shopCard
                    achievements
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Color.groupedBackground)
            .navigationTitle(T("İlerleme", "Progress"))
        }
    }

    private var levelCard: some View {
        let xp = app.progress.totalXP
        let level = app.level
        return HStack(spacing: 16) {
            ZStack {
                RingView(progress: LevelSystem.progress(for: xp), lineWidth: 11, color: .success)
                VStack(spacing: 0) {
                    Text(T("Seviye", "Level")).font(.caption).foregroundStyle(.secondary)
                    Text("\(level)").font(.title.weight(.bold))
                }
            }
            .frame(width: 92, height: 92)
            .accessibilityElement(children: .combine)
            VStack(alignment: .leading, spacing: 4) {
                if let p = app.profile {
                    Text("\(p.target.flag) \(p.target.localizedName) · \(p.level.cefr)").font(.headline)
                    Label(p.goal.title, systemImage: p.goal.icon).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(T("Sonraki seviyeye \(LevelSystem.xpForLevel(level + 1) - xp) XP", "\(LevelSystem.xpForLevel(level + 1) - xp) XP to next level"))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .card()
    }

    private var summaryGrid: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            statTile("flame.fill", .flame, "\(app.currentStreak)", T("Günlük seri", "Day streak"))
            statTile("trophy.fill", .gold, "\(app.progress.bestStreak)", T("En iyi seri", "Best streak"))
            statTile("bolt.fill", .gold, "\(app.progress.totalXP)", T("Toplam XP", "Total XP"))
            statTile("book.closed.fill", .brand, "\(app.progress.lessonsCompleted)", T("Ders", "Lessons"))
            statTile("sparkles", .success, "\(app.progress.perfectLessons)", T("Hatasız", "Flawless"))
            statTile("bubble.left.fill", .gem, "\(app.progress.tutorMessages)", T("Sohbet mesajı", "Chat messages"))
        }
    }

    private func statTile(_ icon: String, _ color: Color, _ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).foregroundStyle(color)
            Text(value).font(.title2.weight(.bold)).monospacedDigit()
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var weekChart: some View {
        let data = app.lastSevenDays
        return VStack(alignment: .leading, spacing: 10) {
            Text(T("Son 7 gün", "Last 7 Days")).font(.headline)
            Chart(Array(data.enumerated()), id: \.offset) { _, day in
                BarMark(x: .value("Day", day.label), y: .value("XP", day.xp))
                    .foregroundStyle(day.isToday ? Color.brand : Color(.systemFill))
                    .cornerRadius(6)
                    .annotation(position: .top) {
                        if day.xp > 0 { Text("\(day.xp)").font(.caption).foregroundStyle(.secondary) }
                    }
            }
            .chartYAxis(.hidden)
            .frame(height: 160)
            Text(T("Bu hafta: \(data.reduce(0) { $0 + $1.xp }) XP · \(data.reduce(0) { $0 + $1.minutes }) dk",
                   "This week: \(data.reduce(0) { $0 + $1.xp }) XP · \(data.reduce(0) { $0 + $1.minutes }) min"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .card()
    }

    private var shopCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(T("Mağaza", "Shop")).font(.headline)
                Spacer()
                StatPill(icon: "diamond.fill", value: "\(app.progress.gems)", color: .gem)
            }
            HStack(spacing: 12) {
                Text("🧊").font(.largeTitle)
                VStack(alignment: .leading) {
                    Text(T("Seri dondurucu (\(app.progress.streakFreezes)/3)", "Streak freeze (\(app.progress.streakFreezes)/3)")).font(.subheadline.weight(.semibold))
                    Text(T("Bir gün kaçırırsan serin otomatik korunur.", "Protects your streak if you miss a day.")).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Button("\(AppState.freezeCost) 💎") {
                    if app.buyStreakFreeze() { Haptics.success(); app.toast = T("🧊 Seri dondurucu alındı!", "🧊 Streak freeze purchased!") }
                    else { Haptics.error(); app.toast = T("Yeterli elmas yok ya da limit dolu.", "Not enough gems or limit reached.") }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .tint(Color.accentFill)
                .controlSize(.regular)
            }
        }
        .card()
    }

    private var achievements: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(T("Rozetler", "Badges")).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 12) {
                ForEach(Achievement.allCases) { a in
                    let unlocked = app.progress.achievements.contains(a.rawValue)
                    VStack(spacing: 6) {
                        Image(systemName: a.icon)
                            .font(.title3)
                            .foregroundStyle(unlocked ? Color.black.opacity(0.75) : Color.secondary)
                            .frame(width: 44, height: 44)
                            .background(unlocked ? Color.medal : Color.fill2, in: Circle())
                        Text(a.title).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                            .foregroundStyle(unlocked ? .primary : .secondary)
                        Text(a.detail).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityValue(unlocked ? T("Kazanıldı", "Earned") : T("Kilitli", "Locked"))
                }
            }
        }
        .card()
    }
}
