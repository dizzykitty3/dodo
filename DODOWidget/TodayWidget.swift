import SwiftUI
import WidgetKit

private struct TodayEntry: TimelineEntry {
    let date: Date
    let count: Int
    let titles: [String]
}

private struct TodayProvider: TimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, count: 3, titles: ["Review the plan", "Pick up groceries", "Read a chapter"])
    }

    func getSnapshot(in context: Context, completion: @escaping (TodayEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : entry(at: .now, data: load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TodayEntry>) -> Void) {
        let now = Date.now
        let calendar = Calendar.autoupdatingCurrent
        let start = calendar.startOfDay(for: now)
        let data = load()
        let days = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        let entries = ([now] + days).map { entry(at: $0, data: data) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func load() -> TodayWidgetData? {
        guard let data = UserDefaults(suiteName: TodayWidgetData.group)?.data(forKey: TodayWidgetData.storageKey) else { return nil }
        return try? JSONDecoder().decode(TodayWidgetData.self, from: data)
    }

    private func entry(at date: Date, data: TodayWidgetData?) -> TodayEntry {
        let today = data?.today(on: TodayWidgetData.dayKey(for: date)) ?? []
        let preview = today.filter { data?.hideUndated != true || $0.dueDay != nil }
        return TodayEntry(date: date, count: today.count, titles: preview.prefix(3).map(\.title))
    }
}

private struct TodayWidgetView: View {
    let entry: TodayEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Today", systemImage: "sun.max.fill")
                    .font(.headline)
                Spacer()
                Text(entry.count.formatted())
                    .font(.headline.monospacedDigit())
                    .accessibilityLabel(Text("\(entry.count) tasks"))
            }
            Divider()
                .padding(.bottom, 12)
            if entry.titles.isEmpty {
                Text(entry.count == 0 ? "No tasks. Open DODO to add one." : "Open DODO to see today’s tasks.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                taskRows
            }
            Spacer(minLength: 0)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .widgetURL(TodayWidgetData.url)
        .containerBackground(Color(uiColor: .systemBackground), for: .widget)
    }

    private var taskRows: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(entry.titles.indices, id: \.self) { index in
                HStack(spacing: 8) {
                    Image(systemName: "circle")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(entry.titles[index])
                        .font(.subheadline)
                        .lineLimit(1)
                }
            }
        }
    }
}

@main
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: TodayWidgetData.kind, provider: TodayProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("See your Today task count and up to three tasks.")
        .supportedFamilies([.systemMedium])
    }
}
