import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct DatabaseRecoveryView: View {
    let database: DatabaseSession
    @State private var snapshots: [ImportSnapshots.Entry] = []
    @State private var importing = false
    @State private var exporting = false
    @State private var files: [URL] = []
    @State private var backup: DODOBackup?
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ContentUnavailableView("Couldn’t Open Tasks", systemImage: "externaldrive.badge.exclamationmark",
                                           description: Text("Check that your device has free space, then try again."))
                    Button("Try Again") {
                        database.retry()
                        if database.container == nil {
                            message = "DODO still can’t open your tasks. Try restarting your device or restore a backup."
                        }
                    }
                }
                Section {
                    Button("Export Database Files") {
                        do {
                            files = try database.store.rawFiles()
                            exporting = true
                        } catch {
                            message = "The database files are unavailable for export."
                        }
                    }
                } footer: {
                    Text("Save copies for data recovery. These files may contain private information and can’t be imported as a DODO backup.")
                }
                Section {
                    Button("Restore from Backup") { importing = true }
                    if busy { ProgressView("Reading backup…") }
                } footer: {
                    Text("Choose a DODO JSON backup to restore tasks, lists, and settings in a new database. The original files will be kept.")
                }
                if !snapshots.isEmpty {
                    Section("Import Snapshots") {
                        ForEach(snapshots) { entry in
                            Button {
                                do { backup = try ImportSnapshots().load(entry.id) }
                                catch { message = error.localizedDescription }
                            } label: {
                                LabeledContent(entry.date.formatted(date: .numeric, time: .standard)) {
                                    Text(entry.taskCount.map { "\($0.formatted()) tasks" } ?? "Unavailable")
                                }
                            }
                            .disabled(entry.taskCount == nil)
                        }
                    }
                }
            }
            .navigationTitle("Data Recovery")
            .disabled(busy)
            .onAppear {
                do { snapshots = try ImportSnapshots().entries() }
                catch { message = "Import snapshots could not be read." }
            }
            .sheet(isPresented: $exporting) {
                DatabaseFileExporter(files: files)
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                Task {
                    busy = true
                    defer { busy = false }
                    do {
                        let url = try result.get()
                        let file = try await Task.detached { try BackupFileContents.read(url) }.value
                        backup = try DODOBackup.decode(file.data)
                    } catch {
                        if (error as NSError).code != NSUserCancelledError { message = error.localizedDescription }
                    }
                }
            }
            .alert("Restore Data?", isPresented: Binding(
                get: { backup != nil }, set: { if !$0 { backup = nil } }
            ), presenting: backup) { selected in
                Button("Cancel", role: .cancel) {}
                Button("Restore", role: .destructive) {
                    do { try database.restore(selected) }
                    catch { message = "Restore failed. Your original files are still in place. \(error.localizedDescription)" }
                }
            } message: { selected in
                Text("Switch to \(selected.tasks.count.formatted()) tasks and settings from \(selected.exportedAt.formatted(date: .numeric, time: .standard))? Changes made after this backup won’t appear in DODO.")
            }
            .alert("Data Recovery", isPresented: Binding(
                get: { message != nil }, set: { if !$0 { message = nil } }
            )) { Button("OK") {} } message: { Text(message ?? "") }
        }
    }
}

private struct DatabaseFileExporter: UIViewControllerRepresentable {
    let files: [URL]

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        UIDocumentPickerViewController(forExporting: files, asCopy: true)
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
