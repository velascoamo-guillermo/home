import Testing
import Foundation
@testable import Casita

@Suite("SystemSettingsURL") @MainActor struct SystemSettingsURLTests {

    @Test("calendar privacy URL targets the platform's settings surface")
    func calendarPrivacy() throws {
        let url = try #require(SystemSettingsURL.calendarPrivacy)
        #if os(macOS)
        #expect(url.scheme == "x-apple.systempreferences")
        #expect(url.absoluteString.hasSuffix("?Privacy_Calendars"))
        #else
        #expect(url.absoluteString == "app-settings:")
        #endif
    }

    @Test("button title names the settings app people will land in")
    func buttonTitle() {
        #if os(macOS)
        #expect(resolved(in: "en") == "Open System Settings")
        #else
        #expect(resolved(in: "en") == "Open Settings")
        #endif
    }

    @Test("button title is localized in Spanish")
    func buttonTitleSpanish() {
        #if os(macOS)
        #expect(resolved(in: "es") == "Abrir Ajustes del Sistema")
        #else
        #expect(resolved(in: "es") == "Abrir Ajustes")
        #endif
    }

    private func resolved(in identifier: String) -> String {
        var resource = SystemSettingsURL.openButtonTitle
        resource.locale = Locale(identifier: identifier)
        return String(localized: resource)
    }
}
