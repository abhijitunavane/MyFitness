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
