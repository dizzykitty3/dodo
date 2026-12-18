import SwiftUI
import SwiftData

struct TaskListView: View {
    let list: TaskList
    let filter: TaskFilter
    let lists: [TaskListRecord]
    let onEdit: (TaskRecord) -> Void
    let showToast: (String) -> Void
    let onNewTask: (UUID?) -> Void
    @Binding var pendingRemoval: [PersistentIdentifier: Date]
    @Environment(\.modelContext) private var context
    @AppStorage("todayHideOlderCompletedSubtasks") private var hideOlderCompletedSubtasks = false

    @State private var selection: TaskSection.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let today = list == .today ? filter.todaySections(includePending: true) : nil
        let records = today?.ordered ?? filter.items(list, includePending: true)
        let sections = groups(records, today: today)
        let ids = sections.map(\.id)
        let active = selection.flatMap { ids.count > 1 && ids.contains($0) ? $0 : nil }
        let visible = sections.filter { active == nil || $0.id == active }
        return List {
            if !sections.isEmpty {
                ForEach(visible) { section in
                    if section.divider && active == nil { dateSectionDivider }
                    Section(section.title) {
                        rows(section.records)
                        if case .tag(let id) = section.id {
                            Button("New Task") { onNewTask(id) }
                                .tint(.blue)
                        }
                    }
                }
            } else if list == .completed {
                rows(records.sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) })
            } else {
                rows(records)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: active)
        .safeAreaInset(edge: .top, spacing: 0) {
            if sections.count > 1 {
                TaskSectionBar(sections: sections, selection: $selection)
            }
        }
        .onChange(of: ids) { _, _ in
            if active == nil { selection = nil }
        }
        .environment(\.hidesOlderCompletedSubtasks, hideOlderCompletedSubtasks)
        .environment(\.showsTaskListBadge, list.list == nil)
        .overlay {
            if records.isEmpty, let state = list.emptyState {
                ContentUnavailableView(state.title, systemImage: list.symbol, description: Text(state.description))
            }
        }
    }

    private func groups(_ records: [TaskRecord], today: TodayRules.Sections<TaskRecord>?) -> [TaskSection] {
        if let today { return TaskSection.today(today) }
        if let custom = list.list { return TaskSection.custom(custom, records: records) }
        if list == .scheduled { return TaskSection.scheduled(records, today: filter.now) }
        return []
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
