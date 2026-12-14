import Testing
import Foundation
@testable import Casita

@Suite("NotificationPlanner task reminders") @MainActor struct TaskReminderPlannerTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h, minute: min))!
    }
    private func plan(_ tasks: [HouseholdTask], optedIn: Set<UUID>, now: Date,
                      settings: NotificationSettings = NotificationSettings()) -> [PlannedNotification] {
        NotificationPlanner.plan(tasks: tasks, appointments: [], stockProducts: [], petIDs: [],
                                 now: now, calendar: cal, settings: settings, taskReminderIDs: optedIn)
    }
    private func reminders(_ plan: [PlannedNotification]) -> [PlannedNotification] {
        plan.filter { $0.id.hasPrefix("task.") }
    }

    // Wednesday 16 Sep 2026, 07:00
    private var now: Date { d(2026, 9, 16, 7) }

    @Test func optedInTaskFiresAtDigestTimeOnItsDueDay() throws {
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: d(2026, 9, 18))
        let result = reminders(plan([t], optedIn: [t.id], now: now))
        let n = try #require(result.first)
        #expect(result.count == 1)
        #expect(n.id == "task.\(t.id.uuidString)")
        #expect(n.category == "task.due")
        #expect(n.title == "Regar")
        #expect(n.trigger == DateComponents(year: 2026, month: 9, day: 18, hour: 8, minute: 30))
        #expect(n.userInfo["taskId"] == t.id.uuidString)
        #expect(n.userInfo["occurrence"] == String(Int(t.nextDueDate.timeIntervalSince1970)))
    }

    @Test func recurringTaskEmitsOnlyTheNextOccurrence() {
        let t = HouseholdTask(title: "Regar", intervalDays: 2, nextDueDate: d(2026, 9, 17))
        #expect(reminders(plan([t], optedIn: [t.id], now: now)).count == 1)
    }

    @Test func notOptedInTaskEmitsNothing() {
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: d(2026, 9, 18))
        #expect(reminders(plan([t], optedIn: [], now: now)).isEmpty)
    }

    @Test func deletedTaskEmitsNothing() {
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: d(2026, 9, 18), deletedAt: .now)
        #expect(reminders(plan([t], optedIn: [t.id], now: now)).isEmpty)
    }

    @Test func overdueTaskFiresTodayIfDigestTimeIsAhead() throws {
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: d(2026, 9, 10))
        let n = try #require(reminders(plan([t], optedIn: [t.id], now: now)).first)
        #expect(n.trigger == DateComponents(year: 2026, month: 9, day: 16, hour: 8, minute: 30))
    }

    @Test func occurrenceAlreadyPastDigestTimeIsDropped() {
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: d(2026, 9, 16))
        #expect(reminders(plan([t], optedIn: [t.id], now: d(2026, 9, 16, 9))).isEmpty)
    }

    @Test func respectsTheRemindersSwitch() {
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: d(2026, 9, 18))
        let off = NotificationSettings(isEnabled: true, remindersEnabled: false)
        #expect(reminders(plan([t], optedIn: [t.id], now: now, settings: off)).isEmpty)
    }

    @Test func followsTheConfiguredDigestTime() throws {
        let t = HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: d(2026, 9, 18))
        let s = NotificationSettings(isEnabled: false, remindersEnabled: true, digestHour: 7, digestMinute: 5)
        let n = try #require(reminders(plan([t], optedIn: [t.id], now: now, settings: s)).first)
        #expect(n.trigger.hour == 7 && n.trigger.minute == 5)
    }

    @Test func capKeepsTheNearestEntries() {
        let tasks = (0..<70).map { HouseholdTask(title: "T\($0)", intervalDays: 0, nextDueDate: d(2026, 9, 17).addingTimeInterval(Double($0) * 86_400)) }
        let result = plan(tasks, optedIn: Set(tasks.map(\.id)), now: now)
        #expect(result.count == NotificationPlanner.maxEntries)
        #expect(!result.contains { $0.id == "task.\(tasks[69].id.uuidString)" })
    }
}
