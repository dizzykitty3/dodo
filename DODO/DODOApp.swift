import SwiftUI
import SwiftData
import UserNotifications

@main
struct DODOApp: App {
    init() {
        UNUserNotificationCenter.current().delegate = ReminderDelegate.shared
        if let value = UserDefaults.standard.string(forKey: "listBadgeContent") {
            UserDefaults.standard.set(ListBadgeContent.migratedValue(value), forKey: "listBadgeContent")
        }
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "sortScheduledByDate")
        defaults.removeObject(forKey: "sortCompletedByDate")
    }

    @State private var database = DatabaseSession(store: DatabaseStore())

    var body: some Scene {
        WindowGroup {
            if let container = database.container {
                ContentView()
                    .modifier(SystemBadgeFormatObserver())
                    .modifier(ReminderSync())
                    .modelContainer(container)
            } else {
                DatabaseRecoveryView(database: database)
            }
        }
    }
}
