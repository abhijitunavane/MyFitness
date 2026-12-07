import SwiftUI
import WidgetKit

/// Today's planned workout on the watch face. The plan comes from the weekly routine, so the
/// complication only needs a new entry each midnight.
struct TodayEntry: TimelineEntry {
    let date: Date
    var plan: PlannedWorkout { Program.current.plan(on: date) }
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
        switch family {
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("Today", systemImage: plan.icon).font(.headline).foregroundStyle(Theme.work)
                Text(plan.mediumTitle).font(.body).lineLimit(1)
                Text(Program.current.complicationDetail(on: entry.date)).font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryInline:
            Label(plan.shortTitle, systemImage: plan.icon)
        case .accessoryCorner:
            Image(systemName: plan.icon).font(.title2)
                .widgetLabel(plan.shortTitle)
        default:
            VStack(spacing: 0) {
                Image(systemName: plan.icon).font(.title3)
                Text(plan.shortTitle).font(.system(size: 10, weight: .semibold)).minimumScaleFactor(0.6)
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
        .description("What the weekly routine has for today.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
