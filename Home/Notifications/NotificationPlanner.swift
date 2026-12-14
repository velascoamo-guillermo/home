import Foundation

/// Pure: every input is injected, nothing is scheduled or read from the environment.
nonisolated enum NotificationPlanner {
    static let maxEntries = 60
    static let digestDays = 7
    static let appointmentReminderHour = 20

    private struct Entry {
        let fireDate: Date
        let notification: PlannedNotification
    }

    /// `petIDs` are the live pets; appointments of unknown pets are dropped, as in the Agenda.
    static func plan(
        tasks: [HouseholdTask],
        appointments: [Appointment],
        stockProducts: [StockProduct],
        petIDs: Set<UUID>,
        now: Date,
        calendar: Calendar,
        settings: NotificationSettings,
        taskReminderIDs: Set<UUID> = []
    ) -> [PlannedNotification] {
        guard settings.isEnabled || settings.remindersEnabled else { return [] }
        let liveTasks = tasks.filter { $0.deletedAt == nil }
        let upcoming = appointments.filter {
            $0.deletedAt == nil && $0.status == .upcoming && $0.date > now && petIDs.contains($0.petId)
        }
        let shoppingCount = stockProducts.filter { $0.deletedAt == nil && $0.isOnShoppingList }.count

        var entries: [Entry] = []
        let today = calendar.startOfDay(for: now)
        for offset in 0..<(settings.isEnabled ? digestDays : 0) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let entry = digest(on: day, today: today, now: now, calendar: calendar, settings: settings,
                                     tasks: liveTasks, appointments: upcoming, shoppingCount: shoppingCount)
            else { continue }
            entries.append(entry)
        }
        if settings.remindersEnabled {
            entries += upcoming.compactMap { reminder(for: $0, now: now, calendar: calendar) }
            entries += liveTasks.filter { taskReminderIDs.contains($0.id) }
                .compactMap { taskReminder(for: $0, today: today, now: now, calendar: calendar, settings: settings) }
        }

        return entries
            .sorted { ($0.fireDate, $0.notification.id) < ($1.fireDate, $1.notification.id) }
            .prefix(maxEntries)
            .map(\.notification)
    }

    private static func digest(
        on day: Date, today: Date, now: Date, calendar: Calendar, settings: NotificationSettings,
        tasks: [HouseholdTask], appointments: [Appointment], shoppingCount: Int
    ) -> Entry? {
        guard let fire = calendar.date(bySettingHour: settings.digestHour, minute: settings.digestMinute,
                                       second: 0, of: day), fire > now else { return nil }
        let taskCount = tasks.filter { TaskOccurrence.of($0, on: day, today: today, calendar: calendar) != nil }.count
        let apptCount = appointments.filter { calendar.isDate($0.date, inSameDayAs: day) }.count
        guard taskCount + apptCount > 0 else { return nil }

        var parts: [String] = []
        if taskCount > 0 { parts.append(String(localized: "\(taskCount) tasks", table: "Notifications")) }
        if apptCount > 0 { parts.append(String(localized: "\(apptCount) appointments", table: "Notifications")) }
        if shoppingCount > 0 { parts.append(String(localized: "\(shoppingCount) on the shopping list", table: "Notifications")) }

        let key = dayKey(day, calendar: calendar)
        return Entry(fireDate: fire, notification: PlannedNotification(
            id: "digest.\(key)",
            title: String(localized: "Today", table: "Notifications"),
            body: parts.joined(separator: " · "),
            trigger: triggerComponents(for: fire, calendar: calendar),
            category: "digest",
            userInfo: ["kind": "digest", "day": key]
        ))
    }

    private static func reminder(for appointment: Appointment, now: Date, calendar: Calendar) -> Entry? {
        let apptDay = calendar.startOfDay(for: appointment.date)
        guard let eve = calendar.date(byAdding: .day, value: -1, to: apptDay),
              let fire = calendar.date(bySettingHour: appointmentReminderHour, minute: 0, second: 0, of: eve),
              fire > now else { return nil }
        let time = calendar.dateComponents([.hour, .minute], from: appointment.date)
        let clock = String(format: "%02d:%02d", time.hour ?? 0, time.minute ?? 0)
        let when = String(localized: "Tomorrow at \(clock)", table: "Notifications")
        let body = appointment.reason.isEmpty ? when : "\(when) · \(appointment.reason)"
        return Entry(fireDate: fire, notification: PlannedNotification(
            id: "appt.\(appointment.id.uuidString)",
            title: String(localized: "Appointment tomorrow", table: "Notifications"),
            body: body,
            trigger: triggerComponents(for: fire, calendar: calendar),
            category: "appointment",
            userInfo: ["kind": "appointment", "appointmentId": appointment.id.uuidString]
        ))
    }

    /// Next occurrence only: its due day, or today when overdue. Later repeats are planned
    /// again after the task is completed or snoozed.
    private static func taskReminder(
        for task: HouseholdTask, today: Date, now: Date, calendar: Calendar, settings: NotificationSettings
    ) -> Entry? {
        let day = max(calendar.startOfDay(for: task.nextDueDate), today)
        guard let fire = calendar.date(bySettingHour: settings.digestHour, minute: settings.digestMinute,
                                       second: 0, of: day), fire > now else { return nil }
        return Entry(fireDate: fire, notification: PlannedNotification(
            id: "task.\(task.id.uuidString)",
            title: task.title,
            body: String(localized: "Due today", table: "Notifications"),
            trigger: triggerComponents(for: fire, calendar: calendar),
            category: TaskNotificationCategory.identifier,
            userInfo: ["kind": "task", "taskId": task.id.uuidString,
                       "occurrence": String(Int(task.nextDueDate.timeIntervalSince1970))]
        ))
    }

    private static func triggerComponents(for date: Date, calendar: Calendar) -> DateComponents {
        calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
    }

    private static func dayKey(_ day: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
