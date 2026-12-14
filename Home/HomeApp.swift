//
//  HomeApp.swift
//  Home
//
//  Created by Guillermo Velasco on 15/5/26.
//

import SwiftUI

@main
struct HomeApp: App {
    #if os(macOS)
    @State private var app: MacAppState
    #else
    @State private var app: IOSAppState
    #endif

    init() {
        #if os(macOS)
        let state = MacAppState()
        #else
        let state = IOSAppState()
        #endif
        _app = State(initialValue: state)
        AppDependencyRegistration.register(state.store)
        #if os(iOS)
        state.installNotificationHandling()
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        MacScenes(app: app)
        #else
        WindowGroup {
            ContentView()
                .environment(app.store)
                .environment(app.calendarFeed)
                .environment(app.notificationPreferences)
        }
        #endif
    }
}
