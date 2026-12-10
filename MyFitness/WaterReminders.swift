import Combine
import OSLog
import UserNotifications

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "water")

/// The water reminders: once a day, every so often or at set times (see `WaterPlan`). Scheduled
/// ahead, up to 40; re-planned when the app opens, after a drink here or on the watch, and when
/// the water settings change, so today's skip the ones you're ahead of. Each has buttons to log
/// one of your sizes or snooze for 30 minutes.
@MainActor
final class WaterReminders {
    static let shared = WaterReminders()
    private static let snoozeID = "water-snooze"
    private var subscriptions: Set<AnyCancellable> = []
    private var work: Task<Void, Never>?

    func activate() {
        registerButtons(for: WaterSettings.shared.plan)
        WaterSettings.shared.$plan.dropFirst()
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] plan in
                self?.registerButtons(for: plan)
                self?.refreshAndReschedule()
            }
            .store(in: &subscriptions)
        // Every drink or Undo here also goes to the watch, wherever it was logged (Today, a
        // reminder's button, the widget).
        WaterTracker.shared.onChange = { [weak self] logged in
            PhoneSession.shared.send(logged)
            self?.drinkLogged(logged)
        }
    }

    /// After a drink here or on the watch: it answers a snoozed reminder too.
    @discardableResult
    func drinkLogged(_ logged: WaterLogged) -> Task<Void, Never> {
        if logged.ml > 0 {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.snoozeID])
        }
        return reschedule()
    }

    /// The notification's buttons follow your sizes. Logging needs the phone unlocked: Health
    /// can't be written while it's locked.
    private func registerButtons(for plan: WaterPlan) {
        let actions = WaterReminderAction.all(for: plan).map { action in
            UNNotificationAction(identifier: action.identifier, title: action.title,
                                 options: action == .snooze ? [] : [.authenticationRequired])
        }
        let category = UNNotificationCategory(identifier: WaterReminderAction.categoryID, actions: actions,
                                              intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Reads today's total from Health first (a drink may have been logged elsewhere). If Health
    /// can't be read (a locked phone), the reminders stay as they are.
    func refreshAndReschedule() {
        Task {
            guard await WaterTracker.shared.refresh() else { return }
            reschedule()
        }
    }

    /// Returns the work, for callers that must wait for it (a notification button, before iOS
    /// suspends the app again).
    @discardableResult
    func reschedule() -> Task<Void, Never> {
        let plan = WaterSettings.shared.plan
        let total = WaterTracker.shared.todayMl
        let reminders = plan.reminders(from: Date(), todayTotalMl: total, days: 14)
        let center = UNUserNotificationCenter.current()
        let previous = work
        let task = Task {
            await previous?.value
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(
                withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(WaterPlan.reminderIDPrefix) })
            for reminder in reminders {
                let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
                await add(id: reminder.id(), body: plan.reminderBody(reminder, totalMl: total),
                          trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            }
        }
        work = task
        return task
    }

    /// A button on a reminder was pressed. The app may have just been launched in the background
    /// for it, so today's total is read from Health first, and the reminders are re-planned before
    /// returning (iOS may suspend the app as soon as this ends).
    func handle(actionIdentifier: String) async {
        let plan = WaterSettings.shared.plan
        let fresh = await WaterTracker.shared.refresh()
        switch WaterReminderAction(identifier: actionIdentifier, plan: plan) {
        case .log(let size):
            // Logging re-plans through onChange; this last re-plan runs after it (each waits for
            // the one before), from the total Health now has.
            await WaterTracker.shared.log(size)
            await reschedule().value
        case .snooze:
            let total = WaterTracker.shared.todayMl
            let body = !fresh ? "Time for a glass." : plan.goalMl.map { "\(WaterFormat.total(total)) so far of your \(WaterFormat.amount($0)) goal." }
                ?? "\(WaterFormat.total(total)) so far today."
            await add(id: Self.snoozeID, body: body,
                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(WaterReminderAction.snoozeMinutes * 60),
                                                                 repeats: false))
        case nil:
            break
        }
    }

    private func add(id: String, body: String, trigger: UNNotificationTrigger) async {
        let content = UNMutableNotificationContent()
        content.title = WaterSettings.shared.plan.reminderTitle
        content.body = body
        content.sound = .default
        content.categoryIdentifier = WaterReminderAction.categoryID
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        } catch {
            log.error("Couldn't schedule water reminder: \(error.localizedDescription, privacy: .public)")
        }
    }
}
