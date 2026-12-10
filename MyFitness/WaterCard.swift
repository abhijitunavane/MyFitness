import SwiftUI

/// Today's water on the Today tab: the ring, the total and one button per size.
struct WaterCard: View {
    @ObservedObject private var tracker = WaterTracker.shared
    @ObservedObject private var settings = WaterSettings.shared

    var body: some View {
        let plan = settings.plan
        let day = tracker.day
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("WATER").font(.footnote.weight(.semibold)).foregroundStyle(Theme.water)
                Spacer()
                // Plain text: a link here would turn the whole row into one (Settings → Water changes it).
                if let goal = plan.goalMl {
                    Text("Goal \(WaterFormat.amount(goal))").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 16) {
                if plan.goalMl != nil {
                    WaterRing(progress: day.progress, lineWidth: 10) { WaterDrop().font(.title3) }
                        .frame(width: 84, height: 84)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(WaterFormat.total(day.totalMl))
                        .font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
                    Text(detail(day, plan: plan)).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: min(plan.sizes.count, 3)),
                      spacing: 10) {
                ForEach(plan.sizes) { size in
                    Button { Task { await tracker.log(size) } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: size.symbol).foregroundStyle(Theme.water)
                            Text(size.name).lineLimit(1).minimumScaleFactor(0.8)
                            Text("\(size.ml)").foregroundStyle(Theme.water).monospacedDigit()
                        }
                        .font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(Theme.waterButton, in: RoundedRectangle(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Log \(size.name), \(WaterFormat.amount(size.ml))")
                }
            }
        }
        .padding(.vertical, 6)
        .task { await tracker.refresh() }
    }

    private func detail(_ day: WaterDay, plan: WaterPlan) -> String {
        guard let goal = plan.goalMl else { return "today" }
        if day.isGoalMet { return "of \(WaterFormat.amount(goal)) · goal reached" }
        return "of \(WaterFormat.amount(goal)) · \(WaterFormat.amount(day.toGoMl)) to go"
    }
}

/// "Bottle 750 ml saved to Health · Undo", for 5 seconds after a drink.
struct WaterUndoToast: View {
    @ObservedObject private var tracker = WaterTracker.shared

    var body: some View {
        // Only ticks while there's something to undo.
        if tracker.undo != nil { toast }
    }

    private var toast: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            if let undo = tracker.undo, undo.canUndo(at: context.date) {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark").font(.footnote.weight(.heavy)).foregroundStyle(Theme.onWater)
                        .padding(7)
                        .background(Theme.water, in: Circle())
                        .accessibilityHidden(true)
                    Text("\(undo.sizeName) \(WaterFormat.amount(undo.ml)) saved to Health")
                        .font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    Button { Task { await tracker.undoLast() } } label: {
                        Text("Undo").font(.subheadline.bold()).foregroundStyle(Theme.onWater)
                            .padding(.horizontal, 14).padding(.vertical, 7)
                            .background(Theme.water, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Undo \(undo.sizeName), \(WaterFormat.amount(undo.ml))")
                }
                .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 6)
                .frame(minHeight: 60)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                // Raised above the list: its own lighter, water-tinted panel with an outline and a
                // deep shadow, so it doesn't read as one more card.
                .background(Theme.toast, in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.water.opacity(0.55), lineWidth: 1))
                .shadow(color: .black.opacity(0.8), radius: 20, y: 10)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
                // Swipe it away like a notification, down or sideways; the drink stays saved. Each
                // drink's toast has its own drag, so a new one never starts where the last was swiped to.
                .modifier(SwipeAway { tracker.dismissUndo() })
                .id(undo.sampleID)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                Color.clear.frame(height: 0)
                    .onAppear { tracker.expireUndo(at: context.date) }
            }
        }
        .animation(.easeOut(duration: 0.25), value: tracker.undo)
    }
}

/// Follows the finger and, past `ToastSwipe`'s distances, calls `dismiss`; otherwise springs back.
private struct SwipeAway: ViewModifier {
    let dismiss: () -> Void
    @State private var drag: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .offset(ToastSwipe.offset(for: drag))
            .opacity(1 - min(0.6, Double(max(drag.height, abs(drag.width))) / 250))
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { drag = $0.translation }
                    .onEnded { value in
                        if ToastSwipe.dismisses(translation: value.translation, predictedEnd: value.predictedEndTranslation) {
                            // Leaves from where the finger let go.
                            withAnimation(.easeOut(duration: 0.2)) { dismiss() }
                        } else {
                            withAnimation(.spring(duration: 0.3)) { drag = .zero }
                        }
                    }
            )
            .accessibilityAction(named: "Dismiss") { dismiss() }
    }
}
