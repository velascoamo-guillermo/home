#if os(iOS)
import AppIntents
import Testing
@testable import Casita

@Suite @MainActor struct IOSAppStateTests {
    @Test("UI-test mode uses the isolated, sync-free store")
    func uiTestingStore() {
        let state = IOSAppState(uiTesting: true)
        #expect(state.store.syncEnabled == false)
        #expect(state.store.localURLOverride != nil)
    }

    @Test("the notification responder is wired outside UI tests and absent inside them")
    func responderWiring() {
        #expect(IOSAppState(uiTesting: true).notificationResponder == nil)
        #expect(IOSAppState(uiTesting: false).notificationResponder != nil)
    }

    @Test("registration provides the exact instance it was given")
    func dependencyRegistered() throws {
        var captured: AppDependencyRegistration.Provider?
        let store = SupabaseStore.makeTest()
        AppDependencyRegistration.register(store) { captured = $0 }
        let provider = try #require(captured)
        #expect(provider() === store)
        #expect(provider() !== SupabaseStore.makeTest())
    }

    @Test("the default sink registers with the shared manager without trapping")
    func defaultSinkRegisters() {
        AppDependencyRegistration.register(SupabaseStore.makeTest())
    }
}
#endif
