import Foundation

func spanish(_ resource: LocalizedStringResource) -> String {
    var resource = resource
    resource.locale = Locale(identifier: "es")
    return String(localized: resource)
}
