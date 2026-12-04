import SwiftUI

@main
struct MyFitnessApp: App {
    init() { PhoneSession.shared.activate() }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .preferredColorScheme(.dark)
        }
    }
}

/// Placeholder iPhone screen: lists the bundled video timelines.
/// The real Today / Player / Calendar / Progress / Library screens come next.
struct LibraryView: View {
    private let timelines = WorkoutTimeline.bundledIDs.compactMap { WorkoutTimeline.bundled($0) }

    var body: some View {
        NavigationStack {
            List(timelines) { t in
                Section(t.title) {
                    NavigationLink("Start workout") { PlayerView(timeline: t) }
                        .foregroundStyle(Theme.work)
                    ForEach(t.segments.filter { $0.kind == .work }, id: \.start) { seg in
                        HStack {
                            Text("\(seg.exerciseNumber). \(seg.name)")
                            Spacer()
                            Text(seg.start.clockString).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle("MyFitness")
        }
    }
}

#Preview { LibraryView() }
