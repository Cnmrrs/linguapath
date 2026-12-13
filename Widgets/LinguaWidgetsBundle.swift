import WidgetKit
import SwiftUI
import UIKit

@main
struct LinguaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        StreakWidget()
        WordOfDayWidget()
        LessonLiveActivity()
    }
}

// MARK: - Ortak

let widgetBrand = Color(red: 0.42, green: 0.30, blue: 0.95)
let widgetPink = Color(red: 0.95, green: 0.35, blue: 0.60)
let widgetFlame = Color(red: 1.0, green: 0.55, blue: 0.10)
let widgetGold = Color(red: 1.0, green: 0.78, blue: 0.20)

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let snap = SharedStore.shared.snapshot
        completion(SnapshotEntry(date: Date(), snapshot: context.isPreview && snap.nextLessonTitle.isEmpty ? .preview : snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snap = SharedStore.shared.snapshot
        let now = Date()
        let cal = Calendar.current
        var entries = [SnapshotEntry(date: now, snapshot: snap)]
        // Son saatte "tehlike" görünümü ve gece yarısı sıfırlama
        if let deadline = cal.date(bySettingHour: snap.deadlineHour, minute: snap.deadlineMinute, second: 0, of: now), deadline > now {
            entries.append(SnapshotEntry(date: deadline, snapshot: snap))
        }
        if let riskTime = cal.date(bySettingHour: max(0, snap.deadlineHour - 2), minute: 0, second: 0, of: now), riskTime > now {
            entries.append(SnapshotEntry(date: riskTime, snapshot: snap))
        }
        let midnight = cal.startOfDay(for: now.addingTimeInterval(86_400))
        entries.append(SnapshotEntry(date: midnight, snapshot: snap))
        entries.sort { $0.date < $1.date }
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(120))))
    }
}

// MARK: - Seri & günlük hedef widget'ı

struct StreakWidget: Widget {
    let kind = "StreakWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            StreakWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [widgetBrand, widgetPink], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .widgetURL(URL(string: "linguapath://lesson"))
        }
        .configurationDisplayName(T("Seri & Günlük Hedef", "Streak & Daily Goal"))
        .description(T("Serini ve bugünkü ilerlemeni gör, tek dokunuşla derse başla.", "See your streak and today's progress, start a lesson in one tap."))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct StreakWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var s: WidgetSnapshot { entry.snapshot }
    private var streak: Int { s.displayedStreak(on: entry.date) }
    private var done: Bool { s.goalMet(on: entry.date) }
    private var minutes: Int { s.minutes(on: entry.date) }
    private var progress: Double { s.progress(on: entry.date) }
    private var atRisk: Bool {
        !done && Calendar.current.component(.hour, from: entry.date) >= max(0, s.deadlineHour - 2)
    }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryInline: inline
        case .systemMedium: medium
        default: small
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(s.targetFlag).font(.title2)
                Spacer()
                ZStack {
                    Circle().stroke(.white.opacity(0.25), lineWidth: 5)
                    Circle().trim(from: 0, to: progress).stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    if done { Image(systemName: "checkmark").font(.caption.bold()) }
                }
                .frame(width: 32, height: 32)
            }
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "flame.fill").foregroundStyle(done ? widgetGold : .white.opacity(0.6))
                Text("\(streak)").font(.system(size: 38, weight: .black, design: .rounded))
            }
            Text(done ? T("Bugün tamam! 🎉", "Done today! 🎉")
                 : atRisk ? T("Serin tehlikede!", "Streak at risk!")
                 : T("\(minutes)/\(s.dailyMinutesGoal) dk", "\(minutes)/\(s.dailyMinutesGoal) min"))
                .font(.caption.weight(.bold))
                .opacity(0.9)
        }
        .foregroundStyle(.white)
    }

    private var medium: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Image(systemName: "flame.fill").foregroundStyle(done ? widgetGold : .white.opacity(0.6))
                    Text("\(streak)").font(.system(size: 40, weight: .black, design: .rounded))
                }
                Text(T("günlük seri", "day streak")).font(.caption.bold()).opacity(0.85)
                Spacer()
                Text("\(s.targetFlag) Lv \(s.level) · \(s.totalXP) XP").font(.caption2.bold()).opacity(0.85)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(done ? T("Bugünkü hedef tamam ✅", "Today's goal done ✅") : (atRisk ? T("⚠️ Serin tehlikede", "⚠️ Streak at risk") : T("Bugünkü hedef", "Today's goal")))
                    .font(.caption.weight(.heavy))
                ProgressView(value: progress).tint(.white)
                Text(T("\(minutes)/\(s.dailyMinutesGoal) dakika", "\(minutes)/\(s.dailyMinutesGoal) minutes")).font(.caption2).opacity(0.9)
                Spacer()
                if !s.nextLessonTitle.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: s.nextLessonSkillIcon)
                        Text(s.nextLessonTitle).lineLimit(1)
                    }
                    .font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(.white.opacity(0.22), in: Capsule())
                }
            }
        }
        .foregroundStyle(.white)
    }

    private var circular: some View {
        Gauge(value: progress) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            Text("\(streak)").font(.system(.title3, design: .rounded).weight(.bold))
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: "flame.fill")
                Text(T("\(streak) gün seri", "\(streak)-day streak")).font(.headline)
            }
            .widgetAccentable()
            ProgressView(value: progress)
            Text(done ? T("Bugün tamam ✅", "Done today ✅") : T("\(s.targetFlag) \(minutes)/\(s.dailyMinutesGoal) dk", "\(s.targetFlag) \(minutes)/\(s.dailyMinutesGoal) min"))
                .font(.caption)
        }
    }

    private var inline: some View {
        Text(done ? "🔥 \(streak) · ✅" : "🔥 \(streak) · \(minutes)/\(s.dailyMinutesGoal) " + T("dk", "min"))
    }
}

// MARK: - Günün kelimesi widget'ı

struct WordOfDayWidget: Widget {
    let kind = "WordOfDayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SnapshotProvider()) { entry in
            WordOfDayView(entry: entry)
                .containerBackground(for: .widget) { Color(.systemBackground) }
                .widgetURL(URL(string: "linguapath://lesson"))
        }
        .configurationDisplayName(T("Günün Kelimesi", "Word of the Day"))
        .description(T("Son dersinden bir kelime.", "A word from your latest lesson."))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct WordOfDayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        let s = entry.snapshot
        if family == .accessoryRectangular {
            VStack(alignment: .leading) {
                Text(s.word.isEmpty ? "LinguaPath" : s.word).font(.headline).widgetAccentable()
                Text(s.word.isEmpty ? T("Bir ders yap", "Do a lesson") : s.wordMeaning).font(.caption)
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(T("GÜNÜN KELİMESİ", "WORD OF THE DAY")).font(.caption2.weight(.heavy)).foregroundStyle(widgetBrand)
                    Spacer()
                    Text(s.targetFlag)
                }
                Spacer(minLength: 0)
                if s.word.isEmpty {
                    Text(T("İlk dersini yap, kelimen burada görünsün!", "Do your first lesson to see a word here!")).font(.subheadline.bold())
                } else {
                    Text(s.word).font(.title2.weight(.heavy)).minimumScaleFactor(0.6).lineLimit(2)
                    Text(s.wordMeaning).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    if family == .systemMedium && !s.wordExample.isEmpty {
                        Text("“\(s.wordExample)”").font(.caption).italic().foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
    }
}
