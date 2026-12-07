import Foundation

struct TodayWidgetData: Codable, Equatable {
    static let kind = "DODOToday"
    static let group = "group.me.dizzykitty3.DODO"
    static let storageKey = "todayWidgetData"
    static let url = URL(string: "dodo-tasks://today")!

    struct Task: Codable, Equatable {
        let title: String
        let dueDay: String?
    }

    let tasks: [Task]
    let hideUndated: Bool

    func today(on day: String) -> [Task] {
        tasks.filter { $0.dueDay.map { $0 <= day } ?? true }
    }

    static func dayKey(for date: Date) -> String {
        date.formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)",
                                 locale: Locale(identifier: "en_US_POSIX"),
                                 timeZone: .autoupdatingCurrent,
                                 calendar: Calendar(identifier: .gregorian)))
    }
}
