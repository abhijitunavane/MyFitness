import Combine
import Foundation

/// One body measurement: weight in kg or waist in cm.
struct BodyEntry: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case weight, waist
        var unit: String { self == .weight ? "kg" : "cm" }
        var title: String { self == .weight ? "Weight" : "Waist" }
    }

    /// A body-mass or waist sample read from the Health app.
    struct HealthSample: Hashable {
        let id: UUID
        let kind: Kind
        let date: Date
        let value: Double
    }

    var id = UUID()
    var kind: Kind
    var date: Date
    var value: Double
    /// The matching sample in the Health app, once saved there or read from there.
    var healthID: UUID?

    init(kind: Kind, date: Date, value: Double) {
        self.kind = kind
        self.date = date
        self.value = value
    }
}

/// Weight and waist measurements, on the phone, oldest first. Mirrored to the Health app.
final class BodyLog: ObservableObject {
    static let shared = BodyLog(fileURL: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("body.json"))

    @Published private(set) var all: [BodyEntry] = []
    /// The height for BMI, in cm: typed here or read from Health.
    @Published private(set) var heightCm: Double?
    /// When the height was typed here or measured in Health.
    private var heightDate: Date?
    /// The goal weight and date; nil until set.
    @Published private(set) var goal: WeightGoal?
    private let fileURL: URL
    /// Health samples deleted here; never merged in again.
    private var dismissed: Set<UUID> = []

    private struct Saved: Codable {
        var entries: [BodyEntry]
        var dismissed: Set<UUID>
        var heightCm: Double?
        var heightDate: Date?
        var goal: WeightGoal?
    }

    init(fileURL: URL) {
        self.fileURL = fileURL
        guard let data = try? Data(contentsOf: fileURL) else { return }
        if let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            all = saved.entries.sorted { $0.date < $1.date }
            dismissed = saved.dismissed
            heightCm = saved.heightCm
            heightDate = saved.heightDate
            goal = saved.goal
        } else if let list = try? JSONDecoder().decode([BodyEntry].self, from: data) {   // before dismissed was kept
            all = list.sorted { $0.date < $1.date }
        }
    }

    func entries(_ kind: BodyEntry.Kind) -> [BodyEntry] { all.filter { $0.kind == kind } }

    func add(_ entry: BodyEntry) {
        all.append(entry)
        all.sort { $0.date < $1.date }
        save()
    }

    /// Removes an entry. One read from Health is remembered, so the next read doesn't bring it
    /// back (Health only lets an app delete what it saved itself, e.g. not a smart scale's).
    func delete(_ id: UUID) {
        if let hid = all.first(where: { $0.id == id })?.healthID { dismissed.insert(hid) }
        all.removeAll { $0.id == id }
        save()
    }

    /// Sets the height typed here; one outside 100–250 cm is ignored.
    func setHeight(_ cm: Double, at date: Date = Date()) {
        guard BMI.heightRange.contains(cm) else { return }
        heightCm = cm
        heightDate = date
        save()
    }

    /// Health's latest height: taken only if measured after the one here, so a save to Health
    /// that failed (or a read that started before Save) never undoes an edit.
    func setGoal(_ goal: WeightGoal?) {
        self.goal = goal
        save()
    }

    func mergeHealthHeight(_ cm: Double, measuredAt: Date) {
        guard BMI.heightRange.contains(cm), heightDate.map({ measuredAt > $0 }) ?? true else { return }
        guard cm != heightCm || heightDate != measuredAt else { return }
        heightCm = cm
        heightDate = measuredAt
        save()
    }

    func setHealthID(_ healthID: UUID, for id: UUID) {
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        all[i].healthID = healthID
        save()
    }

    /// Adds Health samples this log doesn't have yet (e.g. from a smart scale).
    func mergeHealthSamples(_ samples: [BodyEntry.HealthSample]) {
        let known = Set(all.compactMap(\.healthID)).union(dismissed)
        let new = samples.filter { !known.contains($0.id) }
        guard !new.isEmpty else { return }
        for s in new {
            var e = BodyEntry(kind: s.kind, date: s.date, value: s.value)
            e.healthID = s.id
            all.append(e)
        }
        all.sort { $0.date < $1.date }
        save()
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Saved(entries: all, dismissed: dismissed, heightCm: heightCm, heightDate: heightDate, goal: goal)).write(to: fileURL, options: .atomic)
        } catch {
            print("BodyLog: couldn't save: \(error)")
        }
    }
}

enum BodyStats {
    /// The average of the entries in the 7 days up to `date`; daily ups and downs of weight hide the trend.
    static func sevenDayAverage(_ entries: [BodyEntry], on date: Date) -> Double? {
        let from = date.addingTimeInterval(-7 * 86_400)
        let week = entries.filter { $0.date > from && $0.date <= date }
        guard !week.isEmpty else { return nil }
        return (week.reduce(0) { $0 + $1.value } / Double(week.count)).rounded(toPlaces: 1)
    }

    /// Latest minus first; nil with fewer than two entries.
    static func change(_ entries: [BodyEntry]) -> Double? {
        let sorted = entries.sorted { $0.date < $1.date }
        guard sorted.count >= 2, let first = sorted.first, let last = sorted.last else { return nil }
        return (last.value - first.value).rounded(toPlaces: 1)
    }
}
