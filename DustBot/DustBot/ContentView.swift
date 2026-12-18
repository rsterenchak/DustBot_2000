//
//  ContentView.swift
//  DustBot
//
//  Created by Robert Sterenchak on 12/17/26.
//

import SwiftUI

/// Shows whichever screen the game flow is on.
///
/// Screens other than the Build bench and the Dock are stand-ins until their own build
/// lands. None shows text: each carries a picture control that leads onward,
/// so no screen is a dead end.
struct ContentView: View {
    @State private var flow = GameFlow()
    @State private var collection = PlayerCollection()

    var body: some View {
        ZStack {
            switch flow.screen {
            case .buildBench:
                BuildBenchView(
                    model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                    onComplete: flow.finishBuild
                )
            case .dock:
                DockView(
                    model: RobotCatalog.model(id: collection.state.selectedModel) ?? RobotCatalog.round,
                    colour: collection.state.selectedColour,
                    onStart: flow.start
                )
            case .camera:
                PlaceholderScreen(symbol: "video") {
                    PictureButton(symbol: "map", label: "Map", action: flow.showMap)
                    PictureButton(symbol: "house", label: "Go home", action: flow.returnHome)
                }
            case .map:
                PlaceholderScreen(symbol: "map") {
                    PictureButton(symbol: "video", label: "Camera", action: flow.showCamera)
                    PictureButton(symbol: "house", label: "Go home", action: flow.returnHome)
                }
            case .homeAgain:
                PlaceholderScreen(symbol: "gift") {
                    PictureButton(symbol: "arrow.forward", label: "Build again", action: flow.finishClean)
                }
            }
        }
    }
}

/// A stand-in screen: a large picture naming the screen, with its controls
/// in a row beneath it.
private struct PlaceholderScreen<Controls: View>: View {
    let symbol: String
    @ViewBuilder let controls: Controls

    var body: some View {
        VStack(spacing: 48) {
            Image(systemName: symbol)
                .font(.system(size: 96))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            HStack(spacing: 40) {
                controls
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A large round button that shows only a picture. The label is spoken by
/// VoiceOver and never drawn.
private struct PictureButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 40, weight: .semibold))
                .frame(width: 96, height: 96)
                .background(.ultraThinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

#Preview(traits: .landscapeLeft) {
    ContentView()
}
