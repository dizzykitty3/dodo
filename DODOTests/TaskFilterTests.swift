import Foundation
import SwiftData
import Testing
@testable import DODO

@MainActor
@Test func taskFiltersRespectListMembershipAndTaskState() {
    let now = Date.now
    let work = TaskListRecord(name: "Work")
    let active = TaskRecord(title: "Due today")
    active.dueDay = now.formatted(TaskRecord.dayFormat)
    active.list = work
    active.isUrgent = true
    let undated = TaskRecord(title: "Unscheduled")
    let completed = TaskRecord(title: "Done")
    completed.completedAt = now
    completed.list = work
    let deleted = TaskRecord(title: "Deleted")
    deleted.completedAt = now
    deleted.deletedAt = now
    deleted.isUrgent = true
    let filter = TaskFilter(tasks: [active, undated, completed, deleted], todayRules: TodayRules(), now: now)
    #expect(filter.items(.all) == [active, undated, completed])
    #expect(filter.items(.incomplete) == [active, undated])
    #expect(filter.items(.noDate) == [undated])
    #expect(filter.items(.today) == [active])
    #expect(filter.items(.urgent) == [active])
    #expect(filter.items(.scheduled) == [active])
    #expect(filter.items(.custom(work)) == [active])
    #expect(filter.items(.completed) == [completed])
    #expect(filter.items(.deleted) == [deleted])
}

@MainActor
@Test func pendingCompletionOnlyStaysVisibleInTheOpenList() throws {
    let now = Date.now
    let done = TaskRecord(title: "Done")
    done.completedAt = now
    done.dueDay = now.formatted(TaskRecord.dayFormat)
    let future = TaskRecord(title: "Tomorrow")
    let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: now))
    future.dueDay = tomorrow.formatted(TaskRecord.dayFormat)
    var filter = TaskFilter(tasks: [done, future], todayRules: TodayRules(), now: now,
                            pendingRemoval: [done.persistentModelID: now])
    #expect(filter.items(.today, includePending: true) == [done])
    #expect(filter.items(.today).isEmpty)
    #expect(filter.widgetData.tasks.map(\.title) == ["Tomorrow"])
    filter.pendingRemoval.removeAll()
    #expect(filter.items(.today, includePending: true).isEmpty)
}

@MainActor
@Test func homeCardsMatchListCountsAndOrderedPreviews() throws {
    let now = try TaskRecord.dayFormat.parseStrategy.parse("2026-12-15")
    let lists = [TaskListRecord(name: "Work"), TaskListRecord(name: "Home"), TaskListRecord(name: "Empty")]
    let cards = TaskList.builtIns + lists.map(TaskList.custom)
    let dates: [String?] = ["2026-12-15", "2026-12-13", nil, "2026-12-16", "2026-12-12"]
    let tasks = (0..<50).map { i in
        let record = TaskRecord(title: "Task \(i)")
        record.dueDay = dates[i % dates.count]
        record.isUrgent = i.isMultiple(of: 2)
        if i % 3 != 2 { record.list = lists[i % 3] }
        if i.isMultiple(of: 7) { record.completedAt = now }
        if i.isMultiple(of: 11) { record.deletedAt = now }
        return record
    }
    for todayFirst in [true, false] {
        let rules = TodayRules(overdueDays: 2, todayFirst: todayFirst)
        let filter = TaskFilter(tasks: tasks, todayRules: rules, now: now)
        for (todayLimit, urgentLimit) in [(0, 1), (2, 0), (5, -1), (-1, 3)] {
            let summary = HomeSummary(filter: filter, todayLimit: todayLimit, urgentLimit: urgentLimit)
            for card in cards {
                let expected = filter.items(card)
                let limit = card == .today ? todayLimit : urgentLimit
                let preview = card.hasPreview ? Array(expected.prefix(limit == -1 ? expected.count : limit)) : []
                #expect(summary[card].count == expected.count)
                #expect(summary[card].preview == preview)
            }
        }
    }
}

@MainActor
@Test func recentlyDeletedSearchIsIsolatedAndUsesDeletionTime() {
    let now = Date.now
    let first = TaskRecord(title: "Report A")
    let second = TaskRecord(title: "Report B")
    let active = TaskRecord(title: "Report C")
    first.deletedAt = now.addingTimeInterval(-60)
    second.deletedAt = now
    let filter = TaskFilter(tasks: [active, first, second], todayRules: TodayRules(), now: now)
    #expect(filter.items(.deleted) == [second, first])
    #expect(filter.search(" report ", from: .deleted).map(\.record) == [second, first])
    #expect(filter.search("report", from: .all).map(\.record) == [active])
    second.deletedAt = nil
    #expect(filter.search("", from: .deleted).map(\.record) == [first])
}

@MainActor
@Test func scheduledAndTodayOverrideDefaultDueDate() {
    #expect(TaskList.scheduled.presetToday == true)
    #expect(TaskList.today.presetToday == true)
    #expect(TaskList.noDate.presetToday == false)
    #expect(TaskList.urgent.presetToday == nil)
}

@MainActor
@Test func earliestOverdueTasksLeadTodayAcrossPreviewsAndList() throws {
    let now = try TaskRecord.dayFormat.parseStrategy.parse("2026-12-15")
    let tasks = ["14", "15", "13", "12", "12"].enumerated().map { index, day in
        let task = TaskRecord(title: String(index))
        task.dueDay = "2026-12-" + day
        return task
    }
    let filter = TaskFilter(tasks: tasks, todayRules: TodayRules(), now: now)
    let expected = ["3", "4", "2", "0", "1"]
    #expect(filter.items(.today).map(\.title) == expected)
    let summary = HomeSummary(filter: filter, todayLimit: 2, urgentLimit: 0)
    #expect(summary[.today].preview.map(\.title) == ["3", "4"])
    #expect(summary[.today].count == 5)
    let widget = filter.widgetData
    #expect(widget.rules.sections(widget.tasks, at: now, dueDay: \.dueDay).ordered.map(\.title) == expected)
}
