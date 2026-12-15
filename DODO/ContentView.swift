import SwiftUI
import SwiftData
import WidgetKit

enum TaskList: Hashable, Identifiable {
    case today, urgent, completed, scheduled, noDate, all, inProgress, deleted, custom(TaskListRecord)

    static let builtIns: [TaskList] = [.urgent, .today, .scheduled, .noDate, .all, .inProgress, .completed, .deleted]

    var title: String {
        switch self {
        case .today: "Today"
        case .urgent: "Urgent"
        case .completed: "Completed"
        case .scheduled: "Scheduled"
        case .noDate: "No Date"
        case .all: "All Tasks"
        case .inProgress: "In Progress"
        case .deleted: "Recently Deleted"
        case .custom(let list): list.name
        }
    }
    var list: TaskListRecord? {
        if case .custom(let list) = self { return list }
        return nil
    }
    var hasPreview: Bool { self == .today || self == .urgent }
    var isCompact: Bool { self == .all || self == .inProgress || self == .completed || self == .deleted }

    var id: Self { self }
    var color: Color {
        switch self {
        case .deleted: Color.gray
        case .custom(let list): list.cardColor.color
        case .inProgress: Color(red: 0.30, green: 0.49, blue: 0.48)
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
        case .inProgress: "circle.lefthalf.filled"
        case .today: "sun.max.fill"
        case .urgent: "star.fill"
        case .completed: "checkmark"
        case .scheduled: "calendar"
        case .noDate: "calendar.badge.minus"
        }
    }
}

private enum Panel: Identifiable, Hashable {
    case search(TaskList), newList, editList(TaskListRecord)

    var isSearch: Bool {
        if case .search = self { return true }
        return false
    }
    var id: Self { self }
}

struct ContentView: View {
    private var listBadge = ListBadgePreferences()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("hideYearProgress") private var hideYearProgress = false
    @AppStorage("completedCleanupInterval") private var cleanupInterval = CleanupInterval.never
    @AppStorage("trashRetention") private var trashRetention = TrashRetention.sevenDays
    @Query private var archives: [CompletionArchive]

    private struct CleanupSchedule: Equatable {
        let policy: CleanupPolicy
        let deadline: Date?
        let revision: Int
    }

    @AppStorage("todayHideOlderCompletedSubtasks") private var hideOlderCompletedSubtasks = false
    @AppStorage("todayHideOldOverdue") private var hideOldOverdue = false
    @AppStorage("todayOverdueDays") private var overdueDays = 30
    @AppStorage("todayBeforeOverdue") private var todayBeforeOverdue = false
    @State private var clockRevision = 0

