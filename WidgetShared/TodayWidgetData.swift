import Foundation

nonisolated struct TodayWidgetData: Codable, Equatable {
    static let kind = "DODOToday"
    static let group = "group.me.dizzykitty3.DODO"
    static let storageKey = "todayWidgetData"
    static let url = URL(string: "dodo-tasks://today")!

    struct Task: Codable, Equatable {
        let title: String
        let dueDay: String?
    }

    let tasks: [Task]
    private let overdueDays: Int?
    private let todayFirst: Bool?

    init(tasks: [Task], rules: TodayRules) {
        self.tasks = tasks
        overdueDays = rules.overdueDays
        todayFirst = rules.todayFirst
    }

    var rules: TodayRules {
        TodayRules(overdueDays: overdueDays, todayFirst: todayFirst ?? false)
    }

    static func dayKey(for date: Date) -> String {
        date.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
                                 locale: Locale(identifier: "en_US_POSIX"),
                                 timeZone: .autoupdatingCurrent,
                                 calendar: Calendar(identifier: .gregorian)))
    }
}

nonisolated struct TodayRules: Equatable {
    var overdueDays: Int?
    var todayFirst = false

    struct Sections<Item> {
        var overdue: [Item] = []
        var today: [Item] = []
        let todayFirst: Bool

        var ordered: [Item] {
            todayFirst ? today + overdue : overdue + today
        }
    }

    struct Window {
        enum Group { case today, overdue }
        let today: String
        let cutoff: String?

        func group(for day: String) -> Group? {
            if day == today { return .today }
            if day < today, cutoff.map({ day >= $0 }) ?? true { return .overdue }
            return nil
        }
    }

    func window(at date: Date) -> Window {
        let today = TodayWidgetData.dayKey(for: date)
        let cutoff = overdueDays.flatMap {
            Calendar.autoupdatingCurrent.date(byAdding: .day, value: -min(3650, max(1, $0)), to: date)
        }.map(TodayWidgetData.dayKey(for:))
        return Window(today: today, cutoff: cutoff)
    }

    func sections<Item>(_ items: [Item], at date: Date, dueDay: KeyPath<Item, String?>) -> Sections<Item> {
        let window = window(at: date)
        var result = Sections<Item>(todayFirst: todayFirst)
        for item in items {
            guard let day = item[keyPath: dueDay], let group = window.group(for: day) else { continue }
            switch group {
            case .today: result.today.append(item)
            case .overdue: result.overdue.append(item)
            }
        }
        return result
    }
}
