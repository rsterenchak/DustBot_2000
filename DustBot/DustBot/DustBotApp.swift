//
//  DustBotApp.swift
//  DustBot
//
//  Created by Robert Sterenchak on 12/17/26.
//

import SwiftUI

/// The app's entry point. Its `init` configures the audio session and prepares
/// the haptics before the first screen appears.
@main
struct DustBotApp: App {
    init() {
        GameAudio.configureSession()
        GameHaptics.shared.prepare()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
