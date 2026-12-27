# The iPhone and iPad app

A library, a game full screen, and saves that last. The core runs as
WebAssembly in a web view, the only place iOS lets an app make machine code;
how that works, and what it cost to find out, is in `core/docs/wasm-port.md`.

## Building

```
EMSDK=<emsdk folder> ios/build.sh                    # for the simulator
EMSDK=<emsdk folder> TEAM=<team id> ios/build.sh device
```

Needs Xcode, xcodegen, CMake, Ninja and Emscripten. It builds the core, makes
the Xcode project from `ios/project.yml` and builds the app, all in `build/`
(git-ignored), and prints where the app is. It installs nothing:

```
xcrun devicectl device install app --device <id> build/ios/dd/Build/Products/Release-iphoneos/nagori3k.app
```

## How it is put together

| | |
|---|---|
| `App/NagoriApp.swift` | the app, and landscape while a game is on |
| `App/Library.swift`, `LibraryView.swift` | the games in Documents; adding and deleting; the grid |
| `App/BoxArt.swift` | cover art, by the Mac and Android apps' rule |
| `App/Timing.swift` | **processor speed and frame limit for each game: change them here, nowhere else**; below it the same for the controls: spinner or not, sensitivity, weight |
| `App/GameSession.swift`, `GameView.swift` | one run of one game: web view, pausing, saves; the pause menu |
| `App/GameServer.swift` | the server on 127.0.0.1 that the page comes from |
| `App/Saves.swift` | the saves on disk |
| `App/Automation.swift` | launch arguments for measured runs; does nothing without them |
| `web/` | the page: `game.js` (canvas, sound, handing over saves) and `touch.js` (the controls) |
| `UITests/`, `test.sh` | goes through the app by its buttons, in the simulator |
| `test-touch.sh` | compares `touch.js` with Android's `TouchControls.kt` |

- **A game's life.** Tapping a tile makes a `GameSession`: it reads the game's
  saves, opens a server on a free port and loads the page, which starts the
  core. Ending it closes the server and lets go of the web view; the web
  process, and the game's 300 MB with it, goes too. The next game gets a new one.
- **The server** looks a request up in a table of seven paths (page, two scripts, the
  core's two files, `config.json`, the disc image). Nothing in a request ever
  becomes part of a file name.
- **Saves.** The core writes to `/saves`, which in the page is only memory. The
  saves go in with `config.json` before the core starts. The page looks for
  changed files once a second and before it reports itself paused, and the app
  writes them to Application Support (`saves/<title>.hiscores`, `.nuonsave`),
  atomically. The core puts a changed table in its file every 5 seconds, so a
  killed app loses about 6 seconds at worst. Saves go by the image's file name:
  a renamed game starts without them until it is named back. A save that is there
  but cannot be read stops the game from starting, rather than be written over.
- **Pausing** is asked for by the button and whenever the app stops being in
  front. The core stands still, saves, and only then may iOS suspend the app.
  Coming back stays paused until Continue.
- **Timing.** Tempest 3000 is known by the name on the disc (`Tempest (NUON)`),
  so a renamed `.iso` is still recognised. A `.chd` is compressed and does not
  show it: there the file name has to contain "Tempest 3000".
- **Disc images** are copied in 4 MB pieces to a temporary file that is moved
  into Documents when whole. They are kept out of iCloud backup; saves are not.

- **Touch controls** are Android's (`TouchControls.kt`, "Touch controls" in
  `STATUS.md`): the same numbers, a dp being a point, kept in from the notch and
  the home bar. A change to one belongs in the other. The page draws them, as
  pieces of SVG that are only moved, turned and faded, and writes buttons and
  stick straight to the memory the core reads; while nothing changes, nothing
  runs. The stick goes in as an analogue stick, for the core's flywheel. Two things differ:
  - The pause button is the app's own, drawn and placed as Android's, so that
    there is a way out of a page that does not answer.
  - The knob's place is kept in points from the corner, for all games at once.
- **Other games** than Tempest 3000 get the d-pad in the knob's place and L and
  R under Pause and START. A `.chd` whose name does not give Tempest away gets these too.

For the next stage: a controller writes the same words as `sendInput` in
`web/game.js`, and options belong beside `Timing.of` and `Controls.of`.

### Changed in the core

- `nuance_pause_now` also writes changed saves out.
- The flash memory file is written whole beside the old one and renamed, so the
  page (or a crash) never finds half of it. All builds get this.
- `.chd` images work in the WebAssembly build (`HostFile` in `discimage.cpp`).
- `pre.js` puts `Module.nuanceSaves` in `/saves`; `FS` is exported to the page.

