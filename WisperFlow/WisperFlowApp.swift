//
//  WisperFlowApp.swift
//  WisperFlow
//
//  Created by Максим Макаров on 22.01.2026.
//

import SwiftUI

@main
struct WisperFlowApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            MainView()
                .environment(appState)
        }
        .windowStyle(.automatic)
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        Settings {
            SettingsView()
                .environment(appState)
        }
    }
}
