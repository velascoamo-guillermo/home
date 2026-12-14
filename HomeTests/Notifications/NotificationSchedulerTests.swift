import Testing
import Foundation
@testable import Casita

@MainActor
final class FakeCenter: NotificationCenterProviding {
    var status: NotificationAuthorization = .authorized
    var pending: [PlannedNotification] = []
    private(set) var added: [PlannedNotification] = []
    private(set) var removedIDs: [String] = []
    private(set) var provisionalRequests = 0
    private(set) var fullRequests = 0
    var grantsFull = true
    /// When set, the next `pendingNotifications()` call suspends until `releaseGate()`.
    var gatesNextPendingRead = false
    private(set) var isGateHeld = false
    private var gate: CheckedContinuation<Void, Never>?

    func releaseGate() {
        gate?.resume()
        gate = nil
        isGateHeld = false
    }

    var callCount: Int { added.count + removedIDs.count }

    func authorizationStatus() async -> NotificationAuthorization { status }
    func requestProvisionalAuthorization() async -> Bool {
        provisionalRequests += 1
        status = .provisional
        return true
    }
    func requestAuthorization() async -> Bool {
        fullRequests += 1
        if grantsFull { status = .authorized }
        return grantsFull
    }
    func pendingNotifications() async -> [PlannedNotification] {
        let snapshot = pending
        if gatesNextPendingRead {
            gatesNextPendingRead = false
            isGateHeld = true
            await withCheckedContinuation { gate = $0 }
        }
        return snapshot
    }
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

    @Test func deniedRemovesStalePendingButAddsNothing() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        let a = appt(kira, at: d(2026, 9, 18, 10))
        await replan(scheduler, appts: [a], pets: [kira])
        #expect(!center.pending.isEmpty)
        center.status = .denied
        let b = appt(kira, at: d(2026, 9, 19, 10))
        let addsBefore = center.added.count
        await replan(scheduler, appts: [b], pets: [kira])
        #expect(!center.pending.contains { $0.id == "appt.\(a.id.uuidString)" })
        #expect(center.added.count == addsBefore)
    }

    @Test func overlappingReplansEndAtTheLatestPlan() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        let a = appt(kira, at: d(2026, 9, 18, 10))
        let b = appt(kira, at: d(2026, 9, 19, 10))
        center.gatesNextPendingRead = true
        let first = Task { await replan(scheduler, appts: [a], pets: [kira]) }
        while !center.isGateHeld { await Task.yield() }
        let second = Task { await replan(scheduler, appts: [b], pets: [kira]) }
        for _ in 0..<50 { await Task.yield() }
        center.releaseGate()
        await first.value
        await second.value
        #expect(center.pending.filter { $0.id.hasPrefix("appt.") }.map(\.id) == ["appt.\(b.id.uuidString)"])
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

    @Test func disablingDigestRemovesEveryDigestImmediately() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        let tasks = [HouseholdTask(title: "Regar", intervalDays: 1, nextDueDate: d(2026, 9, 16))]
        let appts = [appt(kira, at: d(2026, 9, 18, 10))]
        await replan(scheduler, tasks: tasks, appts: appts, pets: [kira])
        #expect(center.pending.filter { $0.id.hasPrefix("digest.") }.count == 7)
        await scheduler.replan(tasks: tasks, appointments: appts, stockProducts: [], pets: [kira], now: now,
                               calendar: cal, settings: NotificationSettings(isEnabled: false))
        #expect(!center.pending.contains { $0.id.hasPrefix("digest.") })
        #expect(center.pending.contains { $0.id.hasPrefix("appt.") })
    }

    @Test func disablingRemindersKeepsDigestsAndRemovesAppointmentEves() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        let tasks = [HouseholdTask(title: "Regar", intervalDays: 1, nextDueDate: d(2026, 9, 16))]
        let appts = [appt(kira, at: d(2026, 9, 18, 10))]
        await replan(scheduler, tasks: tasks, appts: appts, pets: [kira])
        await scheduler.replan(tasks: tasks, appointments: appts, stockProducts: [], pets: [kira], now: now,
                               calendar: cal, settings: NotificationSettings(remindersEnabled: false))
        #expect(!center.pending.contains { $0.id.hasPrefix("appt.") })
        #expect(center.pending.filter { $0.id.hasPrefix("digest.") }.count == 7)
    }

    @Test func changingTheTimeReplansEveryDigest() async {
        let center = FakeCenter()
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        let kira = pet()
        let tasks = [HouseholdTask(title: "Regar", intervalDays: 1, nextDueDate: d(2026, 9, 16))]
        await replan(scheduler, tasks: tasks, pets: [kira])
        await scheduler.replan(tasks: tasks, appointments: [], stockProducts: [], pets: [kira], now: now,
                               calendar: cal, settings: NotificationSettings(digestHour: 9, digestMinute: 15))
        let digests = center.pending.filter { $0.id.hasPrefix("digest.") }
        #expect(digests.count == 7)
        #expect(digests.allSatisfy { $0.trigger.hour == 9 && $0.trigger.minute == 15 })
    }

    @Test func disablingEverythingNeverPromptsForPermission() async {
        let center = FakeCenter()
        center.status = .notDetermined
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        await scheduler.replan(tasks: [], appointments: [], stockProducts: [], pets: [], now: now, calendar: cal,
                               settings: NotificationSettings(isEnabled: false, remindersEnabled: false))
        #expect(center.provisionalRequests == 0)
    }

    @Test func deniedStillRemovesPendingWhenEverythingIsOff() async {
        let center = FakeCenter()
        center.status = .denied
        center.pending = [PlannedNotification(id: "digest.2026-09-17", title: "t", body: "b",
                                              trigger: DateComponents(hour: 8), category: nil, userInfo: [:])]
        let scheduler = NotificationScheduler(center: center, isDisabled: false)
        await scheduler.replan(tasks: [], appointments: [], stockProducts: [], pets: [], now: now, calendar: cal,
                               settings: NotificationSettings(isEnabled: false, remindersEnabled: false))
        #expect(center.pending.isEmpty)
    }
}
