import SwiftUI
import SwiftData

struct TaskRow: View {
    let record: TaskRecord
    let lists: [TaskListRecord]
    let onEdit: (TaskRecord) -> Void
    let showToast: (String) -> Void
    var details: [TaskSearchResult.Detail] = []
    var toggle: ((UUID?) throws -> Void)?
    private var listBadge = ListBadgePreferences()
    @Environment(\.modelContext) private var context
    @State private var storageError: String?

    var body: some View {
        if record.deletedAt != nil {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TaskTitle(title: record.title)
                        TaskBadges(record: record)
                    }
                    let badgeTitle = listBadge.title(for: record)
                    DueTimeLabel(record: record)
                    SearchDetails(details: details, badgeTitle: badgeTitle)
                    TaskListDetails(quickActionRecord: nil, badgeTitle: badgeTitle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button("Restore") {
                    record.restoredCompletion = record.completedAt
                    record.deletedAt = nil
                    do { try context.save(); showToast("Task restored") }
                    catch { context.rollback(); storageError = error.localizedDescription }
                }
                .buttonStyle(.glass)
            }
            .alert("Couldn’t restore task", isPresented: Binding(
                get: { storageError != nil }, set: { if !$0 { storageError = nil } }
            )) { Button("OK") {} } message: { Text(storageError ?? "") }
        } else {
            CompletionRow(record: record, searchDetails: details, onEdit: { onEdit(record) }, toggle: toggle)
                .modifier(TaskQuickActions(record: record, lists: lists, onDuplicate: { showToast("Task duplicated") }))
        }
    }
}

private let taskCheckboxWidth: CGFloat = 44

extension EnvironmentValues {
    @Entry var showsTaskListBadge = true
    @Entry var hidesOlderCompletedSubtasks = false
}

private struct CompletionRow: View {
    @Environment(\.showsTaskListBadge) private var showsTaskListBadge
    @Environment(\.hidesOlderCompletedSubtasks) private var hidesOlderCompletedSubtasks
    private var listBadge = ListBadgePreferences()
    let record: TaskRecord
    let searchDetails: [TaskSearchResult.Detail]
    let onEdit: () -> Void
    let toggle: ((UUID?) throws -> Void)?
    @State private var errorMessage: String?

    private var visibleSubtasks: [Subtask] {
        let children = record.displayedSubtasks
        guard hidesOlderCompletedSubtasks else { return children }
        // Legacy subtasks have no completion timestamp; use their list order as a stable fallback.
        let latest = children.filter(\.isComplete).enumerated().max {
            let lhs = $0.element.completedAt ?? .distantPast
            let rhs = $1.element.completedAt ?? .distantPast
            return lhs == rhs ? $0.offset < $1.offset : lhs < rhs
        }?.element.id
        return children.filter { !$0.isComplete || $0.id == latest }
    }

