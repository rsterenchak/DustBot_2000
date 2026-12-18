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

- [x] **[MEDIUM]** Build the Build bench with drag-to-outline, snap sound and hint glow — Completed: 2026-12-18
  - Type: feature
  - Description: Build the Build bench surface as in docs/mockups/build-bench.html: the selected robot turned over on a round mat on the left with a dashed outline per missing part, and a frosted-glass tray of loose parts on the right. He drags any part onto its matching outline (matched by `RobotPart.kind` from RobotCatalog.swift, so either wheel fits either wheel outline); a correct drop snaps in with a sound and the part's name spoken, a wrong or short drop floats the part back to the tray with no penalty. After a few seconds without a drag, the outline for one part still in the tray glows teal; once every part is placed, GameFlow advances to the Dock. Logic (placement state, matching, hint choice) lives in BuildBench.swift and is unit-tested; the view draws body shape and outlines from the catalog so models 2 and 3 work without new views.
  - File: `DustBot/DustBot/BuildBenchView.swift`, `DustBot/DustBot/BuildBench.swift`, `DustBot/DustBotTests/BuildBenchTests.swift`
  - Out of scope: no text, counters, timers or 'wrong' sounds; audio goes through one small player type so the voice source can be swapped per the open audio question.
  <!-- id: 30790781-e06a-438c-8bfe-4ef7e2ff6832 -->
