# TODO LIST

- [x] **[MEDIUM]** Add landscape-only game flow shell that opens on the Build bench — Completed: 2026-12-18
  - Type: feature
  - Description: Replace the template ContentView with a game flow that steps Build bench -> Dock -> Camera view (with Map view toggle) -> Home again -> back to the Build bench, and lock the app to landscape. Add a `GameFlow` observable in DustBot/DustBot/GameFlow.swift holding the current screen as an enum, with each screen as a placeholder view until its own entry builds it; ContentView switches on it. Set INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone (and _iPad) in DustBot/DustBot.xcodeproj/project.xcproj to landscape left/right only — portrait is currently enabled. The app must open straight onto the Build bench with no setup or tutorial screen, and no screen may show text.
  - File: `DustBot/DustBot/DustBotApp.swift`, `DustBot/DustBot/ContentView.swift`, `DustBot/DustBot/GameFlow.swift`, `DustBot/DustBot.xcodeproj/project.xcproj`, `DustBot/DustBotTests/GameFlowTests.swift`
  - Behavior: transitions are driven by GameFlow methods (e.g. `finishBuild()`, `start()`, `showMap()`, `showCamera()`, `returnHome()`, `finishClean()`), never by text buttons; no transition can strand the player — every screen has a picture control leading onward.
  - Implementation notes: unit-test the transition table in DustBot/DustBotTests/GameFlowTests.swift.
  <!-- id: 319e0736-08bc-403d-8645-9eacd7d8b894 -->
