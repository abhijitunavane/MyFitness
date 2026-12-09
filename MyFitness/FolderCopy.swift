import Combine
import Foundation
import OSLog

private let log = Logger(subsystem: "com.abhicodes.myfitness", category: "folder-copy")

/// Keeps workouts.csv, exercises.csv and body.csv in a folder the user picked once (iCloud Drive ›
/// MyFitness), rewritten a moment after the log or a body entry changes. Access to the folder is kept
/// as a bookmark, so no iCloud entitlement is needed.
@MainActor
final class FolderCopy: ObservableObject {
    static let shared = FolderCopy()

    @Published private(set) var folderName: String?
    @Published private(set) var lastWritten: Date?
    @Published private(set) var problem: String?

    private let defaults = UserDefaults.standard
    private static let bookmarkKey = "folderCopy.bookmark"
    private var pending: Task<Void, Never>?
    private var watching: AnyCancellable?

    private init() {
        folderName = resolve()?.lastPathComponent
    }

    /// Starts writing whenever the log or the body entries change.
    func activate() {
        watching = WorkoutLog.shared.$records.combineLatest(BodyLog.shared.$all)
            .dropFirst()
            .sink { [weak self] _ in self?.writeSoon() }
        writeSoon()
    }

    /// The folder picked in Settings: kept and written to at once.
    func choose(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            defaults.set(try url.bookmarkData(), forKey: Self.bookmarkKey)
            folderName = url.lastPathComponent
            problem = nil
            writeSoon(after: 0)
        } catch {
            problem = "Couldn't keep access to that folder."
            log.error("Bookmark failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func stop() {
        defaults.removeObject(forKey: Self.bookmarkKey)
        folderName = nil
        lastWritten = nil
        problem = nil
    }

    private func writeSoon(after seconds: Double = 2) {
        guard defaults.data(forKey: Self.bookmarkKey) != nil else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            if seconds > 0 { guard (try? await Task.sleep(for: .seconds(seconds))) != nil else { return } }
            self?.write()
        }
    }

    private func write() {
        guard let folder = resolve() else {
            problem = "The folder can't be found. Pick it again."
            return
        }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        var failure: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: nil) { url in
            do { try DataExport.write(to: url, records: WorkoutLog.shared.records, body: BodyLog.shared.all) }
            catch { failure = error }
        }
        if let failure {
            problem = "Couldn't write the files."
            log.error("Write failed: \(failure.localizedDescription, privacy: .public)")
        } else {
            lastWritten = Date()
            problem = nil
        }
    }

    private func resolve() -> URL? {
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, bookmarkDataIsStale: &stale) else { return nil }
        if stale, let fresh = try? url.bookmarkData() { defaults.set(fresh, forKey: Self.bookmarkKey) }
        return url
    }
}
