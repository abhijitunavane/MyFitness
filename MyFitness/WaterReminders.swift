import Combine
import OSLog
import UserNotifications

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "water")

/// The afternoon water nudge: scheduled two weeks ahead, today's taken away once you're past
/// half the goal. Re-planned when the app opens, after a drink here or on the watch, and when
/// the water settings change.
@MainActor
final class WaterReminders {
    static let shared = WaterReminders()
    private var subscriptions: Set<AnyCancellable> = []
    private var work: Task<Void, Never>?

    func activate() {
        WaterSettings.shared.$plan.dropFirst()
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refreshAndReschedule() }
            .store(in: &subscriptions)
        WaterTracker.shared.onChange = { [weak self] _ in self?.reschedule() }
    }

    /// Reads today's total from Health first (a drink may have been logged elsewhere). If Health
    /// can't be read (a locked phone), the reminders stay as they are.
    func refreshAndReschedule() {
        Task {
            guard await WaterTracker.shared.refresh() else { return }
            reschedule()
        }
    }

    func reschedule() {
        let plan = WaterSettings.shared.plan
        let dates = plan.reminderDates(from: Date(), todayTotalMl: WaterTracker.shared.todayMl, days: 14)
        let center = UNUserNotificationCenter.current()
        let previous = work
        work = Task {
            await previous?.value
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(
                withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(WaterPlan.reminderIDPrefix) })
            for date in dates {
                let content = UNMutableNotificationContent()
                content.title = plan.reminderTitle
                content.body = plan.reminderBody
                content.sound = .default
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
                let id = WaterPlan.reminderIDPrefix + date.formatted(.iso8601.year().month().day())
                let request = UNNotificationRequest(identifier: id, content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                do { try await center.add(request) } catch {
                    log.error("Couldn't schedule water reminder: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }
}
