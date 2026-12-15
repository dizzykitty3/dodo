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
