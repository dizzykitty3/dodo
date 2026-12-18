import SwiftUI

enum TaskList: Hashable, Identifiable {
    case today, urgent, completed, scheduled, noDate, all, incomplete, deleted, custom(TaskListRecord)

    static let builtIns: [TaskList] = [.urgent, .today, .scheduled, .noDate, .all, .incomplete, .completed, .deleted]

    var title: String {
        switch self {
        case .today: "Today"
        case .urgent: "Urgent"
        case .completed: "Completed"
        case .scheduled: "Scheduled"
        case .noDate: "No Date"
        case .all: "All Tasks"
        case .incomplete: "Incomplete"
        case .deleted: "Recently Deleted"
        case .custom(let list): list.name
        }
    }
    var list: TaskListRecord? {
        if case .custom(let list) = self { return list }
        return nil
    }
    var presetToday: Bool? {
        switch self {
        case .today, .scheduled: true
        case .noDate: false
        default: nil
        }
    }

    var hasPreview: Bool { self == .today || self == .urgent }
    var isCompact: Bool { self == .all || self == .incomplete || self == .completed || self == .deleted }

    var id: Self { self }
    var color: Color {
        switch self {
        case .deleted: Color.gray
        case .custom(let list): list.cardColor.color
        case .incomplete: Color(red: 0.30, green: 0.49, blue: 0.48)
        case .all: Color(red: 0.37, green: 0.39, blue: 0.44)
        case .today: Color(red: 0.35, green: 0.56, blue: 0.72)
        case .urgent: Color(red: 0.73, green: 0.39, blue: 0.54)
        case .completed: Color(red: 0.46, green: 0.50, blue: 0.53)
        case .scheduled: Color(red: 0.74, green: 0.44, blue: 0.44)
        case .noDate: Color.indigo
        }
    }

    var emptyState: (title: String, description: String)? {
        switch self {
        case .urgent:
            ("No Urgent Tasks", "Tasks marked as urgent appear here. Tap New Task to add one.")
        case .today:
            ("No Tasks for Today", "Tasks due today and overdue tasks appear here. Tap New Task to add one.")
        case .scheduled:
            ("No Scheduled Tasks", "Tasks with a due date appear here. Tap New Task and set a due date.")
        case .noDate:
            ("No Undated Tasks", "Tasks without a due date appear here. Tap New Task to add one.")
        case .all:
            ("No Tasks", "All your tasks appear here, including completed tasks. Tap New Task to add one.")
        case .incomplete:
            ("No Incomplete Tasks", "Tasks you haven’t completed appear here. Tap New Task to add one.")
        case .completed:
            ("No Completed Tasks", "Tasks you complete appear here.")
        case .deleted:
            ("No Recently Deleted Tasks", "Tasks you delete appear here before permanent deletion.")
        case .custom:
            nil
        }
    }

    var symbol: String {
        switch self {
        case .deleted: "trash"
        case .custom(let list): list.cardIcon.rawValue
        case .all: "tray.full.fill"
        case .incomplete: "circle.lefthalf.filled"
        case .today: "sun.max.fill"
        case .urgent: "star.fill"
        case .completed: "checkmark"
        case .scheduled: "calendar"
        case .noDate: "calendar.badge.minus"
        }
    }
}
