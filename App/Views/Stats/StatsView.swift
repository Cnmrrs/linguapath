import SwiftUI
import Charts

struct StatsView: View {
    @Environment(AppState.self) private var app
    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    weekChart
                    summaryGrid
                    skillsSection
                    shopCard
                    achievements
                }
                .padding(.horizontal, 16).padding(.bottom, 24)
            }
            .background(Color.groupedBackground)
            .navigationTitle(T("İlerleme", "Progress"))
        }
    }

    // MARK: Haftalık dakika (Stitch › Progress)

    private var weekChart: some View {
        let data = app.lastSevenDays
        let total = data.reduce(0) { $0 + $1.minutes }
        let first = Calendar.current.date(byAdding: .day, value: -6, to: .now) ?? .now
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("Haftalık Dakika", "Weekly Minutes")).font(.headline)
                    Text(T("\(total) dk toplam · \(total / 7) dk ortalama", "\(total) min total · \(total / 7) min avg"))
                        .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                Text("\(first.formatted(.dateTime.day().month(.abbreviated))) – \(Date.now.formatted(.dateTime.day().month(.abbreviated)))")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.brand)
            }
            Chart(Array(data.enumerated()), id: \.offset) { _, day in
                BarMark(x: .value("Day", day.label), y: .value("Minutes", max(day.minutes, 1)))
                    .foregroundStyle(day.minutes > 0 ? Color.accentFill : Color.fill2)
                    .cornerRadius(9)
            }
            .chartYAxis(.hidden)
            .frame(height: 140)
            .accessibilityLabel(data.map { "\($0.label): \($0.minutes)" }.joined(separator: ", "))
        }
        .card()
    }

    private var summaryGrid: some View {
        HStack(spacing: 12) {
            statTile(T("Seri", "Streak"), T("\(app.currentStreak) g", "\(app.currentStreak)d"))
            statTile(T("Toplam XP", "Total XP"), app.progress.totalXP.formatted())
            statTile(T("Seviye", "Level"), "\(app.level)")
        }
    }

    private func statTile(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: Beceriler: haftalık süre ve doğruluk halkası

    private var skillsSection: some View {
        let minutes = app.weekSkillMinutes
        return VStack(alignment: .leading, spacing: 8) {
            Text(T("Beceriler", "Skills")).font(.headline).padding(.horizontal, 4)
            VStack(spacing: 0) {
                ForEach(Array(Skill.allCases.enumerated()), id: \.element) { i, skill in
                    if i > 0 { Divider().padding(.leading, 16) }
                    skillRow(skill, minutes: minutes[skill] ?? 0)
                }
            }
            .background(Color.card, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        }
    }

    private func skillRow(_ skill: Skill, minutes: Int) -> some View {
        let acc = app.accuracy(for: skill)
        return HStack(spacing: 12) {
            RingView(progress: Double(acc ?? 0) / 100, lineWidth: 4, color: skill.color).frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(skill.title).font(.headline)
                Text(T("Bu hafta \(minutes) dk", "\(minutes) min this week")).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text(acc.map { T("%\($0)", "\($0)%") } ?? "—").monospacedDigit()
        }
        .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 56)
        .accessibilityElement(children: .combine)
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
