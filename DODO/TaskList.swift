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
    var canCreateTask: Bool { self != .completed && self != .deleted }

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
