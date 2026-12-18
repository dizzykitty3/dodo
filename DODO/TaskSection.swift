import Foundation

struct TaskSection: Identifiable {
    enum Period: String, CaseIterable {
        case overdue = "Overdue", today = "Today", tomorrow = "Tomorrow"
        case thisWeek = "This Week", nextWeek = "Next Week", later = "Later"
    }

    enum ID: Hashable {
        case period(Period)
        case tag(UUID?)
    }

    let id: ID
    let title: String
    let records: [TaskRecord]
    var divider = false

    static func today(_ sections: TodayRules.Sections<TaskRecord>) -> [Self] {
        let today = Self(id: .period(.today), title: Period.today.rawValue, records: sections.today)
        let overdue = Self(id: .period(.overdue), title: Period.overdue.rawValue, records: sections.overdue)
        return (sections.todayFirst ? [today, overdue] : [overdue, today]).filter { !$0.records.isEmpty }
    }

    static func custom(_ list: TaskListRecord, records: [TaskRecord]) -> [Self] {
        let buckets = Dictionary(grouping: records, by: \.tagID)
        return [Self(id: .tag(nil), title: "Untagged", records: buckets[nil] ?? [])] + list.tags.map {
            Self(id: .tag($0.id), title: $0.name, records: buckets[$0.id] ?? [])
        }
    }

    static func scheduled(_ records: [TaskRecord], today: Date, calendar: Calendar = .autoupdatingCurrent) -> [Self] {
        let start = calendar.startOfDay(for: today)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: start),
              let week = calendar.dateInterval(of: .weekOfYear, for: start),
              let followingWeek = calendar.dateInterval(of: .weekOfYear, for: week.end) else { return [] }
        let todayKey = start.formatted(TaskRecord.dayFormat)
        let tomorrowKey = tomorrow.formatted(TaskRecord.dayFormat)
        let nextWeekKey = week.end.formatted(TaskRecord.dayFormat)
        let laterKey = followingWeek.end.formatted(TaskRecord.dayFormat)
        let sorted = records.sorted {
            ($0.dueDay ?? "", $0.dueMinute ?? 1440) < ($1.dueDay ?? "", $1.dueMinute ?? 1440)
        }
        let buckets = Dictionary(grouping: sorted) { task -> Period in
            let day = task.dueDay ?? ""
            if day < todayKey { return .overdue }
            if day == todayKey { return .today }
            if day == tomorrowKey { return .tomorrow }
            if day < nextWeekKey { return .thisWeek }
            if day < laterKey { return .nextWeek }
            return .later
        }
        var needsDivider = buckets[.overdue] != nil || buckets[.today] != nil
        return Period.allCases.compactMap { period in
            guard let tasks = buckets[period] else { return nil }
            let divider = needsDivider && period != .today && period != .overdue
            if divider { needsDivider = false }
            return Self(id: .period(period), title: period.rawValue, records: tasks, divider: divider)
        }
    }
}
