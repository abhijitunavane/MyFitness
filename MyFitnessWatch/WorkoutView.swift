import SwiftUI

/// Watch screen 1 (exercise) and 2 (rest) from the design, following the phone's video.
/// Between snapshots it keeps counting from the last one; turning the Digital Crown back
/// goes back an exercise.
struct WorkoutView: View {
    let timeline: WorkoutTimeline
    let snapshot: WorkoutSnapshot
    /// Live heart rate and calories from the watch's workout session; nil before it starts.
    let metrics: LiveMetrics?
    let onBack: () -> Void
    /// Each exercise's dumbbells for today, by number.
    @State private var weights: [Int: Double]
    @State private var crown = 0.0
    @State private var crownBack = CrownBackDetector(threshold: 4)

    init(timeline: WorkoutTimeline, snapshot: WorkoutSnapshot, metrics: LiveMetrics?, onBack: @escaping () -> Void) {
        self.timeline = timeline
        self.snapshot = snapshot
        self.metrics = metrics
        self.onBack = onBack
        _weights = State(initialValue: timeline.plannedWeights())
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            content(timeline.position(at: snapshot.estimatedTime(at: context.date), skipping: Set(snapshot.skipped)))
        }
        .focusable()
        .digitalCrownRotation($crown, from: -1_000_000, through: 1_000_000,
                              by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, value in
            if crownBack.update(value) { onBack() }
        }
    }

    /// Shown in place of the screen's label while the phone's video is paused, so a stopped
    /// countdown doesn't look like the watch froze.
    private var paused: String? { snapshot.isPlaying ? nil : "PAUSED" }

    @ViewBuilder
    private func content(_ pos: TimelinePosition) -> some View {
        switch pos.phase {
        case .intro:
            RestLayout(title: paused ?? "GET READY", color: Theme.rest, counter: "", pos: pos, metrics: metrics, weights: weights)
        case .finished:
            VStack(spacing: 6) {
                Text("DONE").font(.headline).foregroundStyle(Theme.work)
                Text(timeline.title).font(.title3.bold()).multilineTextAlignment(.center)
            }
        case .segment:
            if let seg = pos.segment, seg.kind == .work {
                ExerciseLayout(segment: seg, pos: pos, metrics: metrics, paused: paused, weights: weights)
            } else {
                RestLayout(title: paused ?? "REST", color: Theme.rest,
                           counter: "\(pos.segment?.exerciseNumber ?? 0) / \(pos.exerciseCount)", pos: pos,
                           metrics: metrics, weights: weights)
            }
        }
    }
}

private struct ExerciseLayout: View {
    let segment: Segment
    let pos: TimelinePosition
    let metrics: LiveMetrics?
    var paused: String?
    let weights: [Int: Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(paused ?? (segment.block == "Cool-down" ? "COOL-DOWN" : "EXERCISE")).foregroundStyle(Theme.work)
                Spacer()
                Text("\(segment.exerciseNumber) / \(pos.exerciseCount)").foregroundStyle(Theme.muted)
            }
            .font(.system(size: 12, weight: .semibold))

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(segment.name)
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let kg = weights[segment.exerciseNumber] { WatchWeightChip(kg: kg) }
            }

            Text(pos.remaining.clockString)
                .font(.system(size: 54, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.work)

            ProgressBar(progress: pos.progress, color: Theme.work)
            StatsRow(metrics: metrics).padding(.top, 4)

            if let next = pos.next {
                Text("Next: \(next.name)" + (weights[next.exerciseNumber].map { " · " + DumbbellWeight.text($0) } ?? ""))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct RestLayout: View {
    let title: String
    let color: Color
    let counter: String
    let pos: TimelinePosition
    let metrics: LiveMetrics?
    let weights: [Int: Double]

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).foregroundStyle(color)
                Spacer()
                Text(counter).foregroundStyle(Theme.muted)
            }
            .font(.system(size: 12, weight: .semibold))

            Text(pos.remaining.clockString)
                .font(.system(size: 64, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)

            ProgressBar(progress: pos.progress, color: color)
            StatsRow(metrics: metrics).padding(.top, 4)

            Text("UP NEXT")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .padding(.top, 6)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(pos.next?.name ?? "")
                    .font(.system(size: 16, weight: .bold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                if let kg = pos.next.flatMap({ weights[$0.exerciseNumber] }) { WatchWeightChip(kg: kg) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// "6 kg" on lime: the dumbbells for an exercise.
private struct WatchWeightChip: View {
    let kg: Double
    var body: some View {
        Text(DumbbellWeight.text(kg))
            .font(.system(size: 13, weight: .bold)).monospacedDigit()
            .foregroundStyle(Theme.background)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Theme.work, in: RoundedRectangle(cornerRadius: 6))
            .fixedSize()
            .accessibilityLabel("Dumbbells \(DumbbellWeight.text(kg))")
    }
}

/// Heart rate on the left, calories on the right, same size and baseline on every screen.
private struct StatsRow: View {
    let metrics: LiveMetrics?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Label(metrics?.heartRateText ?? "--", systemImage: "heart.fill")
                .foregroundStyle(Theme.heart)
            Spacer()
            Label("\(metrics?.activeEnergyText ?? "--") kcal", systemImage: "flame.fill")
                .foregroundStyle(Theme.energy)
        }
        .font(.system(size: 14, weight: .semibold, design: .rounded))
        .monospacedDigit()
        .labelStyle(.titleAndIcon)
    }
}

struct ProgressBar: View {
    let progress: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule().fill(color).frame(width: geo.size.width * min(max(progress, 0), 1))
            }
        }
        .frame(height: 5)
    }
}

#Preview {
    // 0:34 left of exercise 12, "Dumbbell Row + 3 sec hold", like the design.
    WorkoutView(timeline: WorkoutTimeline.bundled("WxAkMuXERBE")!,
                snapshot: WorkoutSnapshot(videoID: "WxAkMuXERBE", time: 15 + 11 * 60 + 16, isPlaying: true, sentAt: .now),
                metrics: LiveMetrics(heartRate: 142, activeEnergy: 87, sentAt: .now),
                onBack: {})
}
