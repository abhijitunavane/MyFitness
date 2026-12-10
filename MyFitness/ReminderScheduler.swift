import Combine
import OSLog
import SwiftUI
import UserNotifications

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "reminders")

/// Keeps the next two weeks of workout reminders scheduled (see `Reminders.plan`): re-plans when
/// the app opens, when a workout is logged or deleted, and when the settings change.
@MainActor
final class ReminderScheduler: ObservableObject {
    static let shared = ReminderScheduler()

    @Published var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.enabledKey); reschedule() }
    }
    @Published var time: ReminderTime {
        didSet {
            defaults.set(time.hour, forKey: Self.hourKey)
            defaults.set(time.minute, forKey: Self.minuteKey)
            reschedule()
        }
    }

    private let defaults = UserDefaults.standard
    private var subscriptions: Set<AnyCancellable> = []
    /// The last reschedule; each waits for the one before, so an older plan can't land last.
    private var work: Task<Void, Never>?

    private init() {
        isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        time = ReminderTime(hour: defaults.object(forKey: Self.hourKey) as? Int ?? ReminderTime.standard.hour,
                            minute: defaults.object(forKey: Self.minuteKey) as? Int ?? ReminderTime.standard.minute)
    }

    func activate() {
        // `records` publishes on every change (logged, merged, deleted); dropFirst skips the initial value.
        // A changed routine or start date changes what each reminder says. (objectWillChange fires
        // before the change; the debounce runs after it has landed.)
        WorkoutLog.shared.$records.dropFirst().map { _ in () }
            .merge(with: PlanSettings.shared.objectWillChange.map { _ in () },
                   WorkoutStore.shared.objectWillChange.map { _ in () },
                   DumbbellSettings.shared.objectWillChange.map { _ in () })
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.reschedule() }
            .store(in: &subscriptions)
        reschedule()
    }

    func reschedule() {
        let center = UNUserNotificationCenter.current()
        let reminders = isEnabled
            ? Reminders.plan(program: .current, records: WorkoutLog.shared.records, now: Date(), time: time)
            : []
        let previous = work
        work = Task {
            await previous?.value
            let pending = await center.pendingNotificationRequests()
            let old = pending.map(\.identifier).filter { $0.hasPrefix(Reminders.idPrefix) }
            center.removePendingNotificationRequests(withIdentifiers: old)
            for r in reminders {
                let content = UNMutableNotificationContent()
                content.title = r.title
                content.body = r.body
                content.sound = .default
                let parts = Program.standard.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: r.date)
                let request = UNNotificationRequest(identifier: r.id, content: content,
                                                    trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
                do { try await center.add(request) } catch {
                    log.error("Couldn't schedule reminder: \(error.localizedDescription, privacy: .public)")
                }
            }
            log.info("Scheduled \(reminders.count) reminders")
        }
    }

    private static let enabledKey = "reminders.enabled"
    private static let hourKey = "reminders.hour"
    private static let minuteKey = "reminders.minute"
}

/// Today's reminder settings: on or off, and the time.
/// The reminders sheet (from Today's bell).
struct ReminderSettingsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ReminderSettingsForm()
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

/// Reminder on/off and time; also pushed from Settings.
struct ReminderSettingsForm: View {
    @ObservedObject private var scheduler = ReminderScheduler.shared

    var body: some View {
        Form {
            Section {
                Toggle("Workout reminders", isOn: $scheduler.isEnabled)
                if scheduler.isEnabled {
                    DatePicker("Time", selection: timeBinding, displayedComponents: .hourAndMinute)
                }
            } footer: {
                Text("A reminder on each planned day (not rest days), naming the workout and the suggested weight. No reminder on a day you've already trained.")
            }
        }
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var timeBinding: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: scheduler.time.hour, minute: scheduler.time.minute, second: 0, of: Date()) ?? Date()
        } set: { date in
            let c = Calendar.current.dateComponents([.hour, .minute], from: date)
            scheduler.time = ReminderTime(hour: c.hour ?? 7, minute: c.minute ?? 0)
        }
    }
}
