import Testing
import Foundation
@testable import Casita

@MainActor
private final class FakeCenter: NotificationCenterProviding {
    var status: NotificationAuthorization = .authorized
    var pending: [PlannedNotification] = []
    private(set) var added: [PlannedNotification] = []
    private(set) var removedIDs: [String] = []
    private(set) var provisionalRequests = 0

    var callCount: Int { added.count + removedIDs.count }

    func authorizationStatus() async -> NotificationAuthorization { status }
    func requestProvisionalAuthorization() async -> Bool {
        provisionalRequests += 1
        status = .provisional
        return true
    }
    func pendingNotifications() async -> [PlannedNotification] { pending }
    func add(_ notification: PlannedNotification) async {
        added.append(notification)
        pending.removeAll { $0.id == notification.id }
        pending.append(notification)
    }
    func remove(ids: [String]) async {
        removedIDs += ids
        pending.removeAll { ids.contains($0.id) }
    }
}

@Suite("NotificationScheduler") @MainActor struct NotificationSchedulerTests {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Madrid")!
        return c
    }()
    private var now: Date { d(2026, 9, 16, 7) }

    private func d(_ y: Int, _ m: Int, _ day: Int, _ h: Int = 0, _ min: Int = 0) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: day, hour: h, minute: min))!
    }

    private func replan(_ scheduler: NotificationScheduler, tasks: [HouseholdTask] = [],
                        appts: [Appointment] = [], pets: [Pet]) async {
        await scheduler.replan(tasks: tasks, appointments: appts, stockProducts: [], pets: pets,
                               now: now, calendar: cal, settings: NotificationSettings())
    }

    private func pet() -> Pet { Pet(name: "Kira", type: "dog", breed: "") }
    private func appt(_ pet: Pet, at: Date) -> Appointment {
        Appointment(petId: pet.id, date: at, reason: "Vacuna", notes: "", status: .upcoming)
    }

    @Test func unchangedDataMakesNoCalls() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        let tasks = [HouseholdTask(title: "Regar", intervalDays: 0, nextDueDate: d(2026, 9, 17))]
        let appts = [appt(kira, at: d(2026, 9, 18, 10))]
        await replan(scheduler, tasks: tasks, appts: appts, pets: [kira])
        let firstRun = center.callCount
        #expect(firstRun > 0)
        await replan(scheduler, tasks: tasks, appts: appts, pets: [kira])
        #expect(center.callCount == firstRun)
    }

    @Test func deletedAppointmentRemovesItsReminder() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        var a = appt(kira, at: d(2026, 9, 18, 10))
        await replan(scheduler, appts: [a], pets: [kira])
        #expect(center.pending.contains { $0.id == "appt.\(a.id.uuidString)" })
        a.deletedAt = .now
        await replan(scheduler, appts: [a], pets: [kira])
        #expect(center.removedIDs.contains("appt.\(a.id.uuidString)"))
        #expect(!center.pending.contains { $0.id.hasPrefix("appt.") })
    }

    @Test func completedTaskChangesOnlyAffectedDigests() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        let daily = HouseholdTask(title: "Regar", intervalDays: 1, nextDueDate: d(2026, 9, 16))
        let once = HouseholdTask(title: "Basura", intervalDays: 0, nextDueDate: d(2026, 9, 18))
        await replan(scheduler, tasks: [daily, once], pets: [kira])
        let digestsBefore = center.pending.filter { $0.id.hasPrefix("digest.") }.count
        #expect(digestsBefore == 7)
        let before = center.callCount
        var completed = once
        completed.deletedAt = .now
        await replan(scheduler, tasks: [daily, completed], pets: [kira])
        let changed = Array(center.added.dropFirst(before).map(\.id))
        #expect(changed == ["digest.2026-09-18"])
        #expect(center.removedIDs.isEmpty)
    }

    @Test func deletedPetsAppointmentsAreNotScheduled() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        var gone = pet()
        gone.deletedAt = .now
        await replan(scheduler, appts: [appt(gone, at: d(2026, 9, 18, 10))], pets: [gone])
        #expect(center.pending.isEmpty)
    }

    @Test func disabledSchedulerTouchesNothing() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: true)
        let kira = pet()
        await replan(scheduler, appts: [appt(kira, at: d(2026, 9, 18, 10))], pets: [kira])
        #expect(center.callCount == 0)
        #expect(center.provisionalRequests == 0)
    }

    @Test func requestsProvisionalWhenNotDetermined() async {
        let center = FakeCenter()
        center.status = .notDetermined
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        await replan(scheduler, appts: [appt(kira, at: d(2026, 9, 18, 10))], pets: [kira])
        #expect(center.provisionalRequests == 1)
        #expect(!center.pending.isEmpty)
    }

    @Test func deniedSchedulesNothing() async {
        let center = FakeCenter()
        center.status = .denied
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        await replan(scheduler, appts: [appt(kira, at: d(2026, 9, 18, 10))], pets: [kira])
        #expect(center.callCount == 0)
        #expect(center.provisionalRequests == 0)
    }
}
