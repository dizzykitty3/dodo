import SwiftUI
import SwiftData

@main
struct DODOApp: App {
    init() {
        if let value = UserDefaults.standard.string(forKey: "listBadgeContent") {
            UserDefaults.standard.set(ListBadgeContent.migratedValue(value), forKey: "listBadgeContent")
        }
        DateBadgePreferences.initializeFromSystem()
    }

    private let container: ModelContainer = {
        let schema = Schema([TaskRecord.self, CompletionArchive.self])
        #if DEBUG
        let inMemory = ProcessInfo.processInfo.arguments.contains("-ui-test-in-memory")
        #else
        let inMemory = false
        #endif
        // The App Group shares a widget snapshot. Keep the database at its original location.
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory,
                                               groupContainer: .none)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Could not open the DODO database: \(error)")
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(container)
    }
}
