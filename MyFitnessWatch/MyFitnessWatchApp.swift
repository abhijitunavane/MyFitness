import SwiftUI

@main
struct MyFitnessWatchApp: App {
    var body: some Scene {
        WindowGroup {
            if let timeline = WorkoutTimeline.bundled("WxAkMuXERBE") {
                WorkoutView(timeline: timeline)
            } else {
                Text("Timeline missing")
            }
        }
    }
}
