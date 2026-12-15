import Foundation
import Testing
@testable import DODO

struct TodayRulesTests {
    private let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 12))!
    private let tasks = [
        TodayWidgetData.Task(title: "Undated", dueDay: nil),
        TodayWidgetData.Task(title: "First", dueDay: "2026-12-15"),
        TodayWidgetData.Task(title: "Old", dueDay: "2026-12-12"),
        TodayWidgetData.Task(title: "Tomorrow", dueDay: "2026-12-16"),
        TodayWidgetData.Task(title: "Boundary", dueDay: "2026-12-13"),
        TodayWidgetData.Task(title: "Second", dueDay: "2026-12-15")
    ]

    @Test func defaultsExcludeUndatedAndPreserveOrderWithinGroups() {
        let sections = TodayRules().sections(tasks, at: date, dueDay: \.dueDay)
        #expect(sections.ordered.map(\.title) == ["Old", "Boundary", "First", "Second"])
    }

    @Test func previousWidgetSnapshotIgnoresUndatedPreference() throws {
        let json = #"{"tasks":[{"title":"Undated"}],"hideUndated":false}"#
        let data = try JSONDecoder().decode(TodayWidgetData.self, from: Data(json.utf8))
        #expect(data.rules.sections(data.tasks, at: date, dueDay: \.dueDay).ordered.isEmpty)
    }

    @Test func widgetReevaluatesCutoffAndOrderingAtMidnight() throws {
        let rules = TodayRules(overdueDays: 2, todayFirst: true)
        let snapshot = try JSONEncoder().encode(TodayWidgetData(tasks: tasks, rules: rules))
        let data = try JSONDecoder().decode(TodayWidgetData.self, from: snapshot)
        let today = data.rules.sections(data.tasks, at: date, dueDay: \.dueDay)
        #expect(today.ordered.map(\.title) == ["First", "Second", "Boundary"])
        let tomorrow = Calendar.current.startOfDay(for: Calendar.current.date(byAdding: .day, value: 1, to: date)!)
        let next = data.rules.sections(data.tasks, at: tomorrow, dueDay: \.dueDay)
        #expect(next.ordered.map(\.title) == ["Tomorrow", "First", "Second"])
    }
}
