import SwiftUI
import WidgetKit

/// Today's water, as the app last saved it.
struct WaterEntry: TimelineEntry {
    let date: Date
    let state: WaterWidgetState
}

struct WaterProvider: TimelineProvider {
    private var saved: WaterWidgetState {
        WaterWidgetState.shared.map(WaterWidgetState.load(from:))
            ?? WaterWidgetState.load(from: .standard)
    }

    func placeholder(in context: Context) -> WaterEntry {
        WaterEntry(date: Date(), state: WaterWidgetState(day: Date(), totalMl: 1750, goalMl: 3000,
                                                         sizes: WaterPlan.standard.sizes))
    }

    func getSnapshot(in context: Context, completion: @escaping (WaterEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : WaterEntry(date: Date(), state: saved))
    }

    /// Now, and again at midnight when the day starts from nothing. The app asks for a redraw
    /// whenever a drink is logged.
    func getTimeline(in context: Context, completion: @escaping (Timeline<WaterEntry>) -> Void) {
        let now = Date()
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: now)) ?? now
        let state = saved
        completion(Timeline(entries: [WaterEntry(date: now, state: state), WaterEntry(date: midnight, state: state)],
                            policy: .after(midnight)))
    }
}

struct WaterWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WaterEntry

    private var day: WaterDay { entry.state.day(at: entry.date) }

    var body: some View {
        switch family {
        case .accessoryCircular: lockScreen
        case .systemMedium: medium
        default: small
        }
    }

    private var label: some View {
        Text("WATER").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.water)
    }

    private var amount: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(entry.state.totalText(at: entry.date))
            Text(entry.state.goalText).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
        }
        .monospacedDigit()
    }

    /// Tap anywhere: logs the first size.
    private var small: some View {
        Button(intent: LogWaterIntent(sizeIndex: 0)) {
            VStack(alignment: .leading, spacing: 0) {
                label
                Spacer(minLength: 4)
                WaterRing(progress: day.progress, lineWidth: 9) { EmptyView() }.frame(width: 76, height: 76)
                Spacer(minLength: 4)
                amount.font(.system(size: 18, weight: .bold))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Water, \(WaterFormat.total(day.totalMl)). Log \(entry.state.sizes.first?.name ?? "a drink")")
    }

    private var medium: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                WaterRing(progress: day.progress, lineWidth: 7) { WaterDrop().font(.system(size: 16)) }
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    label
                    amount.font(.system(size: 24, weight: .bold))
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                ForEach(Array(entry.state.buttonSizes.enumerated()), id: \.offset) { index, size in
                    Button(intent: LogWaterIntent(sizeIndex: index)) {
                        HStack(spacing: 4) {
                            Text("+ " + size.name).lineLimit(1)
                            Text("\(size.ml)").foregroundStyle(Theme.water).monospacedDigit()
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Theme.waterButton, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Log a \(size.name), \(WaterFormat.amount(size.ml))")
                }
            }
        }
    }

    private var lockScreen: some View {
        ZStack {
            AccessoryWidgetBackground()
            Circle().stroke(.white.opacity(0.25), lineWidth: 5).padding(4)
            Circle().trim(from: 0, to: day.progress)
                .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90)).padding(4)
            Text(entry.state.shortText(at: entry.date)).font(.system(size: 17, weight: .bold)).monospacedDigit()
        }
        .accessibilityLabel("Water today, \(WaterFormat.total(day.totalMl))")
    }
}

struct WaterWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WaterWidgetState.kind, provider: WaterProvider()) { entry in
            WaterWidgetView(entry: entry)
                .foregroundStyle(.white)
                .containerBackground(for: .widget) { Theme.background }
        }
        .configurationDisplayName("Water")
        .description("Today's water, and a tap to log a glass or a bottle.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular])
    }
}