    var body: some View {
        let completed = record.completedAt != nil
        let details = TaskListDetails(
            quickActionRecord: completed ? nil : record,
            badgeTitle: showsTaskListBadge ? listBadge.title(for: record) : nil
        )
        let overdue = !completed && (record.dueDay.map { $0 < Date.now.formatted(TaskRecord.dayFormat) } ?? false)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: details.isEmpty ? .center : .top, spacing: 6) {
                if let toggle {
                    Button {
                        do { try toggle(nil) } catch { errorMessage = error.localizedDescription }
                    } label: {
                        Image(systemName: completed ? "checkmark.circle.fill" : record.subtasks.contains(where: \.isComplete) ? "circle.lefthalf.filled" : "circle")
                            .font(.title3)
                            .foregroundStyle(record.isUrgent || overdue ? Color.red : Color.accentColor)
                            .frame(width: taskCheckboxWidth, height: 44)
                    }
                    .buttonStyle(.borderless)
                    .disabled(!record.subtasks.isEmpty)
                    .accessibilityLabel(completed ? "Restore " + record.title : "Complete " + record.title)
                }
                HStack(alignment: .center, spacing: 6) {
                    VStack(alignment: .leading, spacing: 0) {
                        Button(action: onEdit) {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    TaskTitle(title: record.title).strikethrough(completed)
                                    TaskBadges(record: record)
                                }
                                DueTimeLabel(record: record)
                                SearchDetails(details: searchDetails, badgeTitle: details.badgeTitle)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                            .foregroundStyle(completed ? .secondary : .primary)
                        }
                        .buttonStyle(.plain)
                        details
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button(action: onEdit) {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .frame(width: 24, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Edit " + record.title)
                }
            }
            if let toggle {
                ForEach(visibleSubtasks) { child in
                    Button {
                        do { try toggle(child.id) } catch { errorMessage = error.localizedDescription }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: child.isComplete ? "checkmark.circle.fill" : "circle")
                                .frame(width: 44, height: 44)
                            TaskTitle(title: child.title).strikethrough(child.isComplete)
                        }
                        .foregroundStyle(child.isComplete || completed ? Color.secondary : Color.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(child.isComplete ? "Completed" : "Incomplete")
                    .padding(.leading, 24)
                }
            }
        }
        .listRowInsets(.vertical, 4)
        .alert("Couldn’t update task", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }
}

private struct SearchDetails: View {
    let details: [TaskSearchResult.Detail]
    let badgeTitle: String?

    var body: some View {
        ForEach(details.indices, id: \.self) { index in
            Group {
                switch details[index] {
                case .subtask(let text): Label(text, systemImage: "checklist")
                case .note(let text): Label(text, systemImage: "note.text")
                case .list(let text):
                    if badgeTitle?.contains(text) != true { Label(text, systemImage: "list.bullet") }
                case .tag(let text):
                    if badgeTitle?.contains(text) != true { Label(text, systemImage: "tag") }
                case .link(let text): Label(text, systemImage: "link")
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct TaskTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .lineLimit(nil)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct TaskListDetails: View {
    let quickActionRecord: TaskRecord?
    let badgeTitle: String?

    var isEmpty: Bool { quickActionRecord?.link == nil && badgeTitle == nil }

    var body: some View {
        if !isEmpty {
            HStack(spacing: 8) {
                if let record = quickActionRecord {
                    if let url = record.link { TaskLinkButton(url: url) }
                }
                if let badgeTitle {
                    ListBadge(title: badgeTitle)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

private struct TaskLinkButton: View {
    let url: URL

    var body: some View {
        Link(destination: url) {
            Label("Open Link", systemImage: "arrow.up.right.square")
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .accessibilityHint(url.host() ?? url.absoluteString)
    }
}

private struct TaskBadges: View {
    private var dateBadge = DateBadgePreferences()
    let record: TaskRecord
    var body: some View {
        HStack(spacing: 5) {
            if record.isUrgent {
                Image(systemName: "star.fill")
                    .foregroundStyle(record.completedAt == nil ? Color.orange : .secondary)
                    .accessibilityLabel("Urgent")
            }
            if record.repeatRule != RepeatRule.never.rawValue {
                Image(systemName: "repeat").accessibilityLabel("Repeating")
            }
            if record.notes != nil {
                Image(systemName: "note.text").accessibilityLabel("Has notes")
            }
            if dateBadge.isVisible, let day = record.dueDay {
                TaskDateBadge(day: day)
            }
        }
        .foregroundStyle(.secondary)
    }
}

private struct DueTimeLabel: View {
    let record: TaskRecord

    var body: some View {
        if let minute = record.dueMinute, let day = record.dueDay,
           let date = try? TaskRecord.dayFormat.parseStrategy.parse(day),
           let due = TaskTime.date(on: date, minute: minute) {
            HStack(spacing: 4) {
                Image(systemName: "clock")
                Text(due, style: .time)
                if record.reminderMinutes != nil && record.completedAt == nil && record.deletedAt == nil {
                    Image(systemName: "bell.fill").accessibilityLabel("Reminder")
                }
            }
            .font(.caption)
            .foregroundStyle(record.completedAt == nil && due < .now ? Color.red : .secondary)
        }
    }
}
