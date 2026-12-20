# Robot vacuum game (working title)

## Overview

A robot vacuum game for one player: my 4-year-old son. He loves the robot vacuum at home. He likes knowing where the parts go and putting it together, pressing start and hearing it rev up, watching its camera view, and seeing the overhead map. There is plenty for a kid who loves spaceships and almost nothing for one who loves robot vacuums. This game fills that gap.

He plays on his mom's iPhone, far from me, so nobody who built the game is in the room to help. One play is a loop: build the robot from its parts, start it, drive it around a home to clean, send it back to its dock, and get something new to keep.

The educational part is two things: the names of the robot's parts and where each one goes, and the link between what the robot's camera sees and where the robot is on the map.

It ships to his mom's phone through TestFlight for now, with an App Store release planned later. TestFlight builds stop working 90 days after upload, so a fresh build has to go out before then.

## Goals

- He knows the robot's parts by name and where each one goes, because every play starts with building the robot from its parts.
- Starting the robot feels like the real one at home: one press, then the rev-up before it moves.
- He drives the robot around a home from the robot's own camera view and cleans up the mess he finds.
- He can see on an overhead map where the robot is and where it has cleaned, and can send the robot to a spot by touching the map.
- He can play from opening the app to the end of a clean on his own: no reading, nothing to set up, and never a state he can't get out of himself.
- Each finished clean gives him something new to keep (a room, a part, a robot colour, or a new robot model), and a second play is not a repeat of the first.
- There is more than one model of robot vacuum to build and drive, and he can tell the models apart.

## Surfaces

Every screen is held sideways (landscape).

- **Build bench** — the robot turned over, with dashed outlines where the missing parts go, and a tray of loose parts. He drags any part to its matching outline. It snaps in with a sound and its name spoken aloud. If he pauses, the outline for a part still in the tray glows. The robot on the bench is whichever model he picked, and each model has its own body shape, parts and outlines. As in `docs/mockups/build-bench.html`, which shows model 1 part-way through a build. There are three models to start with. He begins with model 1 and earns the others:
  - **Model 1, round** — a circular body. One side brush, one roller brush, two round mop pads, two wheels. Outlines as in `docs/mockups/build-bench.html`.
  - **Model 2, square front** — flat at the front, round at the back. Two side brushes, twin roller brushes, one wide mop plate, two wheels. Outlines as in `docs/mockups/build-bench-model-2.html`.
  - **Model 3, compact** — a small rounded square. Two side brushes, one roller brush, a dustbin that slots in at the back, two wheels, and no mop. Outlines as in `docs/mockups/build-bench-model-3.html`.
- **Dock** — the finished robot on its dock with one big start button. Pressing it plays the rev-up, then the robot drives off. No mockup yet.
- **Camera view** — the room seen from the robot's eye level. A thumb stick steers. A home button sends the robot back to the dock. A mini map shows progress and opens the Map view. As in `docs/mockups/camera-view.html`.
- **Map view** — the home from above, with the same furniture he sees in the Camera view so he can recognise it. Mess still on the floor is visible, and floor the robot has cleaned shows as a pale trail. Touching a spot sends the robot there along a marked route. A small picture of the camera view switches back to steering. As in `docs/mockups/map-view.html`.
- **Home again** — the robot drives back onto its dock and the new thing he earned is revealed. A parcel sits beside the dock; he taps it and the new thing lifts out. As in `docs/mockups/home-again.html`.
- **Shelf** — everything he has collected. He picks a robot model, a robot colour, or a room to play. No mockup yet.

## Look and feel

Real home. The game looks like a real room seen through the robot's camera, not a cartoon.

- A bright daytime home in natural, muted colours: off-white walls, a wood-grain floor, a grey fabric sofa, light oak furniture, sunlight from the window.
- Objects have realistic shading and soft shadows on the floor.
- The robot looks like a real product: white on top, dark graphite underneath, black rubber wheels, pale grey mop pads, an orange roller brush.
- Controls look like frosted glass with dark icons. Teal is the one accent colour: cleaned floor on the mini map, the hint glow, the chosen spot and its route.
- Parts are told apart by shape more than by colour, so the glowing outline on the Build bench does real work.
- No text on any play screen. Everything is a picture, a sound, or a spoken word.
- Controls are large. The mockups carry the sizes and colours.

## Constraints

- A native iPhone app written in Swift. Landscape only.
- Plays fully offline. No account, no sign-in, and no network use during play.
- No ads, no purchases, and no third-party analytics or tracking. It will be released on the App Store for a young child.
- Nothing in play requires reading.
- From opening the app, he is on the Build bench within two taps. There is no setup or tutorial screen.
- There is no way to fail. Nothing is timed, counted down, or taken away.
- Bumping into furniture turns the robot away. It never stops play.
- The thumb stick sets direction only. The robot moves at one fixed, gentle speed.
- Everything he earns is saved on the phone and is still there the next time he opens the app.
- Every robot model is an original design. Each has the same kinds of parts and behaves like a real robot vacuum, but none uses a real brand's name, logo, product shape, or voice lines.

## Out of scope

- **Spaceships or any space theme.** He loves spaceships, and blending them in was considered and dropped. This is a pure robot vacuum game, because that is the interest nothing else serves.
- **Ways to lose.** No battery dying mid-clean, no damage, no "try again". He should have things to achieve, but it must never feel like he is failing at something.
- **Scores, timers, and star ratings.** Achievements are things he gets to keep, not a grade on how well he cleaned.
- **Locked content he can fail to earn.** New rooms, parts, colours, and robot models always arrive after a clean. They are surprises, not gates.
- **A talking robot with a face and personality.** The robot is a machine like the one at home.
- **Models that clean differently.** For now the models differ in body shape and parts only, and all of them clean the same way. Different abilities, such as a mopping model that leaves a wet trail, were considered and left for later.
- **Ads or purchases.**
- **Anything for parents.** No progress reports, no settings screen, no dashboard.
