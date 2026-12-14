import Testing
import Foundation
@testable import Casita

@Suite("NotificationPreferences") @MainActor struct NotificationPreferencesTests {
    private func defaults() -> UserDefaults {
        UserDefaults(suiteName: "prefs-\(UUID().uuidString)")!
    }

    private func make(_ center: FakeCenter, _ defaults: UserDefaults) -> NotificationPreferences {
        NotificationPreferences(defaults: defaults, center: center)
    }

    @Test func defaultsMatchTheSpike() {
        let prefs = make(FakeCenter(), defaults())
        #expect(prefs.digestEnabled)
        #expect(prefs.remindersEnabled)
        #expect(prefs.settings == NotificationSettings(isEnabled: true, remindersEnabled: true, digestHour: 8, digestMinute: 30))
    }

    @Test func settingsPersistAcrossInstances() async {
        let d = defaults()
        let prefs = make(FakeCenter(), d)
        await prefs.setDigestEnabled(false)
        await prefs.setRemindersEnabled(false)
        await prefs.setDigestTime(hour: 7, minute: 5)
        let reloaded = make(FakeCenter(), d)
        #expect(reloaded.settings == NotificationSettings(isEnabled: false, remindersEnabled: false, digestHour: 7, digestMinute: 5))
    }

    @Test func turningOnWhileProvisionalRequestsFullAuthorization() async {
        let center = FakeCenter()
        center.status = .provisional
        let prefs = make(center, defaults())
        await prefs.setDigestEnabled(false)
        await prefs.setDigestEnabled(true)
        #expect(center.fullRequests == 1)
        #expect(prefs.authorization == .authorized)
    }

    @Test func turningOnWhileNotDeterminedRequestsFullAuthorization() async {
        let center = FakeCenter()
        center.status = .notDetermined
        let prefs = make(center, defaults())
        await prefs.setRemindersEnabled(false)
        await prefs.setRemindersEnabled(true)
        #expect(center.fullRequests == 1)
    }

    @Test func turningOnWhileAuthorizedOrDeniedDoesNotPrompt() async {
        for status in [NotificationAuthorization.authorized, .denied] {
            let center = FakeCenter()
            center.status = status
            let prefs = make(center, defaults())
            await prefs.setDigestEnabled(false)
            await prefs.setDigestEnabled(true)
            #expect(center.fullRequests == 0)
            #expect(prefs.authorization == status)
        }
    }

    @Test func turningOffNeverPrompts() async {
        let center = FakeCenter()
        center.status = .provisional
        let prefs = make(center, defaults())
        await prefs.setDigestEnabled(false)
        #expect(center.fullRequests == 0)
    }

    @Test func everyChangeTriggersAReplan() async {
        let prefs = make(FakeCenter(), defaults())
        var replans = 0
        prefs.onChange = { replans += 1 }
        await prefs.setDigestEnabled(false)
        await prefs.setRemindersEnabled(false)
        await prefs.setDigestTime(hour: 9, minute: 0)
        #expect(replans == 3)
    }

    @Test func replanSeesTheNewSettingsAlready() async {
        let prefs = make(FakeCenter(), defaults())
        var seen: [NotificationSettings] = []
        prefs.onChange = { seen.append(prefs.settings) }
        await prefs.setDigestTime(hour: 9, minute: 15)
        await prefs.setDigestEnabled(false)
        #expect(seen.first == NotificationSettings(isEnabled: true, remindersEnabled: true, digestHour: 9, digestMinute: 15))
        #expect(seen.last?.isEnabled == false)
    }

    @Test func cardShowsForProvisionalAndNotDeterminedOnly() async {
        for (status, shows) in [(NotificationAuthorization.notDetermined, true), (.provisional, true),
                                (.authorized, false), (.denied, false)] {
            let center = FakeCenter()
            center.status = status
            let prefs = make(center, defaults())
            await prefs.refreshAuthorization()
            #expect(prefs.showsDigestCard == shows)
        }
    }

    @Test func dismissedCardStaysHiddenAfterRelaunch() async {
        let d = defaults()
        let center = FakeCenter()
        center.status = .provisional
        let prefs = make(center, d)
        await prefs.refreshAuthorization()
        #expect(prefs.showsDigestCard)
        prefs.dismissDigestCard()
        #expect(!prefs.showsDigestCard)
        let relaunched = make(center, d)
        await relaunched.refreshAuthorization()
        #expect(!relaunched.showsDigestCard)
    }

    @Test func acceptingTheCardEnablesDigestUpgradesAndHidesIt() async {
        let d = defaults()
        let center = FakeCenter()
        center.status = .provisional
        let prefs = make(center, d)
        await prefs.setDigestEnabled(false)
        await prefs.refreshAuthorization()
        await prefs.acceptDigestCard()
        #expect(prefs.digestEnabled)
        #expect(center.fullRequests == 1)
        #expect(!prefs.showsDigestCard)
        let relaunched = make(FakeCenter(), d)
        #expect(!relaunched.showsDigestCard)
    }
}
