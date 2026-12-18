import Foundation
import SwiftData
import Testing
@testable import DODO

@MainActor
struct TaskReminderTests {
    private func day(_ value: String) throws -> Date {
        try TaskRecord.dayFormat.parseStrategy.parse(value)
    }

    private func task(_ date: String, minute: Int = 10, lead: Int = 30) -> TaskRecord {
        let record = TaskRecord(title: "Review")
        record.dueDay = date
        record.dueMinute = minute
        record.reminderMinutes = lead
        return record
    }

    @Test func remindersCrossMidnightAndFollowRescheduling() throws {
        let now = try day("2026-12-18")
        let record = task("2026-12-19")
        let plans = try TaskReminder.upcoming([record], now: now)
        let first = try #require(plans.first)
        #expect(first.fire == TaskTime.date(on: now, minute: 1420))
        #expect(try TaskReminder.upcoming([record], now: first.fire).isEmpty)
        record.setDueDate(try day("2026-12-20"))
        #expect(record.dueMinute == 10 && record.reminderMinutes == 30)
        let moved = try #require(TaskReminder.upcoming([record], now: now).first)
        #expect(moved.id != first.id)
        #expect(moved.fire == first.fire.addingTimeInterval(86400))
        record.deletedAt = now
        #expect(try TaskReminder.upcoming([record], now: now).isEmpty)
        record.deletedAt = nil
        record.completedAt = now
        #expect(try TaskReminder.upcoming([record], now: now).isEmpty)
        record.completedAt = nil
        record.setDueDate(nil)
        #expect(record.dueMinute == nil && record.reminderMinutes == nil)
    }

    @Test func recurringRemindersPrioritizeNearestOccurrences() throws {
        let now = try day("2026-12-18")
        let daily = task("2026-12-12")
        daily.repeatRule = RepeatRule.daily.rawValue
        let single = task("2026-12-18", minute: 120, lead: 0)
        let plans = try TaskReminder.upcoming([daily, single], now: now, limit: 3)
        #expect(plans.count == 3)
        #expect(plans[0].fire == plans[0].due)
        #expect(plans.map { $0.due.formatted(TaskRecord.dayFormat) } == ["2026-12-18", "2026-12-19", "2026-12-20"])
        #expect(Set(plans.map(\.id)).count == 3)
    }

    @Test func timeDraftSupportsCustomOffsetsAndDisabledTime() {
        let record = task("2026-12-19", minute: 0, lead: 1440)
        var draft = TaskTimeDraft(task: record)
        #expect(draft.unit == .days && draft.amount == "1")
        #expect(!draft.differs(from: record))
        draft.unit = .hours
        draft.amount = "3"
        #expect(draft.lead == 180 && draft.differs(from: record))
        draft.amount = "-1"
        #expect(!draft.isValid)
        draft.hasTime = false
        #expect(draft.isValid && draft.minute == nil && draft.lead == nil)
    }

    @Test func timedRepeatAndBackupRoundTrip() throws {
        let container = try ModelContainer(for: TaskRecord.self, CompletionArchive.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let record = task("2026-12-18")
        record.repeatRule = RepeatRule.weekly.rawValue
        context.insert(record)
        record.completedAt = try day("2026-12-18")
        CompletedTaskCleanup.scheduleNext(after: record, context: context)
        try context.save()
        var backup = try DODOBackup.decode(BackupStore.snapshot(context: context).encoded())
        #expect(backup.tasks.count == 2)
        #expect(backup.tasks.allSatisfy { $0.dueMinute == 10 && $0.reminderMinutes == 30 })
        try BackupStore.apply(backup, mode: .replace, context: context, applyPreferences: false)
        let restored = try context.fetch(FetchDescriptor<TaskRecord>())
        #expect(restored.allSatisfy { $0.dueMinute == 10 && $0.reminderMinutes == 30 })
        backup.tasks[0].dueMinute = 1440
        #expect(throws: BackupError.self) { try backup.validate() }
        backup.tasks[0].dueMinute = nil
        #expect(throws: BackupError.self) { try backup.validate() }
    }
}
