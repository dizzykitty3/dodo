import Foundation
import Testing
@testable import DODO

@MainActor
struct HomePerformanceTests {
    @Test func measureHomeCards() throws {
        let now = try TaskRecord.dayFormat.parseStrategy.parse("2026-12-15")
        let lists = (0..<20).map { TaskListRecord(name: "List \($0)") }
        let cards = TaskList.builtIns + lists.map(TaskList.custom)
        let days: [String?] = [nil, "2026-12-14", "2026-12-15", "2026-12-16"]
        for size in [1_000, 10_000, 50_000] {
            let tasks = (0..<size).map { index in
                let task = TaskRecord(title: "Task \(index)")
                task.list = lists[(index / 10) % lists.count]
                task.isUrgent = index.isMultiple(of: 7)
                task.dueDay = days[index % days.count]
                if index % 10 < 5 { task.completedAt = now }
                if index % 10 == 0 { task.deletedAt = now }
                return task
            }
            let filter = TaskFilter(tasks: tasks, todayRules: TodayRules(), now: now)
            // Check totals independently of the measured work.
            let expected = [1_000: 3_231, 10_000: 32_225, 50_000: 161_081]
            var samples: [Double] = []
            var checksum = 0
            for iteration in 0...3 {
                let start = ContinuousClock.now
                var count = 0
                let summary = HomeSummary(filter: filter, todayLimit: 5, urgentLimit: 5)
                for card in cards {
                    let items = summary[card]
                    count += items.count
                    if card.hasPreview { count += items.preview.count }
                }
                let elapsed = start.duration(to: .now).components
                if iteration > 0 { samples.append(Double(elapsed.seconds) * 1000 + Double(elapsed.attoseconds) / 1e15) }
                checksum = count
            }
            #expect(checksum == expected[size])
            print("HOME size=\(size) median_ms=\(samples.sorted()[1]) checksum=\(checksum) samples=\(samples)")
        }
    }
}
