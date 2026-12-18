import SwiftUI
import UserNotifications

enum TaskTime {
    static let validLead = 0...525600

    static func date(on day: Date, minute: Int) -> Date? {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day,
                             matchingPolicy: .nextTimePreservingSmallerComponents)
    }

    static func minute(of date: Date) -> Int {
        let calendar = Calendar(identifier: .gregorian)
        return calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }
}

struct TaskTimeDraft {
    enum Unit: Int, CaseIterable {
        case minutes = 1, hours = 60, days = 1440
        var title: String {
            switch self {
            case .minutes: "Minutes"
            case .hours: "Hours"
            case .days: "Days"
            }
        }
    }

    var hasTime: Bool
    var time: Date
    var remind: Bool
    var amount: String
    var unit: Unit

    init(task: TaskRecord?) {
        hasTime = task?.dueMinute != nil
        let nextHour = Date.now.addingTimeInterval(3600)
        let minute = task?.dueMinute ?? TaskTime.minute(of: nextHour)
        // Use a fixed reference day so daylight-saving gaps don't alter the saved clock time.
        time = TaskTime.date(on: Date(timeIntervalSinceReferenceDate: 0), minute: minute) ?? nextHour
        remind = task?.reminderMinutes != nil
        let lead = task?.reminderMinutes ?? 15
        let scale = Unit.allCases.last { lead > 0 && lead.isMultiple(of: $0.rawValue) } ?? .minutes
        unit = scale
        amount = String(lead / scale.rawValue)
    }

    var minute: Int? { hasTime ? TaskTime.minute(of: time) : nil }
    var lead: Int? {
        guard hasTime, remind, let value = Int(amount),
              (0...(TaskTime.validLead.upperBound / unit.rawValue)).contains(value) else { return nil }
        return value * unit.rawValue
    }
    var isValid: Bool { !hasTime || !remind || lead != nil }

    func differs(from task: TaskRecord?) -> Bool {
        !isValid || minute != task?.dueMinute || lead != task?.reminderMinutes
    }
}

struct TaskTimeFields: View {
    @Binding var draft: TaskTimeDraft
    let date: Date
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    @State private var status: UNAuthorizationStatus?
    @State private var error: String?

    var body: some View {
        Toggle("Set time", isOn: $draft.hasTime)
        if draft.hasTime {
            DatePicker("Due Time", selection: $draft.time, displayedComponents: .hourAndMinute)
            Toggle("Reminder", isOn: $draft.remind)
                .disabled(!draft.remind && !notificationsAllowed)
                .task(id: phase) {
                    if phase == .active { await refresh() }
                }
            if status == .notDetermined {
                Button("Allow Notifications") {
                    Task {
                        do {
                            _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                            await refresh()
                        } catch { self.error = error.localizedDescription }
                    }
                }
            } else if status == .denied {
                Button("Open Notification Settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
            if draft.remind && (status == .denied || status == .notDetermined) {
                Text("Allow notifications to receive reminders.").foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.secondary) }
            if draft.remind {
                HStack {
                    Text("Before due")
                    TextField("0", text: $draft.amount)
                        .multilineTextAlignment(.trailing)
                        .keyboardType(.numberPad)
                        .accessibilityLabel("Time before due")
                    Picker("Unit", selection: $draft.unit) {
                        ForEach(TaskTimeDraft.Unit.allCases, id: \.self) { unit in
                            Text(unit.title).tag(unit)
                        }
                    }
                    .labelsHidden()
                }
                hint.font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var notificationsAllowed: Bool {
        status == .authorized || status == .provisional || status == .ephemeral
    }

    @ViewBuilder private var hint: some View {
        if let lead = draft.lead, let minute = draft.minute, let due = TaskTime.date(on: date, minute: minute) {
            let fire = due.addingTimeInterval(-Double(lead) * 60)
            if fire <= .now {
                Text("This reminder time has already passed.")
            } else if lead == 0 {
                Text("Remind me at the due time.")
            } else {
                Text("Remind me on \(fire.formatted(date: .numeric, time: .shortened)). Enter 0 for the due time.")
            }
        } else {
            Text("Enter a whole number from 0 to \((TaskTime.validLead.upperBound / draft.unit.rawValue).formatted()).")
        }
    }

    private func refresh() async {
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }
}
