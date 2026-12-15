import SwiftUI
import SwiftData

struct TaskSearchView: View {
    let searchSource: TaskList
    let filter: TaskFilter
    let lists: [TaskListRecord]
    let onEdit: (TaskRecord) -> Void
    let showToast: (String) -> Void
    @State private var query = ""

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matches = filter.tasks.compactMap { record -> TaskSearchResult? in
            guard record.deletedAt == nil || searchSource == .deleted else { return nil }
            return TaskSearchResult(record, query: term)
        }
        return List {
            if searchSource == .all {
                searchRows(matches)
            } else {
                let localIDs = Set(filter.items(searchSource).map(\.persistentModelID))
                let local = matches.filter { localIDs.contains($0.record.persistentModelID) }
                let other = matches.filter { !localIDs.contains($0.record.persistentModelID) }
                if !local.isEmpty { Section(searchSource.title) { searchRows(local) } }
                if !other.isEmpty { Section("Other Tasks") { searchRows(other) } }
            }
        }
        .overlay { if matches.isEmpty { ContentUnavailableView.search(text: query) } }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search tasks")
    }

    private func searchRows(_ matches: [TaskSearchResult]) -> some View {
        ForEach(matches) { match in
            TaskRow(record: match.record, lists: lists, onEdit: onEdit, showToast: showToast, details: match.details)
        }
    }
}
