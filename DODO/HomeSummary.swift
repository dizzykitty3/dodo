import Foundation

struct HomeSummary {
    struct Card {
        let count: Int
        let preview: [TaskRecord]
    }

    private var counts: [TaskList: Int] = [:]
    private var urgent: [TaskRecord] = []
    private let today: [TaskRecord]

    init(filter: TaskFilter, todayLimit: Int, urgentLimit: Int) {
        let window = filter.todayRules.window(at: filter.now)
        let todayCapacity = todayLimit == -1 ? Int.max : max(0, todayLimit)
        let urgentCapacity = urgentLimit == -1 ? Int.max : max(0, urgentLimit)
        var dueToday: [TaskRecord] = []
        var overdue = TodayRules.OverdueItems<TaskRecord>(limit: todayCapacity)

        for task in filter.tasks {
            if task.deletedAt != nil {
                counts[.deleted, default: 0] += 1
                continue
            }
            if task.completedAt != nil {
                counts[.completed, default: 0] += 1
                continue
            }
            if let list = task.list { counts[.custom(list), default: 0] += 1 }
            if task.isUrgent {
                counts[.urgent, default: 0] += 1
                if urgent.count < urgentCapacity { urgent.append(task) }
            }
            guard let day = task.dueDay else {
                counts[.noDate, default: 0] += 1
                continue
            }
            counts[.scheduled, default: 0] += 1
            guard let group = window.group(for: day) else { continue }
            counts[.today, default: 0] += 1
            // Either group may fill the preview before the other group is encountered.
            switch group {
            case .today:
                if dueToday.count < todayCapacity { dueToday.append(task) }
            case .overdue:
                overdue.add(task, day: day)
            }
        }
        let all = filter.tasks.count - counts[.deleted, default: 0]
        counts[.all] = all
        counts[.incomplete] = all - counts[.completed, default: 0]
        let ordered = filter.todayRules.todayFirst ? dueToday + overdue.ordered : overdue.ordered + dueToday
        today = Array(ordered.prefix(todayCapacity))
    }

    subscript(list: TaskList) -> Card {
        let preview: [TaskRecord] = switch list {
        case .urgent: urgent
        case .today: today
        default: []
        }
        return Card(count: counts[list, default: 0], preview: preview)
    }
}
