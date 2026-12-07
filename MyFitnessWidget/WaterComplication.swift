import SwiftUI
import WidgetKit

/// Today's water on the watch face and in the Smart Stack. A tap opens the app's Water page.
struct WaterComplicationEntry: TimelineEntry {
    let date: Date
    let state: WaterWidgetState
}

struct WaterComplicationProvider: TimelineProvider {
    private var saved: WaterWidgetState {
        WaterWidgetState.shared.map(WaterWidgetState.load(from:)) ?? WaterWidgetState.load(from: .standard)
    }

    func placeholder(in context: Context) -> WaterComplicationEntry {
        WaterComplicationEntry(date: Date(), state: WaterWidgetState(day: Date(), totalMl: 1750, goalMl: 3000,
                                                                     sizes: WaterPlan.standard.sizes))
    }

    func getSnapshot(in context: Context, completion: @escaping (WaterComplicationEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : WaterComplicationEntry(date: Date(), state: saved))
    }

    /// Now, and at midnight when the day starts from nothing; the app asks for a redraw after a drink.
    func getTimeline(in context: Context, completion: @escaping (Timeline<WaterComplicationEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now
        let state = saved
        completion(Timeline(entries: [WaterComplicationEntry(date: now, state: state),
                                      WaterComplicationEntry(date: midnight, state: state)],
                            policy: .after(midnight)))
    }
}

struct WaterComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WaterComplicationEntry

    private var day: WaterDay { entry.state.day(at: entry.date) }

    var body: some View {
        switch family {
        case .accessoryRectangular:
            HStack(spacing: 8) {
                WaterRing(progress: day.progress, lineWidth: 5) { WaterDrop().font(.system(size: 12)) }
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text("WATER").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.water)
                    Text("\(entry.state.totalText(at: entry.date)) \(entry.state.goalText)")
                        .font(.system(size: 17, weight: .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    Text("Tap to log").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        case .accessoryInline:
            Label("\(WaterFormat.total(day.totalMl)) water", systemImage: "drop.fill")
        case .accessoryCorner:
            Image(systemName: "drop.fill").font(.title3).foregroundStyle(Theme.water)
                .widgetLabel { Gauge(value: day.progress) { Text("Water") }.tint(Theme.water) }
        default:
            WaterRing(progress: day.progress, lineWidth: 5) {
                Text(entry.state.shortText(at: entry.date)).font(.system(size: 15, weight: .bold)).monospacedDigit()
            }
        }
    }
}

struct WaterComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WaterWidgetState.kind, provider: WaterComplicationProvider()) { entry in
            WaterComplicationView(entry: entry)
                .widgetURL(WatchLink.water)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Water")
        .description("Today's water. Tap to log a glass or a bottle.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
