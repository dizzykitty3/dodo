import SwiftData
import SwiftUI
import UserNotifications

struct TaskReminder: Equatable {
    static let prefix = "dodo.task."
    static let capacity = 60

    let id: String
    let title: String
    let due: Date
    let fire: Date

    var body: String { "Due \(due.formatted(date: .numeric, time: .shortened))" }

    static func upcoming(_ records: [TaskRecord], now: Date, limit: Int = capacity) throws -> [Self] {
        guard limit > 0 else { return [] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let calendar = Calendar(identifier: .gregorian)
        var results: [Self] = []
        for record in records {
            guard record.deletedAt == nil, record.completedAt == nil,
                  let day = record.dueDay, let minute = record.dueMinute,
                  let lead = record.reminderMinutes, TaskTime.validLead.contains(lead),
                  let scheduled = try? TaskRecord.dayFormat.parseStrategy.parse(day) else { continue }
            let key = try encoder.encode(record.persistentModelID).base64EncodedString()
            let offset = Double(lead) * 60
            let earliest = calendar.startOfDay(for: now.addingTimeInterval(offset))
            let previousDay = calendar.date(byAdding: .day, value: -1, to: earliest) ?? earliest
            var occurrence = scheduled
            while let due = TaskTime.date(on: occurrence, minute: minute) {
                let fire = due.addingTimeInterval(-offset)
                if results.count == limit, let last = results.last, fire > last.fire { break }
                if fire > now {
                    let id = prefix + key + "." + occurrence.formatted(TaskRecord.dayFormat)
                    let item = Self(id: id, title: record.title, due: due, fire: fire)
                    let index = results.firstIndex { ($0.fire, $0.id) > (fire, id) } ?? results.endIndex
                    results.insert(item, at: index)
                    if results.count > limit { results.removeLast() }
                }
                // Match automatic rollover, including restored occurrences that no longer roll over.
                guard !record.countedCompletion, record.successorKey == nil,
                      record.repeatRule != RepeatRule.never.rawValue else { break }
                let anchor = max(occurrence, previousDay)
                guard let next = CompletedTaskCleanup.nextScheduledDate(after: anchor, scheduled: scheduled, record: record),
                      next > occurrence else { break }
                occurrence = next
            }
        }
        return results
    }
}

final class ReminderDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderDelegate()

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                             withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }
}

@MainActor
final class ReminderScheduler {
    static let shared = ReminderScheduler()
    private var running = false
    private var needsRefresh = false

    func refresh(context: ModelContext, report: @escaping (String) -> Void) {
        needsRefresh = true
        guard !running else { return }
        running = true
        Task {
            defer { running = false }
            while needsRefresh {
                needsRefresh = false
                do { try await reconcile(context: context) }
                catch { report("Couldn’t update reminders. " + error.localizedDescription) }
            }
        }
    }

    private func reconcile(context: ModelContext) async throws {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(TaskReminder.prefix) }
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier))
            return
        }
        let descriptor = FetchDescriptor<TaskRecord>(predicate: #Predicate {
            $0.reminderMinutes != nil && $0.completedAt == nil && $0.deletedAt == nil
        })
        let plans = try TaskReminder.upcoming(context.fetch(descriptor), now: .now)
        let desired = Set(plans.map(\.id))
        let existing = Dictionary(uniqueKeysWithValues: pending.map { ($0.identifier, $0) })
        let obsolete = existing.keys.filter { !desired.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
        for plan in plans {
            guard !needsRefresh else { return }
            if let old = existing[plan.id], old.content.title == plan.title, old.content.body == plan.body,
               old.content.userInfo["fire"] as? Double == plan.fire.timeIntervalSince1970 { continue }
            guard plan.fire > .now else { continue }
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.body
            content.sound = .default
            content.userInfo = ["fire": plan.fire.timeIntervalSince1970]
            let calendar = Calendar(identifier: .gregorian)
            var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: plan.fire)
            components.calendar = calendar
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try await center.add(UNNotificationRequest(identifier: plan.id, content: content, trigger: trigger))
        }
    }
}

struct ReminderSync: ViewModifier {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var message: String?
    @State private var refreshOnActivation = true

    func body(content: Content) -> some View {
        content
            .onChange(of: phase, initial: true) { _, phase in
                if phase == .background { refreshOnActivation = true }
                if phase == .active && refreshOnActivation {
                    refreshOnActivation = false
                    sync()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave, object: context)) { _ in sync() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in sync() }
            .alert("Reminders", isPresented: Binding(
                get: { message != nil }, set: { if !$0 { message = nil } }
            )) { Button("OK") {} } message: { Text(message ?? "") }
    }

    private func sync() {
        ReminderScheduler.shared.refresh(context: context) { message = $0 }
    }
}
