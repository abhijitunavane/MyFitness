import SwiftUI
import WidgetKit

/// Today's planned workout on the watch face. The plan comes from the weekly routine, so the
/// complication only needs a new entry each midnight.
struct TodayEntry: TimelineEntry {
    let date: Date
    var plan: PlannedWorkout { Program.current.plan(on: date) }
    /// A workout was finished on this day (on the watch): show it as done.
    var isDone: Bool { DoneDays.shared.isDone(on: date) }
    var tomorrow: PlannedWorkout {
        Program.current.plan(on: Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date)
    }
}

struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry { TodayEntry(date: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(TodayEntry(date: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let entries = Program.complicationDates(from: Date()).map(TodayEntry.init)
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct TodayComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: TodayEntry

    var body: some View {
        let plan = entry.plan
        let done = entry.isDone
        let icon = done ? "checkmark.circle.fill" : plan.icon
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("Today", systemImage: icon).font(.headline).foregroundStyle(Theme.work)
                Text(plan.mediumTitle).font(.body).lineLimit(1)
                Text(DoneDays.complicationLine(done: done, tomorrow: entry.tomorrow.shortTitle)
                     ?? Program.current.complicationDetail(on: entry.date))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Label(done ? "Done · \(plan.shortTitle)" : plan.shortTitle, systemImage: icon)
        case .accessoryCorner:
            Image(systemName: icon).font(.title2)
                .widgetLabel(done ? "Done" : plan.shortTitle)
        default:
            VStack(spacing: 0) {
                Image(systemName: icon).font(.title3)
                Text(done ? "Done" : plan.shortTitle).font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.6)
            }
        }
    }
}

@main
struct MyFitnessWidgets: WidgetBundle {
    var body: some Widget {
        TodayComplication()
        WaterComplication()
    }
}

struct TodayComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.abhicodes.myfitness.today", provider: TodayProvider()) { entry in
            TodayComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Today's Workout")
        .description("What the weekly routine has for today, and when it's done.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
