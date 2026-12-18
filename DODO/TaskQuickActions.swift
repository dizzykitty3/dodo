import SwiftUI
import SwiftData

struct TaskQuickActions: ViewModifier {
    @Environment(\.modelContext) private var context
    let record: TaskRecord
    let lists: [TaskListRecord]
    let onDuplicate: () -> Void
    @State private var removingDate = false
    @State private var pickingDate = false
    @State private var duplicating = false
    @State private var errorMessage: String?

    func body(content: Content) -> some View {
        if record.completedAt == nil && record.deletedAt == nil {
            content
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    dateShortcuts
                }
                .contextMenu {
                    Section {
                        dateShortcuts
                        Button("Next Week", systemImage: "calendar") { schedule(inDays: 7) }
                        Button("Pick Date", systemImage: "calendar.badge.clock") { pickingDate = true }
                        Button("Remove Date", systemImage: "calendar.badge.minus") {
                            removingDate = true
                        }
                        .disabled(record.dueDay == nil)
                    }
                    Section {
                        Button(record.isUrgent ? "Unmark as Urgent" : "Mark as Urgent",
                               systemImage: record.isUrgent ? "star.slash" : "star") {
                            update { record.isUrgent.toggle() }
                        }
                        Menu("Move to List", systemImage: "folder") {
                            if record.list != nil {
                                Button("No List", systemImage: "tray") { update { record.move(to: nil) } }
                            }
                            ForEach(lists) { list in
                                Button(list.name, systemImage: list.cardIcon.rawValue) {
                                    update { record.move(to: list) }
                                }
                                .disabled(record.list == list)
                            }
                        }
                        .disabled(lists.isEmpty && record.list == nil)
                        Button("Duplicate", systemImage: "plus.square.on.square") { duplicating = true }
                    }
                }
                .confirmationDialog("Remove the due date?", isPresented: $removingDate, titleVisibility: .visible) {
                    Button("Remove Date", role: .destructive) { update { record.setDueDate(nil) } }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    if record.dueMinute != nil { Text("This also removes the due time and any reminder.") }
                }
                .sheet(isPresented: $pickingDate) {
                    QuickDatePicker(day: record.dueDay) { date in
                        update { record.setDueDate(date) }
                    }
                    .confirmSheetDismissal()
                }
                .sheet(isPresented: $duplicating) {
                    NavigationStack {
                        TaskEditor(task: record, duplicate: true, onCreate: onDuplicate)
                    }
                    .confirmSheetDismissal()
                }
                .alert("Couldn’t update task", isPresented: Binding(
                    get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
                )) { Button("OK") {} } message: { Text(errorMessage ?? "") }
        } else {
            content
        }
    }

    @ViewBuilder private var dateShortcuts: some View {
        Button("Today", systemImage: "sun.max") { schedule(inDays: 0) }
            .tint(.blue)
        Button("Tomorrow", systemImage: "sunrise") { schedule(inDays: 1) }
            .tint(.indigo)
    }

    private func schedule(inDays days: Int) {
        guard let date = Calendar.current.date(byAdding: .day, value: days, to: Date.now) else { return }
        update { record.setDueDate(date) }
    }

    private func update(_ change: () -> Void) {
        guard record.completedAt == nil, record.deletedAt == nil else { return }
        change()
        do {
            try context.save()
            UISelectionFeedbackGenerator().selectionChanged()
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
        }
    }
}

private struct QuickDatePicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    private let initialDate: Date
    let save: (Date) -> Void

    init(day: String?, save: @escaping (Date) -> Void) {
        let start = day.flatMap { try? TaskRecord.dayFormat.parseStrategy.parse($0) } ?? .now
        initialDate = start
        _date = State(initialValue: start)
        self.save = save
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Date", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .padding(.horizontal)
            }
            .navigationTitle("Pick Date")
            .navigationBarTitleDisplayMode(.inline)
            .confirmUnsavedChanges(!Calendar.current.isDate(date, inSameDayAs: initialDate))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        dismiss()
                        save(date)
                    }
                }
            }
        }
    }
}
