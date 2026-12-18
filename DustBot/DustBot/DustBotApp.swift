//
//  DustBotApp.swift
//  DustBot
//
//  Created by Robert Sterenchak on 12/17/26.
//

import SwiftUI

@main
struct DustBotApp: App {
    init() {
        GameAudio.configureSession()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
