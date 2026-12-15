import Foundation
import SwiftData
import Testing
@testable import DODO

@MainActor
@Test func recoveryKeepsOriginalFilesAndReopensRestoredData() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let url = directory.appending(path: "Original.store")
    let store = DatabaseStore(url: url)
    let raw = Data("Damaged database".utf8)
    try raw.write(to: url)
    let session = DatabaseSession(store: store)
    #expect(session.container == nil)
    #expect(try Data(contentsOf: url) == raw)
    let wal = directory.appending(path: "Original.store-wal")
    try raw.write(to: wal)
    #expect(try Set(store.rawFiles().map(\.lastPathComponent)) == [url.lastPathComponent, wal.lastPathComponent])

    let source = try ModelContainer(for: TaskRecord.self, CompletionArchive.self,
                                    configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    source.mainContext.insert(TaskRecord(title: "Recovered"))
    try source.mainContext.save()
    defaults.set(3, forKey: "todayPreviewLimit")
    let backup = try BackupStore.snapshot(context: source.mainContext, defaults: defaults)
    defaults.set(1, forKey: "todayPreviewLimit")
    var invalid = backup
    invalid.archivedCompletedCount = -1
    #expect(throws: (any Error).self) { try store.restore(invalid, defaults: defaults) }
    #expect(try store.activeURL() == url)
    #expect(defaults.integer(forKey: "todayPreviewLimit") == 1)
    _ = try store.restore(backup, defaults: defaults)
    #expect(defaults.integer(forKey: "todayPreviewLimit") == 3)
    #expect(try Data(contentsOf: url) == raw)
    #expect(try Data(contentsOf: wal) == raw)
    let reopened = try DatabaseStore(url: url).open()
    #expect(try reopened.mainContext.fetch(FetchDescriptor<TaskRecord>()).map(\.title) == ["Recovered"])
}

@MainActor
@Test func recoveryRetryOpensOriginalAfterAccessIsRestored() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appending(path: "Original.store")
    let marker = directory.appending(path: "DODO-active-store")
    let id = UUID()
    try Data(id.uuidString.utf8).write(to: marker)
    let store = DatabaseStore(url: url)
    let session = DatabaseSession(store: store)
    #expect(session.container == nil)
    let missing = try store.activeURL()
    #expect(!FileManager.default.fileExists(atPath: missing.path))
    #expect(!FileManager.default.fileExists(atPath: url.path))
    try FileManager.default.removeItem(at: marker)
    session.retry()
    #expect(session.container != nil)
}
