# CLAUDE.md

This file is the agent's primary architectural reference for this repository. It is read at the start of every Claude run, both by the in-app Claude assistant (Sonnet) when reasoning about this repo and by Claude Code (Opus) when implementing changes. Keep it current; if it drifts from the actual codebase, the agent's behavior drifts with it.

---

## What this project is

**Project name:** DustBot_2000

**Description:** A robot vacuum game for a four-year-old: build the robot, start it, drive it around a home in a camera view and a map view, and earn something new after every clean.

**Stack:** Swift, built with Xcode for iPhone

**Source directory:** `DustBot/` (the Xcode project; the app's Swift files are in `DustBot/DustBot/`)

**Tests directory:** `DustBot/DustBotTests/`

**Test command:** `bash ./scripts/xcode-test.sh`

**Build command:** `bash ./scripts/xcode-test.sh build`

**Deploys to:** TestFlight (testflight.yml uploads a build after the Test workflow passes on main)

---



## System overview — how the Claude routine works

This repo is wired into a broader automation pipeline. Understanding the pipeline matters because it shapes what kinds of changes Claude can make and how.

**The pipeline at a high level:**
1. A user (typically Robert) opens the Claude assistant in his PWA and authors a TODO entry through chat with Sonnet, or pastes one into `TODO.md` directly via GitHub.
2. The entry injects into this repo's `TODO.md` via the Cloudflare worker `todo-injector-worker`.
3. `claude-run.yml` dispatches automatically on inject, picking up the new entry.
4. Claude Code (Opus, via Max plan) runs in CI, reads the entry, implements the change, runs tests, opens a PR.
5. If tests pass, the PR auto-merges. `deploy.yml` then runs, building and deploying as configured.
6. The PWA's Runs tab tracks the PR's status via localStorage-backed polling.

**Two distinct Claude roles in this pipeline:**
- **Conversational planner (Sonnet, API-billed):** Helps authoring entries in the chat UI. Drafts entries, asks clarifying questions, enumerates cross-cutting concerns for structural UI changes.
- **Agentic builder (Opus, Max-plan):** Runs in CI to implement entries. Reads the codebase autonomously, makes changes, runs tests, opens PRs. Operates inside the `claude-run.yml` workflow.

---

## Repos and the inject registry

The set of repos this routine can act on lives in the Supabase `inject_targets` table, not in the Worker's code. Each row carries `repo`, `file_path` (`TODO.md`), `src_prefix`, `shape`, and `enabled`; the Worker's `resolveTarget` reads the table live, so adding a repo needs no Worker redeploy.

**Recipe for adding a new repo:**
1. Add an `inject_targets` row — in the PWA via **Inject settings → + Add target**. Choose `src_prefix` by where source lives: `src/` for root-level, `subdir/src/` for nested, `""` for files at the repo root. (Onboarding through CI inserts this row for you.)
2. Ensure the GitHub PAT used by the worker has `Contents:write` and `Actions:read+write` scope on the new repo.
3. Add `scripts/gen-src-manifest.js` (or `.cjs` for ESM repos) to the new repo, plus the workflow step that runs it.

**Note on `.cjs` vs `.js`:** Use `.cjs` when the repo's `package.json` has `"type": "module"`. Otherwise use `.js`.

---

## Three context modes for the chat surface

The in-app Claude assistant's chat (Sonnet) gets context through three distinct mechanisms. Each has its own cost profile and trigger:

1. **ACTIVE REPO reframe (cheap):** When the user switches workspaces, the system prompt gets an "ACTIVE REPO" override that retargets Sonnet's framing toward the active repo. Typical input cost: ~1.7k tokens. Triggered by the `body.repo` field on every chat turn.

2. **Attached files (variable cost):** Files the user explicitly loads via the picker, or accepts via the one-tap suggestion chip. Loaded via the `body.attach_files` (manual, 40KB/file cap) or `body.suggested_attach_files` (suggestion-accepted, 20KB/file cap) field. Typical input cost: ~5-25k tokens depending on file count and size.

3. **Iterate seed (heavy):** Sent on turn 1 of an iterate conversation via `body.entry_id`. Loads diff + sliced post-merge code from the PR that shipped the originating entry. Typical input cost: ~12-20k tokens.

---

## Key files in this repo

App source is in `DustBot/DustBot/`. Each screen is split in two: a plain Swift type that holds its rules and can be tested without a screen, and a SwiftUI view that only draws.

**The game's rules (no drawing)**
- `DustBot/DustBot/GameFlow.swift` — which screen is showing and the only moves between screens: entrance → Build bench → Dock → Camera view ⇄ Map view → Home again → Build bench, plus Camera view or Map view → Dock for a clean left part-way from the pause screen, and Dock ⇄ Shelf. Every screen change goes through here.
- `DustBot/DustBot/HomeWorld.swift` — the home and the robot in it: `FloorPlan` (rooms, walls, doorways, closed doors, furniture, dock, mess), driving, bump-and-turn, running along walls while steered, route finding, cleaning, the trip home and the leftover-mess hint. The Camera view, Map view and mini map all read this one model; `FloorPlan.standard` is the only place the home's geometry is written down.
- `DustBot/DustBot/RobotCatalog.swift` — the robot models: body outline, parts and where each part's outline sits.
- `DustBot/DustBot/Collection.swift` — what the player owns and has selected (models, colours, rooms, stickers), the reward order, and saving to a JSON file. Old saves must keep loading.
- `DustBot/DustBot/BuildBench.swift` — the Build bench's rules: which part fits which outline, snapping, the idle hint.
- `DustBot/DustBot/CameraScene.swift` — the Camera view's 3D scene as plain data: solids made from a `FloorPlan`, the camera pose from the robot's position and heading, and the eased view direction. No RealityKit here.

**The screens**
- `DustBot/DustBot/ContentView.swift` — shows the screen the flow is on, owns the one `HomeWorld` for a clean and ticks it, hands out the reward on docking, and drives the cleaning sounds.
- `DustBot/DustBot/EntranceView.swift` — the entrance with the play button; `EntranceLayout` places everything by screen size.
- `DustBot/DustBot/BuildBenchView.swift` — the Build bench: dragging parts onto outlines, the spoken part names.
- `DustBot/DustBot/DockView.swift` — the Dock and its one start button; also `DockArt` and `RobotTopArt`, the floor and the robot from above that other screens reuse.
- `DustBot/DustBot/ShelfView.swift` — the Shelf, everything collected on three boards, where touching an owned robot, colour or room picks it; `ShelfContents` holds what it shows and `ShelfLayout` where each thing sits.
- `DustBot/DustBot/CameraView.swift` — turns `CameraScene` into RealityKit entities in a `RealityView` with a virtual camera.
- `DustBot/DustBot/CameraControls.swift` — the Camera view's thumb stick (`ThumbStick` holds its maths), home button, mini map and bumper.
- `DustBot/DustBot/MapView.swift` — the home from above with touch-to-send; `MapLayout` and `MapTouch` hold the screen-to-home maths, `MapArt` the drawing.
- `DustBot/DustBot/HomeAgainView.swift` — the parcel that opens to show the reward; `ParcelReveal` holds its rules.

**Shared**
- `DustBot/DustBot/GameAudio.swift` — every game sound, generated in code and played through one `AVAudioEngine`: click, rev-up, running hum, wind-down, pick-up, chime, pop.
- `DustBot/DustBot/GameHaptics.swift` — every game vibration: the moments the player causes, the feel of each, the bump limiter, and the prepared system feedback generators.
- `DustBot/DustBot/Palette.swift` — the only `Color(hex:)` and the one accent colour, `accentTeal`.
- `DustBot/DustBot/DustBotApp.swift` — app entry; sets up the audio session.

**Tests** are in `DustBot/DustBotTests/`, one file per rules type (`HomeWorldTests.swift`, `GameFlowTests.swift`, `CollectionTests.swift`, `CameraSceneTests.swift` and so on), written with Swift Testing.

**Pipeline files**: `scripts/xcode-test.sh` builds and tests, `scripts/testflight-upload.sh` archives, signs and uploads, `scripts/ios-config.sh` holds their shared settings.

---

## Conventions for this project

`project.md` is the brief and says what the game is and is not. These are the rules a change must honour that the code does not make obvious.

- **No text on any play screen.** Controls are pictures with a spoken (accessibility) label only. The game's name on the entrance is the one piece of visible text.
- **No way to fail.** No numbers, scores, timers, stars or lives. The dust bin is the one thing that shows how a clean is going; it only fills, and it carries no marks or target. Every clean that ends on the dock earns exactly one new thing, and nothing earned is ever lost.
- **The robot never stops for good and has one speed.** The player chooses direction only. Pausing is the one place it waits, and carrying on resumes exactly where it was.
- **Rules go in a plain type, drawing goes in a view.** Anything that can be checked without a screen (flow, geometry, layout, reveal rules, sound buffers) lives in a type with no SwiftUI drawing in it and gets unit tests. A change that only adds view code for a new rule is incomplete.
- **The UI test target is switched off** in the scheme because app launch is unreliable on the build machine's simulator. Do not switch it back on and do not add UI tests; cover behaviour with unit tests.
- **Do not render the app during a run.** No simulator screenshots and no temporary screens or changes to `DustBotApp.swift` to look at a result. One test run takes about 15 minutes on the build machine and a run is cancelled at 60 (run #30 was lost this way). Check looks through the plain layout and drawing rules in unit tests; the picture is checked on a phone.
- **One home model.** Never write room, wall or furniture positions anywhere but `FloorPlan` in `HomeWorld.swift`; views derive what they draw from it.
- **Colours come from `Palette.swift`.** Teal is the only accent. Do not add a second `Color(hex:)` or another accent.
- **Sound goes through `GameAudio`.** Sounds are generated in code; add an audio file only when an entry asks for one. Sound plays with the silent switch on.
- **Landscape only, iOS 18.0 or later**, and fully offline: no network calls, analytics, accounts, ads or purchases.
- **Adding a Swift file needs no project change.** Files under `DustBot/DustBot/` and `DustBot/DustBotTests/` are picked up from the folder; leave `DustBot/DustBot.xcodeproj` alone unless the entry is about project settings.
- **`docs/mockups/` holds designs for screens not yet built.** Where a mockup and the code disagree about a screen that exists, the code is current.
- **Leave `scripts/` and `.github/` alone** unless the entry is about the pipeline.
- **A run started with the merge gate leaves its pull request open.** The gate starts `test.yml` on the branch and merges only what `.github/merge-gate.json` allows without Robert: screens, the rules types (`Collection.swift` and its save file included) and tests, and `GameAudio.swift` and `GameHaptics.swift` when the entry's `File:` line names them. Any other file that plays a sound or makes a vibration waits for Robert. A visual entry (a `Verify:` line, or a `File:` line naming a file on the `visual` list) has no size limit. An edit to `CLAUDE.md` merges too when the entry's `File:` line names `CLAUDE.md` and it changes no more than 20 lines; a bigger one, or one the entry did not name, waits for Robert. A gate merge starts no Test and no TestFlight upload.

---

## Hard rollback

If a shipped change is bad in a way fix-forward via iterate cannot quickly cure: open the offending PR in GitHub mobile or web, tap **Revert**, merge the revert PR. `deploy.yml` runs automatically and rollback ships in ~2 minutes.

**There is no in-app revert button by design.** ~95% of issues fix-forward cleanly through iterate, and an unused safety button decays. For the ~5% case, the manual revert path above is the answer.

**Warning when reverting via GitHub mobile:** revert ONLY the original feature PR, never a revert PR. Revert PRs share titles with their originals (`Revert "[Claude] feature: X"`), and reverting a revert *re-applies* the original change — easy to do by mistake at a glance.

---

## Worker location and routes

`todo-injector-worker` is a separate repo (not part of this one). It's deployed via `npm run deploy` (Wrangler).

**Routes the worker exposes:**
- `inject` — write an entry to `TODO.md`
- `dispatch` — start the `claude-run.yml` workflow
- `status` — poll a workflow run by `correlation_id`
- `read` — read `TODO.md`
- `chat` — Sonnet proxy; accepts `messages`, `entry_id`, `attach_files`, `suggested_attach_files`, `repo`, `telemetry`
- `resolve` — find a merged PR by its `<!-- id: ... -->` marker

**Important:** SYSTEM_PROMPT and ITERATE_PREAMBLE live in the worker, NOT in this repo. Changes to chat behavior require editing and redeploying the worker, not the repo.

---

## Instrumentation & operating lessons

The build relies on a few verification habits worth knowing:

1. **`npx wrangler tail`** shows per-turn chat usage as `chat usage { iterate_seed: true|false, input_tokens, output_tokens, suggested_count }`. Healthy iterate-seed turn is ~12-20k tokens; follow-ups ~1-2k.
2. **DevTools console** for service worker state:
   ```js
   navigator.serviceWorker.getRegistration().then(r => console.log({
     waiting: !!r.waiting,
     installing: !!r.installing,
     active: r.active?.scriptURL
   }))
   ```
3. **View-source on live HTML** to verify content-hashed bundle filenames (proves SW revisions on each deploy, prevents the "byte-identical SW" stale-cache trap).
4. **Probe-injection into `todoapp_claudeRuns`** localStorage for testing reconcile logic.

**Operating principle: "Green Shipped status + a changelog entry is NOT proof a fix worked — only behavior on real data is. Always instrument, never trust the surface."**

Specifically: retroactive promotion and run dedup both have regression tests because the "no-op pattern" (agent ships an entry without doing the real work, but tests pass because they're too loose) shipped once. We don't trust ourselves to catch it by code review alone.

---

## Cross-cutting verification discipline for structural UI changes

When describing a UI move/relocate/restructure in chat, the system prompt instructs the chat agent (Sonnet) to lead with **proactive enumeration** of cross-cutting concerns BEFORE drafting an entry. The categories Sonnet enumerates:

1. Direct behaviors on the element (listeners, state reads, ARIA wiring)
2. Paired UI (popovers, dropdowns, menus that appear *near* the element — they have a spatial contract)
3. Mount-path-registered behaviors (listeners set up during the element's old parent's build function — they silently don't fire after a move)
4. DOM-traversal dependencies (queries from the element's old parent or siblings)
5. Architectural role conflations (elements that are both display and control)

**User's role in the flow:** Verify the enumeration is complete, add anything Sonnet missed from local knowledge, confirm. Outcome: defensive entries with explicit, verifiable acceptance criteria.

**Failure modes this defends against:** structural moves of UI elements that silently break load-bearing flows (e.g. the workspace pill move that broke injection by detaching state wiring; the file picker button move that orphaned its panel at the old location; the file picker panel move that lost its outside-click listener). After the prompt addition, subsequent structural moves shipped clean because their entries named these concerns as explicit acceptance criteria.

---

## Entry format

Entries in `TODO.md` follow a strict format because an automated parser reads them:
```
- [ ] **[PRIORITY]** Imperative verb + specific change
  - Type: bug | feature
  - Description: 2-4 concrete sentences — what's wrong or what to build, expected behavior, likely code locations.
  - File: `DustBot/DustBot/HomeWorld.swift`, `DustBot/DustBotTests/HomeWorldTests.swift`
  - Completed: YYYY-MM-DD (PR #<number>)
```

**Priority levels:**
- `**[HIGH]**` — broken functionality, blocking
- `**[MEDIUM]**` — noticeable UX issue or moderate feature (the common case)
- `**[LOW]**` — cosmetic / nice-to-have

**Critical format rules:**
- Priority MUST be inside literal square brackets within bold markers: `**[HIGH]**`, NOT `**HIGH**`. A non-bracketed priority is a parse failure — the parser silently downgrades to MEDIUM.
- File paths MUST be full repo-relative paths, never bare filenames.
- Title is always imperative and specific (e.g. "Fix font size growing after deletion"), never a noun phrase.

---

## Placeholder text

- This rule applies to user-facing display prose only. Code comments are NOT
  placeholder text — they are always real, meaningful, and written per
  `commenting-style.md`, regardless of length. Never lorem-ipsum a comment.
- Any generated display prose longer than one sentence (page copy, section
  descriptions, marketing text, sample paragraphs, about/intro blocks) must be
  lorem ipsum, not real content.
- Rationale: real copy is authored manually and swapped in at will later.
  Agent-written prose creates review burden and risks shipping unvetted wording.
  Do not "improve" lorem ipsum blocks into real text — that is a regression,
  not a fix.
- Exception: single-sentence display strings stay real and meaningful — labels,
  buttons, headings, nav items, alt text, error messages, form hints, table
  headers.
- Exception: `codetour.json` and `codebook.json` are authored explanations of
  this codebase — tour step `why` text, recap cards and chapter paragraphs are
  real prose that describes the real code, never lorem ipsum. They are read in
  the Structure and Understanding tabs, and a placeholder there is a bug. Every
  backticked name in them must resolve: `scripts/gen-src-manifest.js` validates
  them on each run and flags a chapter stale when one stops resolving, so when a
  change renames or moves code they anchor to, update them in the same PR.
- On coursework repos: lorem ipsum is a build-time convention only. Real content
  must be swapped in before submission — evaluators grade the copy. Treat the
  swap as a mandatory pre-submission step.
- No AI/LLM references in shipped artifacts: comments, display text, HTML
  meta/tags, file headers, and docs must never mention Claude, AI, LLMs,
  "generated," or assistant tooling. The code reads as human-authored, full
  stop. (TODO.md and workflow files under `.github/` are pipeline plumbing,
  not shipped artifacts — this rule does not apply to them.)

---

## Operating principles worth banking

**Don't pre-add prompt clauses for hypothetical failures.** Add them when a specific pattern bites and add only what would catch that specific pattern. Pre-adding clauses produces prompt bloat that degrades response quality.

**Adjacent UI changes always look guilty when behavior shifts.** Verify the actual cause before assuming a recent move broke something — workflow gaps and timing coincidences look identical to regressions from the outside.

**Symmetric round-trips matter.** UTF-8 safety on one half of a read/write round trip is worse than no UTF-8 handling — lopsided correctness compounds invisibly. (See: the encoding bug that bloated TODO.md exponentially because read-side `atob` was Latin-1 while write-side `TextEncoder` was UTF-8.)

**Self-report of own context is unreliable.** Trust observable instruments (`wrangler tail` token counts, actual diff content, real behavior on real data) over claims about what context was used.

**Each prompt clause is earned by observed failures, not hypothesized ones.** When a clause is added, it includes a concrete past failure as a motivating example. This prevents the prompt from drifting into checklist soup.