## Automated runs

Launch arguments, listed in `Automation.swift`. For example, six rounds of 12
seconds from the library, with a log in Documents:

```
xcrun devicectl device process launch --terminate-existing --device <id> -- gg.dekiru.nagori3k \
  -log rounds -play "Tempest 3000" -seconds 12 -rounds 6 -volume 0.05
```

`ios/test.sh <simulator id> "<Tempest 3000 image>"` goes through play, pause,
back, leaving the app, adding, cancelling and deleting by the real buttons, and
leaves pictures in `build/ios/shots`.

XCTest has one finger and a phone has none, so `TEST_TOUCHES=1 ios/build.sh`
makes a build with `UITests/touches.js` added to the page: fingers by game
frame, `-env "NUANCE_TOUCHES=530-560:250,250>340,250;540-550:-159,-121"`.
A normal build does not contain it. `testPauseWhileSteering` runs without it too, but then
shows nothing about steering; what the claw did is in the log
(`NUANCE_T3K_TRACE`), which nothing checks by itself. Two arguments for runs that
should leave nothing behind: `-option "nuance_t3k_high_scores=do not keep"`,
and `-touchKnob none`, which starts with the knob in its first place (a stroke still saves a new one).

## Tested

2026-12-26, Tempest 3000, on an iPhone 15 Pro (iOS 27.3) unless it says otherwise.

| | |
|---|---|
| Play | scripted level, 5 minutes: 23.0, 23.6, 21.7, 18.3, 21.9 game frames/s by minute (limit 24), no second with silence in the sound; heat 1 of 3 |
| Library, game, library | 6 rounds: the web content process went each time and a new one came; the app itself stayed at 20 MB. In the simulator the web process was at 313 to 323 MB before each end, with no growth from round to round |
| Leaving for Settings | 6 trips of 5 s to 2 minutes, all went on with sound |
| High scores | a score made by a scripted game, the app killed 3 s after it was stored, started again: the same bytes on disk, "high scores restored" in the core's log, the score in the game's memory. Simulator: the same |
| Adding 743 MB | 5.8 s, the app at 30 MB at most; cancelled at 40%: no partial file, nothing listed; the added game played and was deleted |
| Web process killed | in front and while away: library, with the line that says so |
| Simulator only | the same by the real buttons (`test.sh`), an image that is no game, one too large for the disk, a `.chd`, Merlin Racing for 40 s, a renamed Tempest 3000, an iPad mini, requests to the server for other paths (404) and by the network address (refused) |
| Native core | builds; Tempest 3000 headless, 60 s: 1392 game frames at a limit of 24; scores saved and restored |

Touch controls, the same day:

| | |
|---|---|
| Against the Kotlin | `test-touch.sh`: `dpadHit` 51842 points the same; `knobKeep` 201 weights and `steer` 40000 steps within 0.0000001 |
| Simulator, in a level | let go after a stroke, the claw coasts on for 7 lanes and stops; the thumb turning back at frame 541 has it going the other way from frame 547, the time the flywheel takes; A held while steering; START, A and d-pad in the menus; L, R and d-pad in the layout without a spinner |
| Paused while steering | simulator by the button, iPhone by leaving for Settings: stick centred and A up afterwards with both fingers still down |
| iPhone, 5 minutes | the script of the table above, pressed by touches, with a thumb moving the knob all the time: 22.9, 23.8, 23.6, 23.9, 23.7 game frames/s by minute |
| iPhone, steering | six rounds of 66 s, only the 163 seconds in which the claw moved: 23.3 by touches, 22.8 with the same strokes from the core's script and the controls idle. No second with silence in the sound; heat 2 of 3 |

`test.sh` once stood still for two minutes at every step from the fifth round:
XCTest waited for an animation it thought unfinished, while the app was idle and
answered every tap. It passed the other three times; the cause was not found.

## Not done, not known

- Game controllers and an Options screen: next.
- The touch controls have not been played by hand on a phone: the runs above
  used made-up fingers there, and one real finger's worth in the simulator.
- No save states: a game that iOS ends is lost, apart from the saved scores.
- Pausing with the screen locked, in a phone call or for longer than two minutes
  away was not tried. Nor was leaving the phone short of memory.
- If only WebKit's graphics process dies, the picture should freeze with no
  message; Back to library is the way out. Not tried.
- Adding a file through the system's file picker was tried in the simulator only
  (on the phone, the same copying code was started by a launch argument), and
  never with a file that still had to come from iCloud or a server.
- The flash memory file (`.nuonsave`) goes the same way as the high scores, but
  no game was seen to write one.
