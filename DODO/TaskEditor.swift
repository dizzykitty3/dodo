import SwiftData
import SwiftUI

struct TaskEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let task: TaskRecord?
    @Query(sort: TaskListRecord.displayOrder) private var lists: [TaskListRecord]
    let presetList: TaskListRecord?
    let presetTagID: UUID?
    @State private var list: TaskListRecord?
    @State private var tagID: UUID?
    let presetToday: Bool
    let presetUrgent: Bool
    @State private var initialDate: Date
    @State private var initialHasDate: Bool
    let onDelete: () -> Void
    let onCreate: () -> Void
    let onClose: (() -> Void)?

    @State private var linkText: String
    @State private var detailsExpanded: Bool
    @State private var titleFocusRequest = 0
    @State private var titleBlurRequest = 0
    @State private var title: String
    @State private var hasDate: Bool
    @State private var date: Date
    @State private var rule: RepeatRule
    @State private var intervalUnit: RepeatIntervalUnit?
    @State private var intervalText: String
    @State private var selectedWeekdays: Set<Int>
    @State private var urgent: Bool
    @State private var subtasks: [Subtask]
    private enum Field: Hashable { case subtask(UUID) }
    @FocusState private var focusedField: Field?
    @State private var didSave = false
    @State private var confirmingDelete = false
    @State private var errorMessage: String?

    init(task: TaskRecord? = nil, presetToday: Bool = false, presetUrgent: Bool = false, presetList: TaskListRecord? = nil, presetTagID: UUID? = nil, onDelete: @escaping () -> Void = {}, onCreate: @escaping () -> Void = {}, onClose: (() -> Void)? = nil) {
        self.presetTagID = presetTagID
        _tagID = State(initialValue: task?.tagID ?? presetTagID)
        self.presetList = presetList
        _list = State(initialValue: task?.list ?? presetList)
        self.presetToday = presetToday
        self.presetUrgent = presetUrgent
        self.onDelete = onDelete
        self.onCreate = onCreate
        self.onClose = onClose
        self.task = task
        _detailsExpanded = State(initialValue: task != nil)
        let date = task?.dueDay.flatMap { try? TaskRecord.dayFormat.parseStrategy.parse($0) } ?? .now
        let rule = RepeatRule(rawValue: task?.repeatRule ?? "") ?? .never
        _linkText = State(initialValue: task?.link?.absoluteString ?? "")
        _title = State(initialValue: Self.singleLine(task?.title ?? ""))
        _initialDate = State(initialValue: date)
        _date = State(initialValue: date)
        let startsWithDate = task.map { $0.dueDay != nil }
            ?? (presetToday || UserDefaults.standard.bool(forKey: "newTasksDueToday"))
        _hasDate = State(initialValue: startsWithDate)
        _initialHasDate = State(initialValue: startsWithDate)
        _rule = State(initialValue: rule)
        _intervalUnit = State(initialValue: task?.repeatIntervalUnit.flatMap(RepeatIntervalUnit.init(rawValue:)))
        _intervalText = State(initialValue: String(task?.repeatInterval ?? 1))
        _selectedWeekdays = State(initialValue: Set(task?.repeatWeekdays ?? []))
        _urgent = State(initialValue: task?.isUrgent ?? presetUrgent)
        _subtasks = State(initialValue: task?.displayedSubtasks ?? [])
    }

    var body: some View {
        Form {
            Section("Task") {
                TaskTitleInput(text: $title, focusOnAppearance: task == nil, blurRequest: titleBlurRequest, focusRequest: titleFocusRequest, submit: save)
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { titleFocusRequest += 1 })
                    .overlay(alignment: .topLeading) {
                        if title.isEmpty { Text("Title").foregroundStyle(.tertiary).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                if detailsExpanded {
                    TextField("Link", text: $linkText, prompt: Text("Website link (optional)"))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if invalidLink {
                        Text("Enter a web address, such as https://example.com.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    if !lists.isEmpty {
                        Picker("List", selection: $list) {
                            Text("None").tag(nil as TaskListRecord?)
                            ForEach(lists) { Text($0.name).tag(Optional($0)) }
                        }
                    }
                    if let list {
                        Picker("Tag", selection: $tagID) {
                            Text("None").tag(nil as UUID?)
                            ForEach(list.tags) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                    Toggle("Urgent", isOn: $urgent)
                }
            }
            if !detailsExpanded {
                Button("Show More") {
                    titleBlurRequest += 1
                    detailsExpanded = true
                }
                .tint(.blue)
            }
            if detailsExpanded {
                Section("Schedule") {
                    Toggle("Set date", isOn: $hasDate)
                    if hasDate { DatePicker("Date", selection: $date, displayedComponents: .date) }
                    Picker("Repeat", selection: $rule) {
                        ForEach(RepeatRule.allCases, id: \.self) { Text($0.rawValue) }
                    }
                    if rule == .custom {
                        Picker("Repeat By", selection: $intervalUnit) {
                            Text("Days of the Week").tag(nil as RepeatIntervalUnit?)
                            ForEach(RepeatIntervalUnit.allCases, id: \.self) { unit in
                                Text(unit.rawValue).tag(Optional(unit))
                            }
                        }
                        if let intervalUnit {
                            TextField("Interval", text: $intervalText, prompt: Text("1"))
                                .keyboardType(.numberPad)
                                .accessibilityLabel(Text("Interval in \(intervalUnit.rawValue.lowercased())"))
                            if interval == nil {
                                Text("Enter a positive whole number.").foregroundStyle(.secondary)
                            }
                        } else {
                            CustomRepeatPicker(selection: $selectedWeekdays)
                        }
                    }
                }
                Section {
                    ForEach($subtasks) { $subtask in
                        HStack {
                            Button {
                                titleBlurRequest += 1
                            subtask.isComplete.toggle()
                            } label: {
                                Image(systemName: subtask.isComplete ? "checkmark.circle.fill" : "circle")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(subtask.isComplete ? "Mark incomplete" : "Mark complete")
                            TextField("Subtask title", text: $subtask.title)
                                .focused($focusedField, equals: .subtask(subtask.id))
                                .submitLabel(.next)
                                .onSubmit {
                                    guard !subtask.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                          let index = subtasks.firstIndex(where: { $0.id == subtask.id }) else { return }
                                    insertSubtask(at: index + 1)
                                }
                        }
                    }
                    .onMove { subtasks.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { subtasks.remove(atOffsets: $0) }
                    Button("Add subtask") {
                        insertSubtask(at: subtasks.endIndex)
                    }
                    .tint(.blue)
                } header: {
                    Text("Subtasks")
                } footer: {
                    Text("Drag to reorder or swipe to delete. Completing all subtasks automatically completes the parent task.")
                }
                if task != nil {
                    Button("Delete task", role: .destructive) {
                        titleBlurRequest += 1
                        confirmingDelete = true
                    }
                        .foregroundStyle(.red)
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: list) { titleBlurRequest += 1; tagID = nil }
        .onChange(of: tagID) { titleBlurRequest += 1 }
        .onChange(of: urgent) { titleBlurRequest += 1 }
        .onChange(of: hasDate) {
            titleBlurRequest += 1
            // Discard the previous selection and use today when dates are enabled again.
            date = .now
        }
        .onChange(of: date) { titleBlurRequest += 1 }
        .onChange(of: rule) { titleBlurRequest += 1 }
        .onChange(of: intervalUnit) { titleBlurRequest += 1 }
        .onChange(of: selectedWeekdays) { titleBlurRequest += 1 }
        .navigationTitle(task == nil ? "New Task" : "Edit Task")
        .confirmUnsavedChanges(hasChanges, closeTitle: "Close", onClose: onClose)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(!canSave)
            }
        }
        .confirmationDialog("Delete this task and its subtasks?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete task", role: .destructive) {
                guard let task else { return }
                task.deletedAt = .now
                commit(afterSave: onDelete)
            }
        }
        .alert("Couldn’t save changes", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK") { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    private var hasChanges: Bool {
        let originalRule = RepeatRule(rawValue: task?.repeatRule ?? "") ?? .never
        return title != Self.singleLine(task?.title ?? "") || linkText != (task?.link?.absoluteString ?? "")
            || list != (task?.list ?? presetList) || tagID != (task?.tagID ?? presetTagID)
            || urgent != (task?.isUrgent ?? presetUrgent) || rule != originalRule
            || hasDate != initialHasDate
            || (hasDate && !Calendar.current.isDate(date, inSameDayAs: initialDate))
            || (rule == .custom && customRepeatChanged)
            || subtasks != (task?.displayedSubtasks ?? [])
    }

    private var interval: Int? {
        guard let value = Int(intervalText.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0 else { return nil }
        return value
    }

    private var customRepeatChanged: Bool {
        if intervalUnit?.rawValue != task?.repeatIntervalUnit { return true }
        if intervalUnit != nil { return interval != task?.repeatInterval }
        return selectedWeekdays != Set(task?.repeatWeekdays ?? [])
    }

    private func insertSubtask(at index: Int) {
        titleBlurRequest += 1
        let next = Subtask()
        subtasks.insert(next, at: index)
        focusedField = .subtask(next.id)
    }

    private static func singleLine(_ text: String) -> String {
        text.components(separatedBy: .newlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private var cleanTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var trimmedLink: String { linkText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var webURL: URL? {
        guard !trimmedLink.isEmpty else { return nil }
        let candidate = URLComponents(string: trimmedLink)?.scheme == nil ? "https://" + trimmedLink : trimmedLink
        guard let url = URL(string: candidate),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host(percentEncoded: false), !host.isEmpty,
              host.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        return url
    }
    private var invalidLink: Bool { !trimmedLink.isEmpty && webURL == nil }

    private var canSave: Bool {
        !cleanTitle.isEmpty && !invalidLink && (rule != .custom || (intervalUnit == nil ? !selectedWeekdays.isEmpty : interval != nil))
    }

    private func save() {
        guard canSave, !didSave else { return }
        let record = task ?? TaskRecord(title: cleanTitle)
        let preserveAnchor = task != nil && record.repeatRule == rule.rawValue && hasDate
            && Calendar.current.isDate(date, inSameDayAs: initialDate)
        if task == nil { context.insert(record) }
        record.link = webURL
        record.title = cleanTitle
        record.dueDay = hasDate ? date.formatted(TaskRecord.dayFormat) : nil
        record.repeatRule = rule.rawValue
        record.repeatIntervalUnit = rule == .custom ? intervalUnit?.rawValue : nil
        record.repeatInterval = record.repeatIntervalUnit == nil ? nil : interval
        record.repeatWeekdays = rule == .custom && intervalUnit == nil ? selectedWeekdays.sorted() : []
        if rule == .monthly || rule == .yearly || (rule == .custom && (intervalUnit == .months || intervalUnit == .years)) {
            // Preserve a month-end anchor on title-only edits, but changing the date resets it.
            record.repeatDay = preserveAnchor
                ? CompletedTaskCleanup.recurrenceDay(for: record, scheduled: date)
                : (hasDate ? Calendar(identifier: .gregorian).component(.day, from: date) : nil)
        } else {
            record.repeatDay = nil
        }
        record.list = list
        record.tagID = list?.tags.first { $0.id == tagID }?.id
        record.isUrgent = urgent
        record.subtasks = subtasks.compactMap {
            var subtask = $0
            subtask.title = subtask.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return subtask.title.isEmpty ? nil : subtask
        }
        do {
            try record.syncSubtaskCompletion(in: context)
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
            return
        }
        commit { if task == nil { onCreate() } }
    }

    private func commit(afterSave: () -> Void) {
        do {
            try context.save()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            afterSave()
            if let onClose { onClose() } else { dismiss() }
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
        }
    }
}
