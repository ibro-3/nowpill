import WidgetKit
import SwiftUI

// NowPill home-screen widget (Phase 15). Reads the today-summary snapshot the
// Flutter app writes into the shared App Group container and renders progress
// plus the top habit streak. Tapping deep-links into the app.
//
// NOTE: Building/signing this extension requires macOS + Xcode. Add the
// NowPillWidget extension target in Xcode (see README.md in this folder),
// enable the App Group "group.app.nowpill" on both Runner and this target.

/// Shared container identifiers. Must match the App Group entitlement on the
/// Runner target and the value WidgetBridgeService writes on the Flutter side.
enum NowPillWidgetConfig {
    static let appGroup = "group.app.nowpill"
    static let snapshotKey = "nowpill_widget_snapshot"
    static let kind = "app.nowpill.today"
}

/// Decoded today-summary snapshot (mirrors WidgetSnapshot.toJson in Dart, v4).
struct TodaySnapshot {
    var done: Int = 0
    var total: Int = 0
    var remaining: Int = 0
    var allDone: Bool = false
    var topStreak: Int = 0
    var topHabitName: String = ""
    var dateKey: String = ""
    var updatedAtMillis: Int = 0
    var topScore: Int = 0
    var topScoreHabitName: String = ""
    var habits: [HabitRow] = []
    var recentDays: [DayRow] = []
    var routines: [RoutineRow] = []

    /// One habit row (v2; routineId since v4).
    struct HabitRow {
        var id: Int
        var name: String
        var done: Bool
        var color: Int
        var amount: Double?
        var target: Double?
        var routineId: Int?
    }

    /// One day of the trailing heatmap window (v3).
    struct DayRow {
        var date: String
        var done: Int
        var total: Int
    }

    /// One routine row (v4).
    struct RoutineRow {
        var id: Int
        var name: String
        var color: Int
        var remaining: Int
        var total: Int
    }

    static func load() -> TodaySnapshot {
        guard
            let defaults = UserDefaults(suiteName: NowPillWidgetConfig.appGroup),
            let json = defaults.string(forKey: NowPillWidgetConfig.snapshotKey),
            let data = json.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return TodaySnapshot()
        }
        var s = TodaySnapshot()
        s.done = obj["done"] as? Int ?? 0
        s.total = obj["total"] as? Int ?? 0
        s.remaining = obj["remaining"] as? Int ?? 0
        s.allDone = obj["allDone"] as? Bool ?? false
        s.topStreak = obj["topStreak"] as? Int ?? 0
        s.topHabitName = obj["topHabitName"] as? String ?? ""
        s.dateKey = obj["dateKey"] as? String ?? ""
        s.updatedAtMillis = obj["updatedAtMillis"] as? Int ?? 0
        s.topScore = obj["topScore"] as? Int ?? 0
        s.topScoreHabitName = obj["topScoreHabitName"] as? String ?? ""
        if let arr = obj["habits"] as? [[String: Any]] {
            s.habits = arr.compactMap { h in
                guard let id = h["id"] as? Int else { return nil }
                return HabitRow(
                    id: id,
                    name: h["name"] as? String ?? "",
                    done: h["done"] as? Bool ?? false,
                    color: h["color"] as? Int ?? 0xFF2DD4A8,
                    amount: h["amount"] as? Double,
                    target: h["target"] as? Double,
                    routineId: h["routineId"] as? Int
                )
            }
        }
        if let arr = obj["recentDays"] as? [[String: Any]] {
            s.recentDays = arr.map { d in
                DayRow(
                    date: d["date"] as? String ?? "",
                    done: d["done"] as? Int ?? 0,
                    total: d["total"] as? Int ?? 0
                )
            }
        }
        if let arr = obj["routines"] as? [[String: Any]] {
            s.routines = arr.compactMap { r in
                guard let id = r["id"] as? Int else { return nil }
                return RoutineRow(
                    id: id,
                    name: r["name"] as? String ?? "",
                    color: r["color"] as? Int ?? 0xFF2DD4A8,
                    remaining: r["remaining"] as? Int ?? 0,
                    total: r["total"] as? Int ?? 0
                )
            }
        }
        return s
    }

    var percent: Double {
        total <= 0 ? 0 : Double(done) / Double(total)
    }

    var nextUndone: HabitRow? {
        habits.first { !$0.done }
    }
}

