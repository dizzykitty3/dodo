import Foundation
import SwiftData
import OSLog

@MainActor
struct DatabaseStore {
    let original: ModelConfiguration
    private let schema = Schema([TaskRecord.self, CompletionArchive.self])
    private var directory: URL { original.url.deletingLastPathComponent() }
    private var marker: URL { directory.appending(path: "DODO-active-store") }

    init(url: URL? = nil) {
        if let url {
            original = ModelConfiguration(schema: schema, url: url)
        } else {
            // Only widget snapshots belong in the App Group.
            original = ModelConfiguration(schema: schema, groupContainer: .none)
        }
    }

    private func recoveredURL(_ id: UUID) -> URL {
        directory.appending(path: "DODO-\(id.uuidString).store")
    }

    func activeURL() throws -> URL {
        let data: Data
        do {
            data = try Data(contentsOf: marker)
        } catch CocoaError.fileReadNoSuchFile {
            return original.url
        }
        guard let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) else {
            throw BackupError.invalid("The saved database location could not be read.")
        }
        return recoveredURL(id)
    }

    func open() throws -> ModelContainer {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ui-test-in-memory") {
            return try makeContainer(ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        }
        #endif
        let url = try activeURL()
        if url == original.url { return try makeContainer(original) }
        // Never let SwiftData silently recreate a missing recovery store.
        guard try url.checkResourceIsReachable() else { throw CocoaError(.fileReadNoSuchFile) }
        return try makeContainer(ModelConfiguration(schema: schema, url: url))
    }

    private func makeContainer(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: [configuration])
    }

    func rawFiles() throws -> [URL] {
        let url = try activeURL()
        let names = Set(["", "-wal", "-shm", "-journal"].map { url.lastPathComponent + $0 })
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { names.contains($0.lastPathComponent) }
        guard !files.isEmpty else { throw CocoaError(.fileReadNoSuchFile) }
        return files
    }

    func restore(_ backup: DODOBackup, defaults: UserDefaults = .standard) throws -> ModelContainer {
        try backup.validate()
        let id = UUID()
        let url = recoveredURL(id)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let container = try makeContainer(ModelConfiguration(schema: schema, url: url))
        try BackupStore.apply(backup, mode: .replace, context: container.mainContext, applyPreferences: false)
        // Publish only a fully saved store. Keep the previous database and its sidecars intact.
        try Data(id.uuidString.utf8).write(to: marker, options: .atomic)
        backup.preferences.apply(to: defaults)
        return container
    }
}

@MainActor
@Observable
final class DatabaseSession {
    private(set) var container: ModelContainer?
    let store: DatabaseStore

    init(store: DatabaseStore) {
        self.store = store
        retry()
    }

    func retry() {
        guard container == nil else { return }
        do {
            container = try store.open()
        } catch {
            Logger().error("Cannot open task database: \(String(describing: error), privacy: .private)")
        }
    }

    func restore(_ backup: DODOBackup) throws {
        guard container == nil else { return }
        container = try store.restore(backup)
    }
}
