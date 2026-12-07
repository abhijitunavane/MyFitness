import AppIntents
import Foundation

/// Logs one of the user's drink sizes to Health: the water widget's buttons. On the iPhone it runs
/// in the app (as a Live Activity intent), which has the Health permission, without opening it.
struct LogWaterIntent: AppIntent {
    static let title: LocalizedStringResource = "Log water"
    static let description = IntentDescription("Saves a glass or a bottle of water to Health.")
    static let openAppWhenRun = false
    static let isDiscoverable = false

    @Parameter(title: "Size") var sizeIndex: Int

    init() {}
    init(sizeIndex: Int) { self.sizeIndex = sizeIndex }

    /// The size at `index` in the user's sizes, if there is one.
    static func size(at index: Int, in plan: WaterPlan) -> WaterSize? {
        plan.sizes.indices.contains(index) ? plan.sizes[index] : nil
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let size = Self.size(at: sizeIndex, in: WaterSettings.shared.plan) else { return .result() }
        let tracker = WaterTracker.shared
        // The app may have just been started for this: read today first, so the total the widget
        // gets back is right. If Health can't be read, log nothing rather than a wrong total.
        guard await tracker.refresh() else { return .result() }
        await tracker.log(size)
        return .result()
    }
}

#if os(iOS)
extension LogWaterIntent: LiveActivityIntent {}
#endif
