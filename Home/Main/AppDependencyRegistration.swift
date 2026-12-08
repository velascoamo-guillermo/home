import AppIntents

enum AppDependencyRegistration {
    typealias Provider = @Sendable () -> SupabaseStore

    /// `AppDependency.wrappedValue` traps outside an intent's perform flow, so tests observe the
    /// provider through `sink` instead of resolving it from the manager.
    static func register(
        _ store: SupabaseStore,
        sink: (@escaping Provider) -> Void = { provider in
            AppDependencyManager.shared.add(dependency: provider())
        }
    ) {
        sink { store }
    }
}
