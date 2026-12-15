import SwiftUI
import SwiftData

private enum Panel: Identifiable, Hashable {
    case search(TaskList), newList, editList(TaskListRecord)

    var isSearch: Bool {
        if case .search = self { return true }
        return false
    }
    var id: Self { self }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("completedCleanupInterval") private var cleanupInterval = CleanupInterval.never
    @AppStorage("trashRetention") private var trashRetention = TrashRetention.sevenDays
    @Query private var archives: [CompletionArchive]

    private struct CleanupSchedule: Equatable {
        let policy: CleanupPolicy
        let deadline: Date?
        let revision: Int
    }

    @AppStorage("todayHideOldOverdue") private var hideOldOverdue = false
    @AppStorage("todayOverdueDays") private var overdueDays = 30
    @AppStorage("todayBeforeOverdue") private var todayBeforeOverdue = false
    @State private var clockRevision = 0

    private var cleanupSchedule: CleanupSchedule {
        let policy = CleanupPolicy(clear: cleanupInterval, delete: trashRetention)
        guard scenePhase == .active else {
            return CleanupSchedule(policy: policy, deadline: nil, revision: clockRevision)
        }
        var deadline = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: .now))
        for task in tasks {
            // Only active tasks roll over, while cleanup applies to completed or deleted tasks.
            guard let candidate = policy.deadline(for: task) ?? CompletedTaskCleanup.rolloverDeadline(for: task) else { continue }
            if candidate < (deadline ?? .distantFuture) { deadline = candidate }
        }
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

    private var taskFilter: TaskFilter {
        let rules = TodayRules(overdueDays: hideOldOverdue ? overdueDays : nil, todayFirst: todayBeforeOverdue)
        return TaskFilter(tasks: tasks, todayRules: rules, now: .now, pendingRemoval: pendingRemoval)
    }

    var body: some View {
        let filter = taskFilter
        let schedule = cleanupSchedule
        TabView(selection: tabSelection) {
            Tab("Tasks", systemImage: "checklist", value: MainPage.tasks) {
                NavigationStack(path: $path) {
                    HomeView(filter: filter, lists: lists, todayPreviewLimit: todayPreviewLimit,
                             urgentPreviewLimit: urgentPreviewLimit, onNewList: { present(.newList) })
                        .navigationTitle("DODO")
                        .navigationBarTitleDisplayMode(.large)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) { searchButton(from: .all) }
                        }
                        .navigationDestination(for: TaskList.self) { list in
                            TaskListView(list: list, filter: filter, lists: lists, onEdit: { record in
                                editSessionID = UUID()
                                editingTask = record
                            }, showToast: showToast, onNewTask: { openComposer(from: list, tagID: $0) },
                                         sortScheduled: sortScheduled, sortCompleted: sortCompleted,
                                         pendingRemoval: $pendingRemoval)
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
        .onChange(of: filter.widgetData, initial: true) { _, snapshot in
            snapshot.publish()
        }
        .onOpenURL { url in
            guard url == TodayWidgetData.url else { return }
            requestPage(.today)
        }
        .alert("Couldn’t save changes", isPresented: Binding(get: { storageError != nil }, set: { if !$0 { storageError = nil } })) {
            Button("OK") { storageError = nil }
        } message: { Text(storageError ?? "") }
        .task(id: schedule) {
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
                        TaskSearchView(searchSource: source, filter: filter, lists: lists, onEdit: { record in
                            editSessionID = UUID()
                            searchEditingTask = record
                        }, showToast: showToast)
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
            present(.search(source))
        }
        .labelStyle(.iconOnly)
    }
}

#Preview { ContentView().modelContainer(for: [TaskRecord.self, CompletionArchive.self], inMemory: true) }
