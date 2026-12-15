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

    @State private var database = DatabaseSession(store: DatabaseStore())

    var body: some Scene {
        WindowGroup {
            if let container = database.container {
                ContentView().modelContainer(container)
            } else {
                DatabaseRecoveryView(database: database)
            }
        }
    }
}
