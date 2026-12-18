# TODO LIST

- [x] **[MEDIUM]** Add landscape-only game flow shell that opens on the Build bench — Completed: 2026-12-18
  - Type: feature
  - Description: Replace the template ContentView with a game flow that steps Build bench -> Dock -> Camera view (with Map view toggle) -> Home again -> back to the Build bench, and lock the app to landscape. Add a `GameFlow` observable in DustBot/DustBot/GameFlow.swift holding the current screen as an enum, with each screen as a placeholder view until its own entry builds it; ContentView switches on it. Set INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone (and _iPad) in DustBot/DustBot.xcodeproj/project.xcproj to landscape left/right only — portrait is currently enabled. The app must open straight onto the Build bench with no setup or tutorial screen, and no screen may show text.
  - File: `DustBot/DustBot/DustBotApp.swift`, `DustBot/DustBot/ContentView.swift`, `DustBot/DustBot/GameFlow.swift`, `DustBot/DustBot.xcodeproj/project.xcproj`, `DustBot/DustBotTests/GameFlowTests.swift`
  - Behavior: transitions are driven by GameFlow methods (e.g. `finishBuild()`, `start()`, `showMap()`, `showCamera()`, `returnHome()`, `finishClean()`), never by text buttons; no transition can strand the player — every screen has a picture control leading onward.
  - Implementation notes: unit-test the transition table in DustBot/DustBotTests/GameFlowTests.swift.
  <!-- id: 319e0736-08bc-403d-8645-9eacd7d8b894 -->

- [x] **[MEDIUM]** Add robot model catalog and saved collection with reward picker — Completed: 2026-12-18
  - Type: feature
  - Description: Add a data model for the three robot models and what the player has collected, saved on the phone. RobotCatalog.swift defines `RobotModel` (id, body shape: round / squareFront / compact) and its `RobotPart` list (kind: sideBrush, rollerBrush, mopPad, mopPlate, wheel, dustbin; spoken name; outline position on the bench) for model 1 round (1 side brush, 1 roller brush, 2 mop pads, 2 wheels), model 2 square front (2 side brushes, twin roller brushes, 1 mop plate, 2 wheels) and model 3 compact (2 side brushes, 1 roller brush, 1 dustbin, 2 wheels, no mop), with outline positions taken from docs/mockups/build-bench.html, build-bench-model-2.html and build-bench-model-3.html. Collection.swift holds the unlocked models, colours and rooms plus the current selection, starts with model 1 only, persists as Codable JSON in Application Support, and exposes `awardNext()` which always grants something not yet owned after a clean.
  - File: `DustBot/DustBot/RobotCatalog.swift`, `DustBot/DustBot/Collection.swift`, `DustBot/DustBotTests/CollectionTests.swift`
  - Behavior: rewards are never lost or taken away; `awardNext()` never fails or returns nothing while unowned items remain, and once all are owned it still returns a cosmetic item so a clean always ends with a reveal.
  - Implementation notes: no network, no accounts; test save/load round-trip and that `awardNext()` never repeats an owned item in DustBot/DustBotTests/CollectionTests.swift.
  <!-- id: 649e9db7-d3fa-40d3-ac0d-9d676b62d9ab -->
