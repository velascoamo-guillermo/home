import Testing
import Foundation
@testable import Casita

@Suite("NotificationPlanner") @MainActor struct NotificationPlannerTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()
    private let settings = NotificationSettings()

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h, minute: min))!
    }
    private func task(_ title: String = "Regar", due: Date, every: Int = 0, deleted: Bool = false) -> HouseholdTask {
        HouseholdTask(title: title, intervalDays: every, nextDueDate: due, deletedAt: deleted ? .now : nil)
    }
    private func appt(_ at: Date, status: AppointmentStatus = .upcoming, deleted: Bool = false,
                      reason: String = "Vacuna") -> Appointment {
        Appointment(petId: UUID(), date: at, reason: reason, notes: "", status: status,
                    deletedAt: deleted ? .now : nil)
    }
    private func product(on: Bool, deleted: Bool = false) -> StockProduct {
        StockProduct(name: "Leche", level: on ? .out : .full, deletedAt: deleted ? .now : nil)
    }
    private func plan(tasks: [HouseholdTask] = [], appts: [Appointment] = [], stock: [StockProduct] = [],
                      petIDs: Set<UUID>? = nil,
                      now: Date, settings: NotificationSettings? = nil) -> [PlannedNotification] {
        NotificationPlanner.plan(tasks: tasks, appointments: appts, stockProducts: stock,
                                 petIDs: petIDs ?? Set(appts.map(\.petId)),
                                 now: now, calendar: cal, settings: settings ?? self.settings)
    }
    private func tasksText(_ n: Int) -> String { String(localized: "\(n) tasks", table: "Notifications") }
    private func apptsText(_ n: Int) -> String { String(localized: "\(n) appointments", table: "Notifications") }
    private func shopText(_ n: Int) -> String { String(localized: "\(n) on the shopping list", table: "Notifications") }

    // Wednesday 16 Sep 2026, 07:00
    private var now: Date { d(2026, 9, 16, 7) }

    @Test func emptyDayProducesNoDigest() {
        #expect(plan(now: now).isEmpty)
    }

    @Test func shoppingAloneDoesNotTriggerDigest() {
        #expect(plan(stock: [product(on: true)], now: now).isEmpty)
    }

    @Test func overdueTaskCountsOnTodayOnly() throws {
        let result = plan(tasks: [task(due: d(2026, 9, 10))], now: now)
        #expect(result.map(\.id) == ["digest.2026-09-16"])
        let first = try #require(result.first)
        #expect(first.body == tasksText(1))
    }

    @Test func projectedRecurrenceCountsOnFutureDay() {
        let result = plan(tasks: [task(due: d(2026, 9, 16), every: 3)], now: now)
        #expect(result.map(\.id) == ["digest.2026-09-16", "digest.2026-09-19", "digest.2026-09-22"])
    }

    @Test func digestWindowIsSevenDays() {
        let result = plan(tasks: [task(due: d(2026, 9, 16), every: 1)], now: now)
        #expect(result.count == 7)
        #expect(result.last?.id == "digest.2026-09-22")
    }

    @Test func digestFiresAtConfiguredTime() throws {
        let custom = NotificationSettings(isEnabled: true, digestHour: 9, digestMinute: 5)
        let result = plan(tasks: [task(due: d(2026, 9, 17))], now: now, settings: custom)
        let first = try #require(result.first)
        #expect(first.trigger.hour == 9)
        #expect(first.trigger.minute == 5)
        #expect(first.trigger.day == 17)
    }

    @Test func defaultDigestTimeIs0830() throws {
        let result = plan(tasks: [task(due: d(2026, 9, 17))], now: now)
        let first = try #require(result.first)
        #expect(first.trigger.hour == 8)
        #expect(first.trigger.minute == 30)
    }

    @Test func todaysDigestIsSkippedOnceItsTimePassed() {
        let result = plan(tasks: [task(due: d(2026, 9, 16), every: 1)], now: d(2026, 9, 16, 9))
        #expect(result.first?.id == "digest.2026-09-17")
    }

    @Test func bodyCombinesTasksAppointmentsAndShopping() {
        let result = plan(tasks: [task(due: d(2026, 9, 17)), task("Barrer", due: d(2026, 9, 17))],
                          appts: [appt(d(2026, 9, 17, 17, 30))],
                          stock: [product(on: true), product(on: true), product(on: false)],
                          now: now)
        let digest = result.first { $0.id == "digest.2026-09-17" }
        #expect(digest?.body == [tasksText(2), apptsText(1), shopText(2)].joined(separator: " · "))
        #expect(digest?.category == "digest")
    }

    @Test func softDeletedTasksAppointmentsAndProductsAreExcluded() {
        let result = plan(tasks: [task(due: d(2026, 9, 17), deleted: true)],
                          appts: [appt(d(2026, 9, 17, 10), deleted: true)],
                          stock: [product(on: true, deleted: true)], now: now)
        #expect(result.isEmpty)
    }

    @Test func deletedProductIsNotCounted() throws {
        let result = plan(tasks: [task(due: d(2026, 9, 17))],
                          stock: [product(on: true), product(on: true, deleted: true)], now: now)
        let first = try #require(result.first)
        #expect(first.body == [tasksText(1), shopText(1)].joined(separator: " · "))
    }

    @Test func appointmentRemindsAt2000TheEveningBefore() {
        let a = appt(d(2026, 9, 18, 17, 30))
        let result = plan(appts: [a], now: now)
        let reminder = result.first { $0.id == "appt.\(a.id.uuidString)" }
        #expect(reminder != nil)
        #expect(reminder?.trigger.day == 17)
        #expect(reminder?.trigger.hour == 20)
        #expect(reminder?.trigger.minute == 0)
        #expect(reminder?.category == "appointment")
        #expect(reminder?.userInfo["appointmentId"] == a.id.uuidString)
        #expect(reminder?.body.contains("17:30") == true)
        #expect(reminder?.body.contains("Vacuna") == true)
    }

    @Test func cancelledAndDoneAppointmentsAreExcluded() {
        let result = plan(appts: [
            appt(d(2026, 9, 18, 10), status: .cancelled),
            appt(d(2026, 9, 18, 11), status: .done),
        ], now: now)
        #expect(result.isEmpty)
    }

    // Deliberate divergence from the Agenda, which keeps an unfinished-but-elapsed appointment on its day.
    @Test func appointmentEarlierTodayIsNotAnnouncedInTodaysDigest() throws {
        let result = plan(tasks: [task(due: d(2026, 9, 16))],
                          appts: [appt(d(2026, 9, 16, 6))], now: now)
        let first = try #require(result.first)
        #expect(first.id == "digest.2026-09-16")
        #expect(first.body == tasksText(1))
    }

    @Test func appointmentsEarlierTodayAloneProduceNothing() {
        #expect(plan(appts: [appt(d(2026, 9, 16, 6))], now: now).isEmpty)
    }

    @Test func appointmentWithMissingPetIsExcluded() {
        let orphan = appt(d(2026, 9, 18, 10))
        #expect(plan(appts: [orphan], petIDs: [], now: now).isEmpty)
    }

    @Test func spanishCatalogIsWired() throws {
        let path = try #require(Bundle.main.path(forResource: "es", ofType: "lproj"))
        let es = try #require(Bundle(path: path))
        #expect(String(localized: "\(3) tasks", table: "Notifications", bundle: es) == "3 tareas")
        #expect(String(localized: "\(1) tasks", table: "Notifications", bundle: es) == "1 tarea")
        #expect(String(localized: "Today", table: "Notifications", bundle: es) == "Hoy")
    }

    @Test func appointmentWhoseEveHasPassedIsSkipped() {
        let result = plan(appts: [appt(d(2026, 9, 16, 18))], now: now)
        #expect(result.filter { $0.id.hasPrefix("appt.") }.isEmpty)
    }

    @Test func idsAreStableAcrossRuns() {
        let t = [task(due: d(2026, 9, 16), every: 2)]
        let a = [appt(d(2026, 9, 20, 9))]
        #expect(plan(tasks: t, appts: a, now: now) == plan(tasks: t, appts: a, now: now))
    }

    @Test func bothSwitchesOffPlanNothing() {
        let off = NotificationSettings(isEnabled: false, remindersEnabled: false)
        #expect(plan(tasks: [task(due: d(2026, 9, 17))], appts: [appt(d(2026, 9, 20, 9))],
                     now: now, settings: off).isEmpty)
    }

    @Test func digestOffKeepsAppointmentReminders() {
        let result = plan(tasks: [task(due: d(2026, 9, 17))], appts: [appt(d(2026, 9, 20, 9))],
                          now: now, settings: NotificationSettings(isEnabled: false))
        #expect(result.filter { $0.id.hasPrefix("digest.") }.isEmpty)
        #expect(result.filter { $0.id.hasPrefix("appt.") }.count == 1)
    }

    @Test func remindersOffKeepsDigests() {
        let result = plan(tasks: [task(due: d(2026, 9, 17))], appts: [appt(d(2026, 9, 20, 9))],
                          now: now, settings: NotificationSettings(remindersEnabled: false))
        #expect(result.filter { $0.id.hasPrefix("appt.") }.isEmpty)
        #expect(!result.filter { $0.id.hasPrefix("digest.") }.isEmpty)
    }

    @Test func planNeverExceedsSixtyAndDropsFurthestFirst() {
        let appts = (0..<100).map { appt(d(2026, 9, 20, 9).addingTimeInterval(Double($0) * 86_400)) }
        let result = plan(appts: appts, now: now)
        #expect(result.count == 60)
        let keptAppts = appts.enumerated().filter { i, a in result.contains { $0.id == "appt.\(a.id.uuidString)" } }.map(\.offset)
        #expect(keptAppts.contains(0))
        #expect(!keptAppts.contains(99))
        #expect(keptAppts == Array(0..<keptAppts.count))
        let fires = result.compactMap { cal.date(from: $0.trigger) }
        #expect(fires == fires.sorted())
    }

    @Test func springForwardDigestStillFiresAt0830() throws {
        let result = plan(tasks: [task(due: d(2027, 3, 28), every: 1)], now: d(2027, 3, 27, 7))
        let sunday = result.first { $0.id == "digest.2027-03-28" }
        #expect(sunday?.trigger.hour == 8)
        #expect(sunday?.trigger.minute == 30)
        let trigger = try #require(sunday).trigger
        let fire = try #require(cal.date(from: trigger))
        #expect(cal.component(.hour, from: fire) == 8)
        #expect(result.count == 6)
    }

    @Test func fallBackDigestStillFiresAt0830() throws {
        let result = plan(tasks: [task(due: d(2027, 10, 31), every: 1)], now: d(2027, 10, 30, 7))
        let sunday = result.first { $0.id == "digest.2027-10-31" }
        #expect(sunday?.trigger.hour == 8)
        #expect(sunday?.trigger.minute == 30)
        let trigger = try #require(sunday).trigger
        let fire = try #require(cal.date(from: trigger))
        #expect(cal.component(.hour, from: fire) == 8)
        #expect(cal.component(.minute, from: fire) == 30)
    }

    @Test func appointmentEveAcrossDstIsStill2000() {
        let a = appt(d(2027, 3, 28, 12))
        let reminder = plan(appts: [a], now: d(2027, 3, 26, 7)).first
        #expect(reminder?.trigger.day == 27)
        #expect(reminder?.trigger.hour == 20)
    }
}