    private var cleanupSchedule: CleanupSchedule {
        let policy = CleanupPolicy(clear: cleanupInterval, delete: trashRetention)
        let midnight = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))
        let deadlines = tasks.compactMap { policy.deadline(for: $0) }
            + tasks.compactMap { CompletedTaskCleanup.rolloverDeadline(for: $0) }
            + [midnight].compactMap { $0 }
        let deadline = scenePhase == .active ? deadlines.min() : nil
        return CleanupSchedule(policy: policy, deadline: deadline, revision: clockRevision)
    }

    @AppStorage("todayPreviewLimit") private var todayPreviewLimit = 5
    @Query(sort: \TaskRecord.createdAt, order: .reverse) private var tasks: [TaskRecord]
    @AppStorage("urgentPreviewLimit") private var urgentPreviewLimit = 5
    @Query(sort: TaskListRecord.displayOrder) private var lists: [TaskListRecord]
    @State private var storageError: String?
    @State private var panel: Panel?
    @State private var panelSessionID = UUID()
    @Environment(\.modelContext) private var context
    @AppStorage("sortScheduledByDate") private var sortScheduled = true
    @AppStorage("sortCompletedByDate") private var sortCompleted = true
    @State private var pendingRemoval: [PersistentIdentifier: Date] = [:]
    @State private var toastMessage = ""
    @State private var toastID: UUID?
    @State private var query = ""
    @State private var path: [TaskList] = []
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var mainPage = MainPage.tasks
    @State private var composeDraft: ComposeDraft?
    @State private var composeHasChanges = false
    @State private var pendingDestination: PageDestination?
    @State private var settingsPath = NavigationPath()
    @State private var editingTask: TaskRecord?
    @State private var searchEditingTask: TaskRecord?
    @State private var editSessionID = UUID()

    private var todayRules: TodayRules {
        TodayRules(overdueDays: hideOldOverdue ? overdueDays : nil,
                   todayFirst: todayBeforeOverdue)
    }

    private var todayWidgetData: TodayWidgetData {
        TodayWidgetData(tasks: tasks.compactMap { task in
            guard task.completedAt == nil, task.deletedAt == nil, task.dueDay != nil else { return nil }
            return TodayWidgetData.Task(title: task.title, dueDay: task.dueDay)
        }, rules: todayRules)
    }

    var body: some View {
        TabView(selection: tabSelection) {
            Tab("Tasks", systemImage: "checklist", value: MainPage.tasks) {
                NavigationStack(path: $path) {
                    homePage
                        .navigationTitle("DODO")
                        .navigationBarTitleDisplayMode(.large)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) { searchButton(from: .all) }
                        }
                        .navigationDestination(for: TaskList.self) { list in
                            taskRows(in: list)
                                .navigationTitle(list.title)
                                .toolbar(.visible, for: .navigationBar)
                                .toolbar(.visible, for: .tabBar)
                                .toolbar {
                                    if let customList = list.list {
                                        ToolbarItem(placement: .topBarTrailing) {
                                            NewTaskTagButton(list: customList)
                                        }
                                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                                        ToolbarItem(placement: .topBarTrailing) {
                                            Button("Edit List", systemImage: "pencil") { present(.editList(customList)) }
                                                .labelStyle(.iconOnly)
                                        }
                                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                                    } else if list == .completed || list == .deleted {
                                        ToolbarItem(placement: .topBarTrailing) {
                                            BulkTaskActions(permanently: list == .deleted) { message in
                                                pendingRemoval = [:]
                                                showToast(message)
                                            }
                                        }
                                        ToolbarSpacer(.fixed, placement: .topBarTrailing)
                                    }
                                    ToolbarItem(placement: .topBarTrailing) { searchButton(from: list) }
                                }
                        }
                }
                .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            Tab("Settings", systemImage: "gearshape", value: MainPage.settings) {
                NavigationStack(path: $settingsPath) {
                    settingsPage
                        .navigationBarTitleDisplayMode(.large)
                }
                .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
            Tab("New Task", systemImage: "square.and.pencil", value: MainPage.compose, role: composeTabRole) {
                NavigationStack {
                    if let draft = composeDraft {
                        TaskEditor(presetToday: draft.presetToday,
                                   presetUrgent: draft.source == .urgent,
                                   presetList: draft.list, presetTagID: draft.tagID,
                                   onCreate: { showToast("Task saved") },
                                   onAddAnother: { list, tagID in
                                       composeHasChanges = false
                                       composeDraft = ComposeDraft(source: draft.source, list: list, tagID: tagID,
                                                                   returnPage: draft.returnPage)
                                   },
                                   onClose: { selectPage(.tab(draft.returnPage)) })
                            .id(draft.id)
                    }
                }
                .onPreferenceChange(UnsavedChangesKey.self) { changed in
                    composeHasChanges = changed
                }
                .environment(\.horizontalSizeClass, horizontalSizeClass)
            }
        }
        .environment(\.horizontalSizeClass, .compact)
        .alert("Discard unsaved changes?", isPresented: Binding(
            get: { pendingDestination != nil },
            set: { if !$0 { pendingDestination = nil } }
        ), presenting: pendingDestination) { destination in
            Button("Discard Changes", role: .destructive) { selectPage(destination) }
            Button("Keep Editing", role: .cancel) {}
        }
        .onChange(of: todayWidgetData, initial: true) { _, snapshot in
            guard let defaults = UserDefaults(suiteName: TodayWidgetData.group),
                  let data = try? JSONEncoder().encode(snapshot),
                  data != defaults.data(forKey: TodayWidgetData.storageKey) else { return }
            defaults.set(data, forKey: TodayWidgetData.storageKey)
            WidgetCenter.shared.reloadTimelines(ofKind: TodayWidgetData.kind)
        }
        .onOpenURL { url in
            guard url == TodayWidgetData.url else { return }
            requestPage(.today)
        }
        .alert("Couldn’t save changes", isPresented: Binding(get: { storageError != nil }, set: { if !$0 { storageError = nil } })) {
            Button("OK") { storageError = nil }
        } message: { Text(storageError ?? "") }
        .task(id: cleanupSchedule) {
            let schedule = cleanupSchedule
            guard let deadline = schedule.deadline else { return }
            do {
                if deadline > .now { try await Task.sleep(for: .seconds(deadline.timeIntervalSinceNow)) }
                try Task.checkCancellation()
                try CompletedTaskCleanup.rollOver(tasks, now: .now, context: context)
                try CompletedTaskCleanup.apply(tasks, policy: schedule.policy, now: .now, context: context)
                clockRevision += 1
            } catch is CancellationError {
                return
            } catch {
                storageError = error.localizedDescription
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            clockRevision += 1
        }
        .overlay { toastPill }
        .task(id: toastID) {
            guard toastID != nil else { return }
            do { try await Task.sleep(for: .seconds(1.5)) } catch { return }
            toastID = nil
        }
        .sheet(item: $editingTask) { record in
            taskEditorSheet(record)
        }
        .sheet(item: $panel, onDismiss: { searchEditingTask = nil }) { selected in
            NavigationStack {
                Group {
                    switch selected {
                    case .search(let source):
                        searchResults(from: source)
                            .navigationTitle("Search")
                            .navigationBarTitleDisplayMode(.inline)
                            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search tasks")
                            .toolbar { sheetCloseButton }
                    case .newList:
                        CustomListEditor()
                    case .editList(let list):
                        CustomListEditor(list: list) { path = [] }
                    }
                }
                .sheet(item: $searchEditingTask) { record in
                    taskEditorSheet(record)
                }
            }
            .id(panelSessionID)
            .overlay { if selected.isSearch { toastPill } }
            .confirmSheetDismissal()
            .presentationDetents([.large])
        }
    }

    private enum MainPage: Hashable {
        case tasks, settings, compose
    }

    private var composeTabRole: TabRole {
        if #available(iOS 27.0, *) { return .prominent }
        return .search
    }

    private enum PageDestination {
        case tab(MainPage), today
    }

    private struct ComposeDraft {
        let id = UUID()
        let source: TaskList?
        let list: TaskListRecord?
        let tagID: UUID?
        let returnPage: MainPage

        var presetToday: Bool? {
            switch source {
            case .today: true
            case .noDate: false
            default: nil
            }
        }
    }

    private var tabSelection: Binding<MainPage> {
        Binding(get: { mainPage }, set: { page in
            guard page != mainPage else { return }
            if page == .compose {
                openComposer(from: mainPage == .tasks ? path.last : nil)
            } else {
                requestPage(.tab(page))
            }
            UISelectionFeedbackGenerator().selectionChanged()
        })
    }

    private func openComposer(from source: TaskList?, tagID: UUID? = nil) {
        composeDraft = ComposeDraft(source: source, list: source?.list, tagID: tagID, returnPage: mainPage)
        mainPage = .compose
    }

    private func requestPage(_ destination: PageDestination) {
        if mainPage == .compose && composeHasChanges {
            pendingDestination = destination
        } else {
            selectPage(destination)
        }
    }

    private func selectPage(_ destination: PageDestination) {
        composeDraft = nil
        composeHasChanges = false
        switch destination {
        case .tab(let page):
            mainPage = page
        case .today:
            mainPage = .tasks
            path = [.today]
        }
    }

    private var homePage: some View {
        ScrollView {
            VStack(spacing: 12) {
                if !hideYearProgress { YearProgressCard() }
                card(.urgent)
                card(.today)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    card(.scheduled)
                    card(.noDate)
                    ForEach(lists) { card(.custom($0)) }
                    newListCard
                }
                card(.all)
                card(.inProgress)
                card(.completed)
                card(.deleted)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private var settingsPage: some View {
        SettingsView(previewLimit: $todayPreviewLimit, urgentPreviewLimit: $urgentPreviewLimit,
                     sortScheduled: $sortScheduled, sortCompleted: $sortCompleted,
                     completedCount: archives.reduce(0) { $0 + $1.count } + tasks.filter(\.countedCompletion).count,
                     onImport: {
                         path = []
                         pendingRemoval = [:]
                     })
    }

    private func taskEditorSheet(_ record: TaskRecord) -> some View {
        NavigationStack {
            TaskEditor(task: record, onDelete: { showToast("Task deleted") })
        }
        .id(editSessionID)
        .confirmSheetDismissal()
        .presentationDetents([.large])
    }

    private func present(_ selection: Panel) {
        // A presentation owns its draft; reopening must not reuse the previous form state.
        panelSessionID = UUID()
        panel = selection
    }

    private var sheetCloseButton: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { panel = nil }
        }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        toastID = UUID()
        AccessibilityNotification.Announcement(message).post()
    }

    @ViewBuilder
    private var toastPill: some View {
        if toastID != nil {
            Label(toastMessage, systemImage: "checkmark")
                .font(.headline)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .glassEffect(.regular, in: .capsule)
                .allowsHitTesting(false)
        }
    }

    private func searchButton(from source: TaskList) -> some View {
        Button("Search", systemImage: "magnifyingglass") {
            query = ""
            present(.search(source))
        }
        .labelStyle(.iconOnly)
    }

    private func searchResults(from searchSource: TaskList) -> some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = tasks.compactMap { record -> TaskSearchResult? in
            guard record.deletedAt == nil || searchSource == .deleted else { return nil }
            return TaskSearchResult(record, query: term)
        }
        return List {
            if searchSource == .all {
                searchRows(matches)
            } else {
                let localIDs = Set(items(searchSource).map(\.persistentModelID))
                let local = matches.filter { localIDs.contains($0.record.persistentModelID) }
                let other = matches.filter { !localIDs.contains($0.record.persistentModelID) }
                if !local.isEmpty { Section(searchSource.title) { searchRows(local) } }
                if !other.isEmpty { Section("Other Tasks") { searchRows(other) } }
            }
        }
        .overlay { if matches.isEmpty { ContentUnavailableView.search(text: query) } }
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

    private func taskRows(in list: TaskList) -> some View {
        let sections = list == .today ? todaySections(includePending: true) : nil
        let records = sections?.ordered ?? items(list, includePending: true)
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
                    Button("New Task") { openComposer(from: list) }
                        .tint(.blue)
                } header: {
                    Text("Untagged")
                }
                ForEach(customList.tags) { tag in
                    Section(tag.name) {
                        rows(tasksByTag[tag.id] ?? [])
                        Button("New Task") { openComposer(from: list, tagID: tag.id) }
                            .tint(.blue)
                    }
                }
            } else if list == .scheduled && sortScheduled {
                scheduledSections(records, today: .now)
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
    private func daySection(_ title: String, _ records: [TaskRecord]) -> some View {
        if !records.isEmpty { Section(title) { rows(records) } }
    }

    private func rows(_ records: [TaskRecord]) -> some View {
        ForEach(records) { record in
            taskRow(record, showsCheckbox: true)
        }
    }

    private func searchRows(_ matches: [TaskSearchResult]) -> some View {
        ForEach(matches) { match in
            taskRow(match.record, showsCheckbox: false, details: match.details)
        }
    }

    @ViewBuilder
    private func taskRow(_ record: TaskRecord, showsCheckbox: Bool, details: [TaskSearchResult.Detail] = []) -> some View {
        if record.deletedAt != nil {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TaskTitle(title: record.title)
                        TaskBadges(record: record)
                    }
                    let badgeTitle = listBadge.title(for: record)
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
        } else {
            CompletionRow(record: record, searchDetails: details, onEdit: {
                editSessionID = UUID()
                if panel?.isSearch == true { searchEditingTask = record }
                else { editingTask = record }
            },
                          toggle: showsCheckbox ? { child in try toggleCompletion(record, child: child) } : nil)
            .modifier(TaskQuickActions(record: record, lists: lists, onDuplicate: { showToast("Task duplicated") }))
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

    private func isActive(_ task: TaskRecord, includePending: Bool) -> Bool {
        task.completedAt == nil || (includePending && pendingRemoval[task.persistentModelID] == task.completedAt)
    }

    private func todaySections(includePending: Bool) -> TodayRules.Sections<TaskRecord> {
        let active = tasks.filter { $0.deletedAt == nil && isActive($0, includePending: includePending) }
        return todayRules.sections(active, at: .now, dueDay: \.dueDay)
    }

    private func items(_ list: TaskList, includePending: Bool = false) -> [TaskRecord] {
        if list == .today { return todaySections(includePending: includePending).ordered }
        return tasks.filter { task in
            if list == .deleted { return task.deletedAt != nil }
            guard task.deletedAt == nil else { return false }
            if list == .all { return true }
            if list == .completed { return task.completedAt != nil }
            guard isActive(task, includePending: includePending) else { return false }
            switch list {
            case .all, .inProgress: return true
            case .noDate: return task.dueDay == nil
            case .urgent: return task.isUrgent
            case .scheduled: return task.dueDay != nil
            case .custom(let list): return task.list == list
            case .today, .completed, .deleted: return false
            }
        }
    }

    private var newListCard: some View {
        Button { present(.newList) } label: {
            VStack(alignment: .leading, spacing: 14) {
                Image(systemName: "plus")
                    .font(.title.bold())
                    .accessibilityHidden(true)
                Text("New List").font(.headline)
            }
            .foregroundStyle(.secondary)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 22))
            .contentShape(RoundedRectangle(cornerRadius: 22))
        }
        .buttonStyle(.plain)
    }

    private func card(_ list: TaskList) -> some View {
        let entries = items(list)
        let limit = list == .urgent ? urgentPreviewLimit : todayPreviewLimit
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let visible = !list.isCompact || !entries.isEmpty
        return Group {
            if visible {
                NavigationLink(value: list) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .center) {
                            ListSymbol(name: list.symbol).font(.title3.weight(.semibold))
                            if list.hasPreview { Text(list.title).font(.title2.bold()) }
                            if list.isCompact { Text(list.title).font(.headline) }
                            Spacer(minLength: 2)
                            Text("\(entries.count)").font(.title.bold()).monospacedDigit()
                        }
                        if list.hasPreview {
                            ForEach(entries.prefix(limit == -1 ? entries.count : max(0, limit))) { task in
                                Divider().overlay(.white.opacity(0.25))
                                HStack(spacing: 10) {
                                    Image(systemName: "circle").foregroundStyle(.white.opacity(0.7))
                                    TaskTitle(title: task.title).font(.body)
                                }
                            }
                        } else if !list.isCompact {
                            Text(list.title).font(.headline)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, list.hasPreview ? 20 : 16)
                    .padding(.vertical, list.isCompact ? 8 : list.hasPreview ? 20 : 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(list.color.gradient, in: shape)
                    .contentShape(shape)
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: visible)
    }
}

private let taskCheckboxWidth: CGFloat = 44

private extension EnvironmentValues {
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

private struct TaskTitle: View {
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

#Preview { ContentView().modelContainer(for: [TaskRecord.self, CompletionArchive.self], inMemory: true) }

private struct NewTaskTagButton: View {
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
