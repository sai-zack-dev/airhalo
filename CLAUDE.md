# AirHalo

A macOS menu bar app that turns your webcam into a mouse and trackpad: hand tracking
(Apple Vision) → gesture "brain" → real pointer, click, scroll and shortcut events.

## Rules

### 1. Code: clean, small, no repetition
- Write the least code that does the job well. Delete before you add.
- DRY: never copy-paste logic. If two places need it, share it (a function, a type, a
  table of data). Example: gestures shown in onboarding and the tutorial come from one list.
- Optimise the hot path: everything per camera frame (Pipeline, GestureEngine) must stay
  cheap. No allocations or UI work per frame that aren't needed.
- Keep the brain (`Packages/AirHaloBrain`) Foundation-only, so it stays portable. Every
  gesture threshold lives in `BrainSettings`.
- New gesture behaviour gets a test in `BrainTests.swift` (use `SyntheticHand` / `Session`).
- Before finishing: `make test` passes and `make build` succeeds.

### 2. Git: only sai-zack-dev
- Commit and push only as **sai-zack-dev** (already the repo's git user). Never use,
  configure or push with any other GitHub account.
- **Never add Claude (or anyone else) as co-author.** No `Co-Authored-By:` lines and no
  "Generated with Claude" lines in commits or pull requests.

### 3. Explaining to the owner
- The owner is a beginner / non-technical product owner. Explain in plain language: what
  changed, what they will see, and how to try it.
- Avoid jargon. If a technical word is needed, say what it means in a few words.
- Short is better: a few bullet points, not essays.

## Commands
```bash
make test    # gesture brain unit tests (fast, no Xcode project needed)
make build   # generate the Xcode project (XcodeGen) and build the app
make run     # build, quit the running copy, launch
make signing # one-time: stable signature so macOS remembers Accessibility permission
```
The `.xcodeproj` is generated from `project.yml`. Don't edit or commit it.

## Map
- `Packages/AirHaloBrain/` — gesture rules: `HandFrame` (21 points per hand) in,
  `Command`s + `HaloState` out. Rules table in its `README.md`; keep it up to date.
- `AirHalo/Pipeline/` — camera → Vision → brain, on one background queue.
- `AirHalo/Input/` — turns commands into macOS events (`EventInjector`), hotkey, auto-pause.
- `AirHalo/Overlay/` — floating panels: the halo cursor and the corner camera preview.
- `AirHalo/UI/` — menu, settings, onboarding, tutorial, debug windows (SwiftUI).
- `AirHalo/App/` — `AppDelegate` wires everything; `AppModel` is UI state + saved settings.
- `ROADMAP.md` — future feature ideas (not built yet). Add new ideas there.
