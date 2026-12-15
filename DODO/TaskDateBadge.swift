import SwiftUI

enum DateBadgeOrder: String, CaseIterable {
    case yearFirst = "Year, Month, Day"
    case monthFirst = "Month, Day, Year"
    case dayFirst = "Day, Month, Year"
}

enum DateBadgeSeparator: String, CaseIterable {
    case dash = "-", slash = "/", dot = "."
}

struct SystemBadgeFormat {
    private let full: DateFormatter
    private let partial: DateFormatter

    init(locale: Locale? = nil) {
        let formatter = DateFormatter()
        if let locale { formatter.locale = locale }
        formatter.dateStyle = .short
        full = formatter

        let short = DateFormatter()
        if let locale { short.locale = locale }
        // Preserve the user's separators, field order and padding when hiding the year.
        let pattern = formatter.dateFormat ?? ""
        let withoutYear = pattern.replacingOccurrences(
            of: #"^[^MdL]*[yY]+[^MdL]*|[^MdL]*[yY]+[^MdL]*$"#, with: "", options: .regularExpression)
        if withoutYear.contains("d") && (withoutYear.contains("M") || withoutYear.contains("L")) {
            short.dateFormat = withoutYear
        } else {
            short.setLocalizedDateFormatFromTemplate("Md")
        }
        partial = short
    }

    func string(from date: Date, showsCurrentYear: Bool, now: Date = .now) -> String {
        let includeYear = showsCurrentYear || !full.calendar.isDate(date, equalTo: now, toGranularity: .year)
        return (includeYear ? full : partial).string(from: date)
    }
}

extension EnvironmentValues {
    @Entry var systemBadgeFormat = SystemBadgeFormat()
}

struct SystemBadgeFormatObserver: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var format = SystemBadgeFormat()

    func body(content: Content) -> some View {
        content
            .environment(\.systemBadgeFormat, format)
            .onReceive(NotificationCenter.default.publisher(for: NSLocale.currentLocaleDidChangeNotification)) { _ in
                format = SystemBadgeFormat()
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { format = SystemBadgeFormat() }
            }
    }
}

struct DateBadgePreferences: DynamicProperty {
    @AppStorage("showTaskDateBadges") var isVisible = true
    @AppStorage("dateBadgeUsesSystem") var usesSystem = true
    @AppStorage("dateBadgeAbbreviatesMonth") var abbreviatesMonth = false
    @AppStorage("dateBadgeOrder") var order = DateBadgeOrder.yearFirst
    @AppStorage("dateBadgeSeparator") var separator = DateBadgeSeparator.dash
    @AppStorage("dateBadgeShowsCurrentYear") var showsCurrentYear = false

    func display(_ day: String, system: SystemBadgeFormat) -> String {
        if usesSystem {
            guard let value = try? TaskRecord.dayFormat.parseStrategy.parse(day) else { return day }
            return system.string(from: value, showsCurrentYear: showsCurrentYear)
        }
        let parts = day.split(separator: "-")
        guard parts.count == 3 else { return day }
        let year = parts[0], month = parts[1], date = parts[2]
        let currentYear = Calendar(identifier: .gregorian).component(.year, from: .now)
        let includeYear = showsCurrentYear || Int(year) != currentYear
        if abbreviatesMonth, let value = try? TaskRecord.dayFormat.parseStrategy.parse(day) {
            let format: Date.FormatString = includeYear
                ? "\(month: .abbreviated) \(day: .defaultDigits), \(year: .defaultDigits)"
                : "\(month: .abbreviated) \(day: .defaultDigits)"
            return value.formatted(.verbatim(format, locale: Locale(identifier: "en_US_POSIX"),
                                             timeZone: .current, calendar: Calendar(identifier: .gregorian)))
        }
        let fields: [Substring]
        switch order {
        case .yearFirst: fields = includeYear ? [year, month, date] : [month, date]
        case .monthFirst: fields = includeYear ? [month, date, year] : [month, date]
        case .dayFirst: fields = includeYear ? [date, month, year] : [date, month]
        }
        return fields.joined(separator: separator.rawValue)
    }
}

struct TaskDateBadge: View {
    let day: String
    @Environment(\.systemBadgeFormat) private var systemFormat
    private var preferences = DateBadgePreferences()

    var body: some View {
        let label = preferences.display(day, system: systemFormat)
        Text(label)
            .font(.caption)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(.quaternary, in: Capsule())
            .accessibilityLabel("Due " + label)
    }
}
