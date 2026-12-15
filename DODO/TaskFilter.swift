import Foundation
import SwiftData

struct TaskFilter {
    let tasks: [TaskRecord]
    let todayRules: TodayRules
    let now: Date
    var pendingRemoval: [PersistentIdentifier: Date] = [:]

    // Future dates are needed for upcoming widget timeline entries.
    var widgetData: TodayWidgetData {
        TodayWidgetData(tasks: tasks.compactMap { task in
            guard task.completedAt == nil, task.deletedAt == nil, task.dueDay != nil else { return nil }
            return TodayWidgetData.Task(title: task.title, dueDay: task.dueDay)
        }, rules: todayRules)
    }

    private func isActive(_ task: TaskRecord, includePending: Bool) -> Bool {
        task.completedAt == nil || (includePending && pendingRemoval[task.persistentModelID] == task.completedAt)
    }

    func todaySections(includePending: Bool) -> TodayRules.Sections<TaskRecord> {
        let active = tasks.filter { $0.deletedAt == nil && isActive($0, includePending: includePending) }
        return todayRules.sections(active, at: now, dueDay: \.dueDay)
    }

    func items(_ list: TaskList, includePending: Bool = false) -> [TaskRecord] {
        if list == .today { return todaySections(includePending: includePending).ordered }
        return tasks.filter { task in
            if list == .deleted { return task.deletedAt != nil }
            guard task.deletedAt == nil else { return false }
            if list == .all { return true }
            if list == .completed { return task.completedAt != nil }
            guard isActive(task, includePending: includePending) else { return false }
            switch list {
            case .all, .incomplete: return true
            case .noDate: return task.dueDay == nil
            case .urgent: return task.isUrgent
            case .scheduled: return task.dueDay != nil
            case .custom(let list): return task.list == list
            case .today, .completed, .deleted: return false
            }
        }
    }
}
