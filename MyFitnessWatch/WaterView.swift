import SwiftUI
import WatchKit

/// The watch's water screen: today's ring and one big button per size. After a tap, "+750 ml"
/// with Undo for 5 seconds, then back. `compact` is the version shown during a workout.
struct WaterView: View {
    var compact = false
    @ObservedObject private var tracker = WaterTracker.shared
    @ObservedObject private var settings = WaterSettings.shared

    var body: some View {
        Group {
            // The clock only ticks while a drink can still be undone.
            if tracker.undo != nil {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    if let undo = tracker.undo, undo.canUndo(at: context.date) {
                        logged(undo, now: context.date)
                    } else {
                        main.onAppear { tracker.expireUndo(at: context.date) }
                    }
                }
            } else {
                main
            }
        }
        .task { await tracker.refresh() }
    }

    private var main: some View {
        let plan = settings.plan
        let day = tracker.day
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("WATER").foregroundStyle(Theme.water)
                    Spacer()
                    Text(compact ? "\(WaterFormat.total(day.totalMl).dropLast(2)) / \(plan.goalMl.map(WaterFormat.amount) ?? "–")"
                                 : plan.goalMl.map { "Goal \(WaterFormat.amount($0))" } ?? "")
                        .foregroundStyle(Theme.muted).monospacedDigit()
                }
                .font(.system(size: 12, weight: .semibold))
                .padding(.trailing, compact ? 0 : 10)   // clear of the home pages' dots

                if !compact {
                    HStack(spacing: 10) {
                        WaterRing(progress: plan.goalMl == nil ? 0 : day.progress, lineWidth: 9) {
                            Text(String(format: "%.2f", day.totalMl / 1000))
                                .font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
                                .minimumScaleFactor(0.6)
                        }
                        .frame(width: 80, height: 80)
                        VStack(alignment: .leading, spacing: 1) {
                            if day.isGoalMet {
                                Text("Goal reached").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.water)
                            } else if plan.goalMl != nil {
                                Text("To go").font(.system(size: 12)).foregroundStyle(Theme.muted)
                                Text(WaterFormat.amount(day.toGoMl)).font(.system(size: 20, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                            } else {
                                Text("litres today").font(.system(size: 12)).foregroundStyle(Theme.muted)
                            }
                            if let last = tracker.lastDrink {
                                Text("Last \(last.formatted(date: .omitted, time: .shortened))")
                                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(plan.sizes) { size in
                        Button { log(size) } label: {
                            VStack(spacing: 2) {
                                Image(systemName: size.symbol).font(.system(size: 16, weight: .semibold))
                                Text(size.name).font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                                Text(WaterFormat.amount(size.ml)).font(.system(size: 12, weight: .medium)).monospacedDigit()
                            }
                            .frame(maxWidth: .infinity).frame(height: compact ? 64 : 62)
                            .foregroundStyle(Theme.onWater)
                            .background(Theme.water, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Log \(size.name), \(WaterFormat.amount(size.ml))")
                    }
                }
                if compact {
                    Text("The workout keeps running.").font(.system(size: 12)).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func logged(_ undo: WaterUndo, now: Date) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(Theme.water)
            Text("+\(WaterFormat.amount(undo.ml))").font(.system(size: 26, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.water).monospacedDigit()
            Text("\(undo.sizeName) saved to Health").font(.system(size: 13, weight: .semibold))
            Text(todayLine).font(.system(size: 12)).foregroundStyle(Theme.muted).monospacedDigit()
            Button { Task { await tracker.undoLast() } } label: {
                Label("Undo \(undo.secondsLeft(at: now))", systemImage: "arrow.uturn.backward")
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var todayLine: String {
        let total = WaterFormat.total(tracker.day.totalMl)
        return settings.plan.goalMl.map { "Today \(total) of \(WaterFormat.amount($0))" } ?? "Today \(total)"
    }

    private func log(_ size: WaterSize) {
        let wasMet = tracker.day.isGoalMet
        WKInterfaceDevice.current().play(.click)
        Task {
            await tracker.log(size)
            // One celebratory tap when this drink closes the ring.
            if !wasMet, tracker.day.isGoalMet { WKInterfaceDevice.current().play(.success) }
        }
    }
}

#Preview { WaterView() }
