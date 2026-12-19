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

- [x] **[HIGH]** Fix saved collection resetting when the save file cannot be fully decoded — Completed: 2026-12-18
  - Type: bug
  - Description: `PlayerCollection.init` in DustBot/DustBot/Collection.swift decodes the save all-or-nothing: `try? JSONDecoder().decode(CollectionState.self, ...)` falls back to `.starting` on any failure, and the next `save()` overwrites the old file. So a save written before a field is added to `CollectionState`, or one holding a colour, room, sticker or model id the app no longer knows, silently resets everything the player has collected. Expected: a save loads everything it still can, and a file that cannot be read at all is kept on disk rather than overwritten. Give `CollectionState` a hand-written `init(from:)` that reads each key with `decodeIfPresent` and falls back to the `.starting` value for a missing key, and decode the owned lists leniently so an unknown raw value is skipped instead of failing the whole file.
  - File: `DustBot/DustBot/Collection.swift`, `DustBot/DustBotTests/CollectionTests.swift`
  - Behavior: the starting items (model 1, charcoal, living room) are always owned after a load; a selected model, colour or room that is missing, unknown or not owned falls back to the starting selection; when the file exists but is not readable JSON, move it aside to `collection.unreadable.json` beside the save (replacing any earlier one) before starting fresh, so the original bytes survive; a missing file still starts fresh with nothing moved.
  - Implementation notes: write the regression tests first in DustBot/DustBotTests/CollectionTests.swift — a save missing the `stickers` key keeps its models, colours and rooms; a save with one unknown colour keeps the known ones; a save whose selected model is not owned loads with model 1 selected; a non-JSON file starts fresh and its bytes are found in `collection.unreadable.json`. Update `unreadableFileStartsFresh` to assert the moved-aside file. The JSON written by `save()` must keep its current key names and stay loadable by this build.
  <!-- id: b3f45114-be93-4a59-ba9a-0b8ae495ce17 -->

- [x] **[MEDIUM]** Play game sound when the phone's silent switch is on — Completed: 2026-12-18
  - Type: feature
  - Description: Nothing sets the app's audio session, so it runs in the default category and every sound is muted by the ring/silent switch; the Build bench is silent on a phone left on silent. Game sound must play regardless of the switch, at the phone's media volume. Set the shared `AVAudioSession` to the `.playback` category and activate it once when the app starts, from DustBot/DustBot/DustBotApp.swift. The snap in `BenchAudio` (DustBot/DustBot/BuildBenchView.swift) uses `AudioServicesPlaySystemSound(1105)`, which always follows the silent switch whatever the session category, so replace it with a short click generated in code and played through `AVAudioEngine` (no audio file added); the spoken part name stays on `AVSpeechSynthesizer`, which follows the app's session.
  - File: `DustBot/DustBot/GameAudio.swift`, `DustBot/DustBot/DustBotApp.swift`, `DustBot/DustBot/BuildBenchView.swift`, `DustBot/DustBotTests/GameAudioTests.swift`
  - Behavior: sound plays with the silent switch on or off; the volume buttons still control it; a failure to set up or start audio never stops play, the game carries on without sound; the snap still comes before the spoken name.
  - Implementation notes: put session setup and the click in one small type in DustBot/DustBot/GameAudio.swift that `BenchAudio` uses, so later screens (the Dock rev-up) play through the same path. Unit-test that setup leaves the session category as `.playback` and that the generated click buffer is non-empty and under half a second long. Do not remove `BenchAudio` or change the Build bench's rules.
  <!-- id: a21ff821-d7a3-4fa6-ab1b-4f4966ad6664 -->

- [x] **[MEDIUM]** Build the Dock screen with one start button and rev-up — Completed: 2026-12-18
  - Type: feature
  - Description: Build the Dock surface: the finished robot (selected model and colour from Collection.swift) sitting on its dock, with one large frosted-glass start button with a dark power icon and no text. Pressing it plays the rev-up sound with a short shake/glow of the robot, ignores further presses while revving, then GameFlow moves to the Camera view as the robot drives off. No mockup exists yet, so keep layout simple and follow the brief's look and feel (real product look: white top, graphite base, teal as the only accent).
  - File: `DustBot/DustBot/DockView.swift`
  <!-- id: 3467f9da-f52a-4a55-9aef-56e608cc40f5 -->

- [x] **[MEDIUM]** Add home world model with fixed-speed driving, bump-turn and cleaning — Completed: 2026-12-18
  - Type: feature
  - Description: Add a renderer-independent model of the home that both the Camera view and the Map view read. HomeWorld.swift holds the floor plan from docs/mockups/map-view.html (living room, kitchen, bedroom, doorways, dock on the living room's left wall), furniture as footprint rectangles (sofa, table, etc.), mess positions, the robot's position and heading, and a grid of cleaned cells. A `tick(dt:)` advances the robot at one fixed gentle speed along the thumb-stick direction or a target route, cleans mess and cells under it, and on bumping a wall or furniture turns the robot away and keeps going — it never stops. Include `route(to:)` grid pathfinding around furniture for tap-to-go and the home button.
  - File: `DustBot/DustBot/HomeWorld.swift`, `DustBot/DustBotTests/HomeWorldTests.swift`
  - Implementation notes: pure Swift with no UI imports; unit-test fixed speed regardless of stick magnitude, bump-turn never leaving speed at zero, mess removal and a route that avoids furniture in DustBot/DustBotTests/HomeWorldTests.swift.
  <!-- id: 7bbd3418-fd1f-4bb4-80ee-2ebc46e1cd24 -->

- [x] **[MEDIUM]** Build the Map view with cleaned trail and touch-to-send routing — Completed: 2026-12-19
  - Type: feature
  - Description: Build the Map view as in docs/mockups/map-view.html, drawn from HomeWorld.swift with SwiftUI Canvas: rooms, doorways and the dock from above, furniture as the same pieces seen in the Camera view, brown dots for remaining mess, a pale band for cleaned cells, and the robot marker. Touching a floor spot sets a teal ring there and a dotted teal route from `route(to:)`, and the robot drives it; a touch on furniture snaps to the nearest reachable floor. Top left, the home button sends the robot back to the dock; top right, a small picture of the camera view returns to the Camera view and steering. Large frosted-glass controls, no text.
  - File: `DustBot/DustBot/MapView.swift`
  <!-- id: f645be70-05d4-422c-a6a4-3dc44e65e8eb -->

- [x] **[LOW]** Move the shared colours into one palette file — Completed: 2026-12-19
  - Type: feature
  - Description: `BuildBenchView.swift`, `DockView.swift` and `MapView.swift` each declare their own private `Color(hex:)` initialiser and their own teal constant, three copies of the same code. Move both into one new file, DustBot/DustBot/Palette.swift, as an internal `Color(hex:)` extension and one shared teal accent, and delete the private copies so every screen reads the same values. Pure refactor: no colour value and nothing on screen changes.
  - File: `DustBot/DustBot/Palette.swift`, `DustBot/DustBot/BuildBenchView.swift`, `DustBot/DustBot/DockView.swift`, `DustBot/DustBot/MapView.swift`
  - Implementation notes: leave colours that are used in only one file where they are. All existing tests must pass unchanged.
  <!-- id: 7514689d-9d44-4f37-801e-f10b8d7b5bb8 -->
