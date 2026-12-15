import SwiftUI
import SwiftData

struct TaskListView: View {
    let list: TaskList
    let filter: TaskFilter
    let lists: [TaskListRecord]
    let onEdit: (TaskRecord) -> Void
    let showToast: (String) -> Void
    let onNewTask: (UUID?) -> Void
    let sortScheduled: Bool
    let sortCompleted: Bool
    @Binding var pendingRemoval: [PersistentIdentifier: Date]
    @Environment(\.modelContext) private var context
    @AppStorage("todayHideOlderCompletedSubtasks") private var hideOlderCompletedSubtasks = false

    var body: some View {
        let sections = list == .today ? filter.todaySections(includePending: true) : nil
        let records = sections?.ordered ?? filter.items(list, includePending: true)
        return List {
            if let sections {
                let overdue = sections.overdue
                let dueToday = sections.today
                if sections.todayFirst {
                    daySection("Today", dueToday)
                    daySection("Overdue", overdue)
                } else {
                    daySection("Overdue", overdue)
                    daySection("Today", dueToday)
                }
            } else if let customList = list.list {
                let tasksByTag = Dictionary(grouping: records, by: \.tagID)
                Section {
                    rows(tasksByTag[nil] ?? [])
                    Button("New Task") { onNewTask(nil) }
                        .tint(.blue)
                } header: {
                    Text("Untagged")
                }
                ForEach(customList.tags) { tag in
                    Section(tag.name) {
                        rows(tasksByTag[tag.id] ?? [])
                        Button("New Task") { onNewTask(tag.id) }
                            .tint(.blue)
                    }
                }
            } else if list == .scheduled && sortScheduled {
                scheduledSections(records, today: filter.now)
            } else if list == .completed && sortCompleted {
                rows(records.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) })
            } else {
                rows(records)
            }
        }
        .environment(\.hidesOlderCompletedSubtasks, list == .today && hideOlderCompletedSubtasks)
        .environment(\.showsTaskListBadge, list.list == nil)
        .overlay {
            if records.isEmpty && list.list == nil {
                if list == .noDate {
                    ContentUnavailableView("No Undated Tasks", systemImage: list.symbol,
                                           description: Text("Choose New Task and leave Set Date off to add a task without a due date."))
                } else if list == .today {
                    ContentUnavailableView("No Tasks for Today", systemImage: list.symbol,
                                           description: Text("Tasks due today and overdue tasks appear here. Choose New Task to add one for today."))
                } else if list.canCreateTask {
                    ContentUnavailableView("No Tasks", systemImage: list.symbol,
                                           description: Text("Select New Task to create a task."))
                } else if list == .completed {
                    ContentUnavailableView("No Completed Tasks", systemImage: list.symbol,
                                           description: Text("Tasks you complete appear here."))
                } else {
                    ContentUnavailableView("No Recently Deleted Tasks", systemImage: list.symbol,
                                           description: Text("Tasks you delete appear here before permanent deletion."))
                }
            }
        }
    }

    @ViewBuilder
    private func scheduledSections(_ records: [TaskRecord], today: Date) -> some View {
        let calendar = Calendar.autoupdatingCurrent
        let start = calendar.startOfDay(for: today)
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: start),
           let week = calendar.dateInterval(of: .weekOfYear, for: start),
           let followingWeek = calendar.dateInterval(of: .weekOfYear, for: week.end) {
            let todayKey = start.formatted(TaskRecord.dayFormat)
            let tomorrowKey = tomorrow.formatted(TaskRecord.dayFormat)
            let nextWeekKey = week.end.formatted(TaskRecord.dayFormat)
            let laterKey = followingWeek.end.formatted(TaskRecord.dayFormat)
            let sorted = records.sorted { ($0.dueDay ?? "") < ($1.dueDay ?? "") }
            let buckets = Dictionary(grouping: sorted) { task in
                let day = task.dueDay ?? ""
                if day < todayKey { return "Overdue" }
                if day == todayKey { return "Today" }
                if day == tomorrowKey { return "Tomorrow" }
                if day < nextWeekKey { return "This Week" }
                if day < laterKey { return "Next Week" }
                return "Later"
            }
            let upcoming = ["Tomorrow", "This Week", "Next Week", "Later"].filter { buckets[$0] != nil }
            daySection("Overdue", buckets["Overdue"] ?? [])
            daySection("Today", buckets["Today"] ?? [])
            if (buckets["Overdue"] != nil || buckets["Today"] != nil) && !upcoming.isEmpty {
                dateSectionDivider
            }
            ForEach(upcoming, id: \.self) { title in
                daySection(title, buckets[title] ?? [])
            }
        }
    }

    private var dateSectionDivider: some View {
        Section {
            Circle()
                .frame(width: 18, height: 18)
                .foregroundStyle(.quaternary)
                .frame(maxWidth: .infinity, alignment: .center)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .accessibilityHidden(true)
        }
        .listSectionMargins(.vertical, 0)
    }

    @ViewBuilder
    private func daySection(_ title: String, _ records: [TaskRecord]) -> some View {
        if !records.isEmpty { Section(title) { rows(records) } }
    }

    private func rows(_ records: [TaskRecord]) -> some View {
        ForEach(records) { record in
            TaskRow(record: record, lists: lists, onEdit: onEdit, showToast: showToast, toggle: { child in
                try toggleCompletion(record, child: child)
            })
        }
    }

    private func toggleCompletion(_ record: TaskRecord, child: UUID?) throws {
        let id = record.persistentModelID
        let previous = record.completedAt
        do {
            if let child {
                var edited = record.displayedSubtasks
                guard let index = edited.firstIndex(where: { $0.id == child }) else { return }
                edited[index].isComplete.toggle()
                record.subtasks = edited
                try record.syncSubtaskCompletion(in: context)
            } else {
                guard record.subtasks.isEmpty else { return }
                try record.setCompleted(previous == nil, in: context)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
        UISelectionFeedbackGenerator().selectionChanged()
        let completion = record.completedAt
        guard previous != completion else { return }
        pendingRemoval[id] = completion
        guard let completion else { return }
        Task { @MainActor in
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            guard pendingRemoval[id] == completion else { return }
            pendingRemoval[id] = nil
        }
    }
}

struct NewTaskTagButton: View {
    @Environment(\.modelContext) private var context
    let list: TaskListRecord
    @State private var creating = false
    @State private var sessionID = UUID()

    var body: some View {
        Button("New Tag") {
            sessionID = UUID()
            creating = true
        }
            .sheet(isPresented: $creating) {
                TaskTagEditor(tags: list.tags) { tag in
                    list.tags.append(tag)
                    do { try context.save() }
                    catch { context.rollback(); throw error }
                }
                .id(sessionID)
            }
    }
}
