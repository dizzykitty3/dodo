import SwiftData
import SwiftUI

struct RepeatSelection {
    static let options: [RepeatRule] = [.never, .daily, .weekly, .monthly, .yearly, .custom]

    let rule: RepeatRule
    var unit: RepeatIntervalUnit?
    var interval: Int?
    var weekdays: Set<Int> = []

    init(task: TaskRecord?) {
        let stored = RepeatRule(rawValue: task?.repeatRule ?? "") ?? .never
        switch stored {
        case .weekdays:
            rule = .custom
            weekdays = Set(2...6)
        case .weekends:
            rule = .custom
            weekdays = [1, 7]
        case .biweekly:
            rule = .custom
            unit = .weeks
            interval = 2
        default:
            rule = stored
            unit = task?.repeatIntervalUnit.flatMap(RepeatIntervalUnit.init(rawValue:))
            interval = task?.repeatInterval
            weekdays = Set(task?.repeatWeekdays ?? [])
        }
    }
}

struct TaskEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let task: TaskRecord?
    @Query(sort: TaskListRecord.displayOrder) private var lists: [TaskListRecord]
    let presetList: TaskListRecord?
    let presetTagID: UUID?
    @State private var list: TaskListRecord?
    @State private var tagID: UUID?
    let presetUrgent: Bool
    @State private var initialDate: Date
    @State private var initialHasDate: Bool
    let onDelete: () -> Void
    let onCreate: () -> Void
    let onAddAnother: ((TaskListRecord?, UUID?) -> Void)?
    let onClose: (() -> Void)?

    @State private var notes: String
    @State private var linkText: String
    @State private var detailsExpanded: Bool
    @State private var titleFocusRequest = 0
    @State private var titleBlurRequest = 0
    @State private var title: String
    @State private var hasDate: Bool
    @State private var timing: TaskTimeDraft
    @State private var date: Date
    private let initialRepeat: RepeatSelection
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
    @State private var confirmingRemoval = false
    @State private var removalPrompt = ""
    @State private var errorMessage: String?

    init(task: TaskRecord? = nil, duplicate: Bool = false, presetToday: Bool? = nil,
         presetUrgent: Bool = false, presetList: TaskListRecord? = nil, presetTagID: UUID? = nil,
         onDelete: @escaping () -> Void = {}, onCreate: @escaping () -> Void = {},
         onAddAnother: ((TaskListRecord?, UUID?) -> Void)? = nil, onClose: (() -> Void)? = nil) {
        self.onAddAnother = onAddAnother
        self.presetTagID = presetTagID
        _tagID = State(initialValue: task?.tagID ?? presetTagID)
        self.presetList = presetList
        _list = State(initialValue: task?.list ?? presetList)
        self.presetUrgent = presetUrgent
        self.onDelete = onDelete
        self.onCreate = onCreate
        self.onClose = onClose
        self.task = duplicate ? nil : task
        _detailsExpanded = State(initialValue: task != nil)
        let date = task?.dueDay.flatMap { try? TaskRecord.dayFormat.parseStrategy.parse($0) } ?? .now
        initialRepeat = RepeatSelection(task: task)
        _notes = State(initialValue: task?.notes ?? "")
        _linkText = State(initialValue: task?.link?.absoluteString ?? "")
        _title = State(initialValue: Self.singleLine(task?.title ?? ""))
        _initialDate = State(initialValue: date)
        _date = State(initialValue: date)
        let startsWithDate = task.map { $0.dueDay != nil }
            ?? (presetToday ?? UserDefaults.standard.bool(forKey: "newTasksDueToday"))
        _hasDate = State(initialValue: startsWithDate)
        _timing = State(initialValue: TaskTimeDraft(task: task))
        _initialHasDate = State(initialValue: startsWithDate)
        _rule = State(initialValue: initialRepeat.rule)
        _intervalUnit = State(initialValue: initialRepeat.unit)
        _intervalText = State(initialValue: String(initialRepeat.interval ?? 1))
        _selectedWeekdays = State(initialValue: initialRepeat.weekdays)
        _urgent = State(initialValue: task?.isUrgent ?? presetUrgent)
        let children = task?.displayedSubtasks ?? []
        _subtasks = State(initialValue: duplicate ? children.map { Subtask(title: $0.title) } : children)
    }

    var body: some View {
        Form {
            Section("Task") {
                TaskTitleInput(text: $title, focusOnAppearance: task == nil, blurRequest: titleBlurRequest, focusRequest: titleFocusRequest, submit: { save() })
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture().onEnded { titleFocusRequest += 1 })
                    .overlay(alignment: .topLeading) {
                        if title.isEmpty { Text("Title").foregroundStyle(.tertiary).allowsHitTesting(false).accessibilityHidden(true) }
                    }
                if detailsExpanded {
                    TextField("Notes", text: $notes, axis: .vertical)
                        .lineLimit(1...8)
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
            if onAddAnother != nil && !cleanTitle.isEmpty {
                Button("Save & Add Another", systemImage: "plus.circle") {
                    save(addAnother: true)
                }
                .disabled(!canSave)
            }
            if !detailsExpanded {
                Button("Show More") {
                    titleBlurRequest += 1
                    detailsExpanded = true
                }
                .tint(.blue)
            }
            if detailsExpanded {
                Section("Date & Repeat") {
                    Toggle("Set date", isOn: $hasDate)
                    if hasDate {
                        DatePicker("Date", selection: $date, displayedComponents: .date)
                    }
                    Picker("Repeat", selection: $rule) {
                        ForEach(RepeatSelection.options, id: \.self) { Text($0.rawValue) }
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
                if hasDate {
                    Section("Time") {
                        TaskTimeFields(draft: $timing, date: date)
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
        .confirmationDialog(removalPrompt, isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("Remove and Save", role: .destructive) { save(confirmRemoval: true) }
            Button("Cancel", role: .cancel) {}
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
        return title != Self.singleLine(task?.title ?? "") || linkText != (task?.link?.absoluteString ?? "")
            || notes != (task?.notes ?? "")
            || list != (task?.list ?? presetList) || tagID != (task?.tagID ?? presetTagID)
            || urgent != (task?.isUrgent ?? presetUrgent) || repeatChanged
            || hasDate != initialHasDate
            || (hasDate && timing.differs(from: task))
            || (hasDate && !Calendar.current.isDate(date, inSameDayAs: initialDate))
            || subtasks != (task?.displayedSubtasks ?? [])
    }

    private var interval: Int? {
        guard let value = Int(intervalText.trimmingCharacters(in: .whitespacesAndNewlines)), value > 0 else { return nil }
        return value
    }

    private var repeatChanged: Bool {
        if rule != initialRepeat.rule { return true }
        guard rule == .custom else { return false }
        if intervalUnit != initialRepeat.unit { return true }
        if intervalUnit != nil { return interval != initialRepeat.interval }
        return selectedWeekdays != initialRepeat.weekdays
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
        !cleanTitle.isEmpty && !invalidLink && (!hasDate || timing.isValid) && (rule != .custom || (intervalUnit == nil ? !selectedWeekdays.isEmpty : interval != nil))
    }

    private func save(addAnother: Bool = false, confirmRemoval: Bool = false) {
        guard canSave, !didSave else { return }
        let notesEmpty = notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let task, !confirmRemoval {
            var removed: [String] = []
            if task.notes != nil && notesEmpty { removed.append("notes") }
            if task.dueDay != nil && !hasDate { removed.append("due date") }
            if task.dueMinute != nil && (!hasDate || !timing.hasTime) { removed.append("due time") }
            if task.reminderMinutes != nil && (!hasDate || timing.lead == nil) { removed.append("reminder") }
            if !removed.isEmpty {
                removalPrompt = "Remove the " + removed.formatted(.list(type: .and)) + " from this task?"
                confirmingRemoval = true
                return
            }
        }
        let record = task ?? TaskRecord(title: cleanTitle)
        let preserveAnchor = task != nil && record.repeatRule == rule.rawValue
            && hasDate && initialHasDate
            && Calendar.current.isDate(date, inSameDayAs: initialDate)
        if task == nil { context.insert(record) }
        record.notes = notesEmpty ? nil : notes
        record.link = webURL
        record.title = cleanTitle
        // Keep legacy presets intact when only unrelated task fields changed.
        if task == nil || repeatChanged {
            record.repeatRule = rule.rawValue
            record.repeatIntervalUnit = rule == .custom ? intervalUnit?.rawValue : nil
            record.repeatInterval = record.repeatIntervalUnit == nil ? nil : interval
            record.repeatWeekdays = rule == .custom && intervalUnit == nil ? selectedWeekdays.sorted() : []
        }
        record.setDueDate(hasDate ? date : nil, preserveAnchor: preserveAnchor)
        if hasDate {
            record.dueMinute = timing.minute
            record.reminderMinutes = timing.lead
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
        commit(closeAfterSave: !addAnother) {
            if task == nil { onCreate() }
            if addAnother { onAddAnother?(record.list, record.tagID) }
        }
    }

    private func commit(closeAfterSave: Bool = true, afterSave: () -> Void) {
        do {
            try context.save()
            didSave = true
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            afterSave()
            guard closeAfterSave else { return }
            if let onClose { onClose() } else { dismiss() }
        } catch {
            context.rollback()
            errorMessage = error.localizedDescription
        }
    }
}
