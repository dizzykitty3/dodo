import SwiftUI

struct HomeView: View {
    let filter: TaskFilter
    let lists: [TaskListRecord]
    let todayPreviewLimit: Int
    let urgentPreviewLimit: Int
    let onNewList: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("hideYearProgress") private var hideYearProgress = false

    var body: some View {
        let summary = HomeSummary(filter: filter, todayLimit: todayPreviewLimit, urgentLimit: urgentPreviewLimit)
        ScrollView {
            VStack(spacing: 12) {
                if !hideYearProgress { YearProgressCard() }
                card(summary, .urgent)
                card(summary, .today)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    card(summary, .scheduled)
                    card(summary, .noDate)
                    ForEach(lists) { card(summary, .custom($0)) }
                    newListCard
                }
                card(summary, .all)
                card(summary, .incomplete)
                card(summary, .completed)
                card(summary, .deleted)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 20)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }

    private var newListCard: some View {
        Button { onNewList() } label: {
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

    private func card(_ summary: HomeSummary, _ list: TaskList) -> some View {
        let data = summary[list]
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let visible = !list.isCompact || data.count > 0
        return Group {
            if visible {
                NavigationLink(value: list) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .center) {
                            ListSymbol(name: list.symbol).font(.title3.weight(.semibold))
                            if list.hasPreview { Text(list.title).font(.title2.bold()) }
                            if list.isCompact { Text(list.title).font(.headline) }
                            Spacer(minLength: 2)
                            Text("\(data.count)").font(.title.bold()).monospacedDigit()
                        }
                        if list.hasPreview {
                            ForEach(data.preview) { task in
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
