import Foundation
import Testing
@testable import DODO

@MainActor
struct TaskSectionTests {
    private func task(_ day: String) -> TaskRecord {
        let task = TaskRecord(title: day)
        task.dueDay = day
        return task
    }

    @Test func scheduledFiltersUseExistingDateGroupsAndOrder() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = 2
        let now = try TaskRecord.dayFormat.parseStrategy.parse("2026-12-15")
        let records = ["2026-12-28", "2026-12-21", "2026-12-19", "2026-12-17",
                       "2026-12-16", "2026-12-15", "2026-12-14"].map(task)
        let sections = TaskSection.scheduled(records, today: now, calendar: calendar)
        #expect(sections.map(\.title) == ["Overdue", "Today", "Tomorrow", "This Week", "Next Week", "Later"])
        #expect(sections.filter(\.divider).map(\.title) == ["Tomorrow"])
        #expect(sections.flatMap(\.records).map(\.title) == records.map(\.title).sorted())
    }

    @Test func todayFiltersRespectPreferencesAndOmitEmptyGroups() throws {
        let now = try TaskRecord.dayFormat.parseStrategy.parse("2026-12-15")
        let records = ["2026-12-12", "2026-12-15"].map(task)
        let rules = TodayRules(todayFirst: true)
        let sections = TaskSection.today(rules.sections(records, at: now, dueDay: \.dueDay))
        #expect(sections.map(\.title) == ["Today", "Overdue"])
        let hidden = TodayRules(overdueDays: 1)
        #expect(TaskSection.today(hidden.sections(records, at: now, dueDay: \.dueDay)).map(\.title) == ["Today"])
    }

    @Test func customFiltersKeepEmptyTagsAndUseStableIDs() {
        let list = TaskListRecord(name: "Work")
        let tag = TaskTag(name: "Planning")
        list.tags = [tag, TaskTag(name: "Empty")]
        let record = TaskRecord(title: "Review")
        record.tagID = tag.id
        let sections = TaskSection.custom(list, records: [record])
        #expect(sections.map(\.title) == ["Untagged", "Planning", "Empty"])
        #expect(sections.map { $0.records.count } == [0, 1, 0])
        list.tags[0].name = "Projects"
        #expect(TaskSection.custom(list, records: [record]).map(\.id) == sections.map(\.id))
    }
}