struct NowPillEntry: TimelineEntry {
    let date: Date
    let snapshot: TodaySnapshot
}

struct NowPillTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> NowPillEntry {
        NowPillEntry(date: Date(), snapshot: TodaySnapshot())
    }

    func getSnapshot(in context: Context, completion: @escaping (NowPillEntry) -> Void) {
        completion(NowPillEntry(date: Date(), snapshot: TodaySnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<NowPillEntry>) -> Void) {
        let entry = NowPillEntry(date: Date(), snapshot: TodaySnapshot.load())
        // Reload periodically; the app also reloads timelines on each push.
        let next = Calendar.current.date(byAdding: .minute, value: 30, to: Date())!
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct NowPillWidgetEntryView: View {
    var entry: NowPillEntry
    @Environment(\.widgetFamily) var family

    private var subtitle: String {
        let s = entry.snapshot
        if s.total == 0 { return "A clear day ahead" }
        if s.allDone { return "All done — enjoy your day!" }
        return "\(s.remaining) to go"
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            if #available(iOS 16.0, *) { circular } else { home }
        case .accessoryRectangular:
            if #available(iOS 16.0, *) { rectangular } else { home }
        default:
            home
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("NowPill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(Color(red: 0.18, green: 0.83, blue: 0.66))
                Spacer()
                Text("\(entry.snapshot.done)/\(entry.snapshot.total)")
                    .font(.system(size: 20, weight: .bold))
            }
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundColor(.secondary)
            ProgressView(value: entry.snapshot.percent)
                .tint(Color(red: 0.18, green: 0.83, blue: 0.66))
            if entry.snapshot.topStreak > 0 {
                Text("🔥 \(entry.snapshot.topStreak) · \(entry.snapshot.topHabitName)")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Color(red: 1.0, green: 0.42, blue: 0.37))
            } else {
                Text("Build your first streak")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            // v0.4 (Phase 27): one-tap check-in for the next undone habit.
            // iOS 17+ interactive widgets; the intent applies through the
            // shared store and reloads timelines (see CheckHabitIntent.swift).
            if let next = entry.snapshot.nextUndone {
                if #available(iOS 17.0, *) {
                    HStack {
                        Text(next.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Spacer()
                        Button(intent: CheckHabitIntent(habitID: next.id)) {
                            Text("Check")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .tint(Color(red: 0.18, green: 0.83, blue: 0.66))
                    }
                }
            }
        }
        .padding(14)
        .widgetURL(URL(string: "nowpill://today"))
    }

    /// Lock-screen circular slot: today's completion as a capacity gauge.
    @available(iOS 16.0, *)
    @ViewBuilder
    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            Gauge(value: entry.snapshot.percent) {
                EmptyView()
            } currentValueLabel: {
                Text("\(entry.snapshot.done)")
                    .font(.headline)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(Color(red: 0.18, green: 0.83, blue: 0.66))
        }
        .widgetURL(URL(string: "nowpill://today"))
    }

    /// Lock-screen rectangular slot: next habit and the headline streak.
    @available(iOS 16.0, *)
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("NowPill")
                .font(.caption2.bold())
            if let next = entry.snapshot.nextUndone {
                Text(next.name)
                    .font(.headline)
                    .lineLimit(1)
            } else {
                Text(entry.snapshot.total == 0 ? "A clear day" : "All done")
                    .font(.headline)
            }
            if entry.snapshot.topStreak > 0 {
                Text("🔥 \(entry.snapshot.topStreak) · \(entry.snapshot.topHabitName)")
                    .font(.caption)
                    .lineLimit(1)
            }
        }
        .widgetURL(URL(string: "nowpill://today"))
    }
}

@main
struct NowPillWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(
            kind: NowPillWidgetConfig.kind,
            provider: NowPillTimelineProvider()
        ) { entry in
            NowPillWidgetEntryView(entry: entry)
        }
        .configurationDisplayName("NowPill Today")
        .description("Today's habit progress at a glance.")
        .supportedFamilies(supportedFamilies)
    }

    /// Accessory families are iOS 16+; the Runner deployment target is 15.
    private var supportedFamilies: [WidgetFamily] {
        if #available(iOS 16.0, *) {
            return [.systemMedium, .accessoryCircular, .accessoryRectangular]
        }
        return [.systemMedium]
    }
}
