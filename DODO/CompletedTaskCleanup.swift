import Foundation
import SwiftData

enum CleanupInterval: Int, CaseIterable {
    case never = 0, oneDay = 1, sevenDays = 7

    func deadline(for completion: Date) -> Date? {
        self == .never ? nil : completion.addingTimeInterval(Double(rawValue) * 86_400)
    }
}

enum TrashRetention: Int {
    case never = 0, oneDay = 1, sevenDays = 7, oneMonth = 30

    func deadline(for deletion: Date) -> Date? {
        switch self {
        case .never: nil
        case .oneMonth: Calendar(identifier: .gregorian).date(byAdding: .month, value: 1, to: deletion)
        case .oneDay, .sevenDays: deletion.addingTimeInterval(Double(rawValue) * 86_400)
        }
    }
}

struct CleanupPolicy: Equatable {
    var clear: CleanupInterval
    var delete: TrashRetention

    func deadline(for record: TaskRecord) -> Date? {
        if let deletion = record.deletedAt { return delete.deadline(for: deletion) }
        guard let completion = record.completedAt, completion != record.restoredCompletion else { return nil }
        return clear.deadline(for: completion)
    }
}

@Model
final class CompletionArchive {
    var count: Int
    init(count: Int) { self.count = count }
}

@MainActor
enum CompletedTaskCleanup {
    static func deleteAll(permanently: Bool, context: ModelContext, now: Date = .now) throws -> Int {
        let descriptor = permanently
            ? FetchDescriptor<TaskRecord>(predicate: #Predicate { $0.deletedAt != nil })
            : FetchDescriptor<TaskRecord>(predicate: #Predicate { $0.completedAt != nil && $0.deletedAt == nil })
        let records = try context.fetch(descriptor)
        guard !records.isEmpty else { return 0 }
        do {
            if permanently {
                let count = records.filter(\.countedCompletion).count
                if count > 0 { context.insert(CompletionArchive(count: count)) }
                for record in records { context.delete(record) }
            } else {
                for record in records { record.deletedAt = now }
            }
            try context.save()
            return records.count
        } catch {
            context.rollback()
            throw error
        }
    }

    static func apply(_ records: [TaskRecord], policy: CleanupPolicy, now: Date, context: ModelContext) throws {
        let expired = records.filter { policy.deadline(for: $0).map { $0 <= now } ?? false }
        guard !expired.isEmpty else { return }
        do {
            let count = expired.filter { $0.deletedAt != nil && $0.countedCompletion }.count
            if count > 0 {
                if let archive = try context.fetch(FetchDescriptor<CompletionArchive>()).first {
                    archive.count += count
                } else {
                    context.insert(CompletionArchive(count: count))
                }
            }
            for record in expired {
                // Older stores may contain completed repeats without a successor.
                if record.deletedAt == nil {
                    scheduleNext(after: record, context: context)
                    record.deletedAt = now
                } else {
                    context.delete(record)
                }
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }

    static func withdrawNext(after record: TaskRecord, context: ModelContext) throws {
        var nextKey = record.successorKey
        while let key = nextKey {
            let query = FetchDescriptor<TaskRecord>(predicate: #Predicate { $0.occurrenceKey == key })
            guard let next = try context.fetch(query).first else { break }
            if next.completedAt == nil {
                if next.deletedAt == nil {
                    if next.countedCompletion {
                        if let archive = try context.fetch(FetchDescriptor<CompletionArchive>()).first {
                            archive.count += 1
                        } else {
                            context.insert(CompletionArchive(count: 1))
                        }
                    }
                    context.delete(next)
                }
                break
            }
            nextKey = next.successorKey
        }
        record.successorKey = nil
    }

    static func scheduleNext(after record: TaskRecord, context: ModelContext, notBefore: Date? = nil) {
        guard record.successorKey == nil, let completion = record.completedAt,
              let rule = RepeatRule(rawValue: record.repeatRule), rule != .never else { return }
        let calendar = Calendar(identifier: .gregorian)
        let scheduled = record.dueDay.flatMap { try? TaskRecord.dayFormat.parseStrategy.parse($0) }
        let anchor: Date
        if let notBefore {
            // Automatic rollover includes today; manual completion still advances beyond today.
            guard let previousDay = calendar.date(byAdding: .day, value: -1,
                                                   to: calendar.startOfDay(for: notBefore)) else { return }
            anchor = max(calendar.startOfDay(for: scheduled ?? completion), previousDay)
        } else {
            anchor = calendar.startOfDay(for: max(scheduled ?? completion, completion))
        }
        guard let date = nextScheduledDate(after: anchor, scheduled: scheduled ?? completion, record: record) else { return }
        let next = TaskRecord(title: record.title)
        let key = UUID()
        next.occurrenceKey = key
        record.successorKey = key
        next.dueDay = date.formatted(TaskRecord.dayFormat)
        next.dueMinute = record.dueMinute
        next.reminderMinutes = record.reminderMinutes
        next.repeatRule = record.repeatRule
        next.repeatWeekdays = record.repeatWeekdays
        next.repeatIntervalUnit = record.repeatIntervalUnit
        next.repeatInterval = record.repeatInterval
        let intervalUnit = record.repeatIntervalUnit.flatMap(RepeatIntervalUnit.init(rawValue:))
        if rule == .monthly || rule == .yearly || intervalUnit == .months || intervalUnit == .years {
            next.repeatDay = recurrenceDay(for: record, scheduled: scheduled ?? completion)
        }
        next.link = record.link
        next.notes = record.notes
        next.list = record.list
        next.tagID = record.tagID
        next.isUrgent = record.isUrgent
        next.subtasks = record.subtasks.map { Subtask(title: $0.title) }
        context.insert(next)
    }

    static func recurrenceDay(for record: TaskRecord, scheduled: Date) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        let day = calendar.component(.day, from: scheduled)
        let lastDay = calendar.range(of: .day, in: .month, for: scheduled)?.count
        // repeatDay only preserves a date clamped by a shorter month, not a separate user choice.
        if day == lastDay, let original = record.repeatDay, original > day, original <= 31 {
            return original
        }
        return day
    }

    static func nextScheduledDate(after anchor: Date, scheduled: Date, record: TaskRecord) -> Date? {
        guard let rule = RepeatRule(rawValue: record.repeatRule), rule != .never else { return nil }
        let calendar = Calendar(identifier: .gregorian)
        if rule == .custom, let rawUnit = record.repeatIntervalUnit {
            guard let unit = RepeatIntervalUnit(rawValue: rawUnit),
                  let interval = record.repeatInterval, interval > 0 else { return nil }
            return nextIntervalDate(after: anchor, scheduled: scheduled, unit: unit, interval: interval,
                                    monthDay: recurrenceDay(for: record, scheduled: scheduled), calendar: calendar)
        }
        let weekday = calendar.component(.weekday, from: scheduled)
        let monthDay = recurrenceDay(for: record, scheduled: scheduled)
        let selectedDays = Set(record.repeatWeekdays.filter { (1...7).contains($0) })
        guard rule != .custom || !selectedDays.isEmpty else { return nil }
        var date = anchor
        repeat {
            guard let day = calendar.date(byAdding: .day, value: 1, to: date) else { return nil }
            date = day
            switch rule {
            case .daily: break
            case .weekdays:
                if [1, 7].contains(calendar.component(.weekday, from: date)) { continue }
            case .weekends:
                if ![1, 7].contains(calendar.component(.weekday, from: date)) { continue }
            case .custom:
                if !selectedDays.contains(calendar.component(.weekday, from: date)) { continue }
            case .weekly:
                if calendar.component(.weekday, from: date) != min(7, max(1, weekday)) { continue }
            case .biweekly:
                let distance = calendar.dateComponents([.day], from: calendar.startOfDay(for: scheduled), to: date).day ?? 0
                if distance <= 0 || distance % 14 != 0 { continue }
            case .yearly:
                if calendar.component(.month, from: date) != calendar.component(.month, from: scheduled) { continue }
                let length = calendar.range(of: .day, in: .month, for: date)!.count
                if calendar.component(.day, from: date) != min(length, monthDay) { continue }
            case .monthly:
                let length = calendar.range(of: .day, in: .month, for: date)!.count
                if calendar.component(.day, from: date) != min(length, max(1, monthDay)) { continue }
            case .never: return nil
            }
            break
        } while true
        return date
    }

    private static func nextIntervalDate(after anchor: Date, scheduled: Date, unit: RepeatIntervalUnit,
                                         interval: Int, monthDay: Int, calendar: Calendar) -> Date? {
        let start = calendar.startOfDay(for: scheduled)
        let component: Calendar.Component = unit == .weeks ? .day : .month
        let multiplier = unit == .weeks ? 7 : unit == .years ? 12 : 1
        let (stride, overflow) = interval.multipliedReportingOverflow(by: multiplier)
        // Stored due dates use four-digit Gregorian years.
        let limit = unit == .weeks ? 3_660_000 : 120_000
        guard !overflow, stride <= limit else { return nil }

        let origin: Date
        let target: Date
        if unit == .weeks {
            origin = start
            target = calendar.startOfDay(for: anchor)
        } else {
            guard let startMonth = calendar.dateInterval(of: .month, for: start)?.start,
                  let anchorMonth = calendar.dateInterval(of: .month, for: anchor)?.start else { return nil }
            origin = startMonth
            target = anchorMonth
        }

        let distance = calendar.dateComponents([component], from: origin, to: target).value(for: component) ?? 0
        var offset = max(1, distance / stride) * stride
        while offset <= limit {
            guard let period = calendar.date(byAdding: component, value: offset, to: origin),
                  calendar.component(.year, from: period) <= 9999 else { return nil }
            if unit == .weeks {
                if period > anchor { return period }
            } else if let days = calendar.range(of: .day, in: .month, for: period),
                      let date = calendar.date(byAdding: .day, value: min(monthDay, days.count) - 1, to: period),
                      date > anchor {
                return date
            }
            offset += stride
        }
        return nil
    }

    static func rolloverDeadline(for record: TaskRecord) -> Date? {
        // Explicitly restored occurrences stay available for the user to finish again.
        guard record.deletedAt == nil, record.completedAt == nil, !record.countedCompletion,
              record.successorKey == nil,
              let rule = RepeatRule(rawValue: record.repeatRule), rule != .never,
              let day = record.dueDay,
              let date = try? TaskRecord.dayFormat.parseStrategy.parse(day) else { return nil }
        return nextScheduledDate(after: date, scheduled: date, record: record)
    }

    static func rollOver(_ records: [TaskRecord], now: Date, context: ModelContext) throws {
        let overdue = records.filter { rolloverDeadline(for: $0).map { $0 <= now } ?? false }
        guard !overdue.isEmpty else { return }
        do {
            for record in overdue {
                record.completedAt = now
                record.countedCompletion = true
                record.subtasks = record.subtasks.map {
                    var child = $0
                    child.isComplete = true
                    return child
                }
                scheduleNext(after: record, context: context, notBefore: now)
            }
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}
