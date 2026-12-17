import SwiftUI
import SwiftData

@main
struct DODOApp: App {
    init() {
        if let value = UserDefaults.standard.string(forKey: "listBadgeContent") {
            UserDefaults.standard.set(ListBadgeContent.migratedValue(value), forKey: "listBadgeContent")
        }
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "sortScheduledByDate")
        defaults.removeObject(forKey: "sortCompletedByDate")
        if defaults.object(forKey: "dateBadgeUsesSystem") == nil {
            defaults.set(BackupPreferences(defaults: defaults).usesSystemDateFormat, forKey: "dateBadgeUsesSystem")
        }
    }

    @State private var database = DatabaseSession(store: DatabaseStore())

    var body: some Scene {
        WindowGroup {
            if let container = database.container {
                ContentView()
                    .modifier(SystemBadgeFormatObserver())
                    .modelContainer(container)
            } else {
                DatabaseRecoveryView(database: database)
            }
        }
    }
}
