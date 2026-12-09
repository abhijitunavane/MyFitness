import HealthKit
import OSLog

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "body-health")

/// Mirrors the body log with the Health app: entries are saved there as body mass and waist
/// circumference, and measurements from elsewhere (a smart scale) are read back.
@MainActor
enum BodyHealth {
    private static let store = HKHealthStore()

    private static func type(_ kind: BodyEntry.Kind) -> HKQuantityType {
        HKQuantityType(kind == .weight ? .bodyMass : .waistCircumference)
    }

    private static func unit(_ kind: BodyEntry.Kind) -> HKUnit {
        kind == .weight ? .gramUnit(with: .kilo) : .meterUnit(with: .centi)
    }

    private static let heightType = HKQuantityType(.height)
    private static var types: Set<HKQuantityType> { [type(.weight), type(.waist), heightType] }

    static func authorize() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        do {
            try await store.requestAuthorization(toShare: types, read: types)
            return true
        } catch {
            log.error("Body authorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    static func save(_ entry: BodyEntry, in bodyLog: BodyLog = .shared) async {
        guard await authorize() else { return }
        let sample = HKQuantitySample(type: type(entry.kind),
                                      quantity: HKQuantity(unit: unit(entry.kind), doubleValue: entry.value),
                                      start: entry.date, end: entry.date)
        do {
            try await store.save(sample)
            bodyLog.setHealthID(sample.uuid, for: entry.id)
        } catch {
            log.error("Saving to Health failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Removes the entry's sample from Health too (only ones this app may delete).
    static func delete(_ entry: BodyEntry) async {
        guard let id = entry.healthID, HKHealthStore.isHealthDataAvailable() else { return }
        do {
            _ = try await store.deleteObjects(of: type(entry.kind), predicate: HKQuery.predicateForObject(with: id))
        } catch {
            log.error("Deleting from Health failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Reads the last year of measurements and adds the ones the log doesn't have.
    static func refresh(into bodyLog: BodyLog = .shared) async {
        guard await authorize() else { return }
        let since = Calendar.current.date(byAdding: .year, value: -1, to: Date())
        var samples: [BodyEntry.HealthSample] = []
        for kind in BodyEntry.Kind.allCases {
            let descriptor = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: type(kind), predicate: HKQuery.predicateForSamples(withStart: since, end: nil))],
                sortDescriptors: [SortDescriptor(\.startDate)], limit: 1000)
            do {
                let results = try await descriptor.result(for: store)
                samples += results.map {
                    BodyEntry.HealthSample(id: $0.uuid, kind: kind, date: $0.startDate,
                                           value: $0.quantity.doubleValue(for: unit(kind)).rounded(toPlaces: 1))
                }
            } catch {
                log.error("Reading \(kind.rawValue, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        bodyLog.mergeHealthSamples(samples)
        await refreshHeight(into: bodyLog)
    }

    /// Takes Health's latest height, if it has one.
    private static func refreshHeight(into bodyLog: BodyLog) async {
        let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: heightType)],
                                                 sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 1)
        do {
            if let latest = try await descriptor.result(for: store).first {
                bodyLog.mergeHealthHeight(latest.quantity.doubleValue(for: .meterUnit(with: .centi)).rounded(toPlaces: 1),
                                          measuredAt: latest.startDate)
            }
        } catch {
            log.error("Reading height failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Sets the height here and saves it to Health as the latest height.
    static func saveHeight(_ cm: Double, in bodyLog: BodyLog = .shared) async {
        let now = Date()
        bodyLog.setHeight(cm, at: now)
        guard await authorize() else { return }
        let sample = HKQuantitySample(type: heightType, quantity: HKQuantity(unit: .meterUnit(with: .centi), doubleValue: cm),
                                      start: now, end: now)
        do { try await store.save(sample) } catch {
            log.error("Saving height failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
