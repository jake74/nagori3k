# The iPhone and iPad app

A library, a game full screen, and saves that last. The core runs as
WebAssembly in a web view, the only place iOS lets an app make machine code;
how that works, and what it cost to find out, is in `core/docs/wasm-port.md`.

## Building

```
EMSDK=<emsdk folder> ios/build.sh                    # for the simulator
EMSDK=<emsdk folder> TEAM=<team id> ios/build.sh device
```

`ios/build.sh archive` instead of `device` makes `build/ios/nagori3k.xcarchive` for the
App Store. Raise `CFBundleVersion` in `ios/project.yml` before every upload.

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
| `App/Timing.swift` | **the default processor speed and frame limit for each game: change them here, nowhere else** |
| `App/Settings.swift`, `OptionsView.swift` | every setting with its default, and the screen for them |
| `App/Controllers.swift` | game controllers: mapping, steering, the pause menu |
| `App/GameSession.swift`, `GameView.swift` | one run of one game: web view, pausing, saves; the pause menu |
| `App/GameServer.swift` | the server on 127.0.0.1 that the page comes from |
| `App/Saves.swift` | the saves on disk |
| `App/PrivacyInfo.xcprivacy` | what Apple asks every app to declare: no data collected, and why it uses three system features. **Update it, and the website's privacy page, when the app starts to use another or to go online for anything new** |
| `App/Automation.swift` | launch arguments for measured runs; does nothing without them |
| `licences/build.sh` | puts together the text behind Options, Licences, from the sources. **Add a part when the core starts to use another library** |
| `web/` | the page: `game.js` (canvas, sound, handing over saves) and `touch.js` (the controls) |
| `UITests/`, `test.sh` | goes through the app by its buttons, in the simulator |
| `test-scores.sh` | deletes the high scores in every way, in the simulator, and looks at the file |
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

### Options

- **Defaults.** A setting is stored only once the player has chosen it. So a new
  number in `Timing.swift` reaches everyone who has not chosen another; the chip
  "Default (…)" goes back to that.
- **Per Game** holds what reaches one game only, in a block for each game; so
  far Tempest 3000. The Mac and Android apps have the same tab.
- **Sound in Silent Mode is on by default.** The game is heard through the page's
  audio session (`navigator.audioSession.type`), not the app's: WebKit's default
  is `ambient`, which the ring switch silences. Both are set from the one option.
  `playback` also stops other apps' music.
- **The timing settings are for Tempest 3000 only.** Every other game gets
  `Timing.otherGames`, whatever is chosen: Merlin Racing hangs with any limit.
- **1.5× and 2× are not offered**, unlike on Android. They ask 81 and 108 million
  packets a second of each thread; an iPhone 15 Pro does about 55.
- **During play** the app calls `nuanceSet` in the page with what changed, the
  page calls `nuance_host_option` in the core's host, and the core takes one
  change with each frame. Only the speed and "Skip the controller configuration
  screen" wait for the next start, and the screen says so.
- **Deleting high scores** removes the file, then tells the core "erase" and,
  one frame later, "keep" again. Until the core has taken both, the page and the
  app pass on no scores, so the old table cannot come back. A game that plays on
  then stores its own first table; no file and that table are the same thing.
- **Scanlines** are the core's CRT shader, drawn at 720 by 480 and enlarged
  afterwards, as in the Mac and Android apps. Off by default, applied live.

### Controllers

- GameController in the app is the only reader, for play, the menu and the
  mapping. Changes go to the page with `nuancePad`: a button at once, the stick
  when the call before has been answered. The page keeps touch and controller
  apart and writes both together, so neither lets go of what the other holds.
- The buttons, the default mapping, steering with the triggers and Auto, Always
  and Never are Android's. As there, the stick and the triggers turn a claw only
  in Tempest 3000; in other games the triggers are buttons.
- Start and Select together pause. A controller without a Select button pauses
  by holding Menu for a second. In the menu the d-pad or stick and A choose, B
  goes on. The Options screen is for a finger; B closes it.
- **What iOS keeps:** the Home button (PS, Xbox) is the system's; if a press
  does reach the app it pauses. iOS also keeps long and double presses of some
  buttons for screenshots and recordings; the app switches that off for Menu and
  Select while a game is on (`preferredSystemGestureState`), and on again after.
- What is held when the game goes on, such as the A that chose Continue, is not
  passed on until it has been let go. Pausing, leaving and a controller that goes
  away let go of everything; if it was in use, the game pauses.
- The Simulator always reports a controller of its own, "Gamepad": the app ignores
  it there.

### Changed in the core

- `nuance_pause_now` also writes changed saves out.
- The flash memory file is written whole beside the old one and renamed, so the
  page (or a crash) never finds half of it. All builds get this.
- The host for the page takes changed options during play (`nuance_host_option`).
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
frame, `-env "NUANCE_TOUCHES=530-560:250,250>340,250;540-550:-135,-105"`.
It also adds `UITests/TestController.swift`, one of Apple's writable controller
objects, pressed by notifications (listed in the file): `xcrun simctl spawn <id>
notifyutil -p gg.dekiru.nagori3k.test.a.1`. That tries everything from the
GameController framework on, but not Bluetooth, a real controller's own buttons
or what iOS does with them. A normal build contains neither, and there
`testController` is skipped. `testPauseWhileSteering` runs without it too, but then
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

Options and controllers, 2026-12-27, **in the simulator only**, with the test controller:

| | |
|---|---|
| In a level | frame limit from none to 24 while playing: 30 to 60, then 23.9 game frames/s; reversed steering, weight 0 (the claw stops at once) and A moved to X all at once after Continue |
| Touch and controller | A held on the controller and START by a finger: both reach the game, and each is let go by itself |
| Pause, unplug | Start and Select, d-pad and A through the menu, B out of Options and the menu; unplugged with A held: paused, touch controls back, A up |
| Trip of a button | 0.1 to 0.3 ms from the app to the memory the core reads. iPhone 15 Pro, 117 changes a second: about 1 ms or less |
| High scores deleted | in the library, in the pause menu then back, in the pause menu then on: no file twice, the game's own table the third time |
| Merlin Racing | with 60% and a limit of 20 chosen for Tempest 3000: started at 100% without a limit |
| Screens | iPhone and iPad, both ways up, normal and the largest text |
| The core | as fast as before the change under node (730 to 736 game frames in 40 s, both); the native one builds and plays 60 s |

On an iPhone 15 Pro, 90 s of title screen and demo left alone: 20.3 game frames/s
before the controllers and Options, 20.1 with them, no second with silence.
Silent Mode was tried by ear, with the option on and off. With scanlines the game
felt no slower, but there is no clean measurement.

`test.sh` once stood still for two minutes at every step from the fifth round:
XCTest waited for an animation it thought unfinished, while the app was idle and
answered every tap. It passed the other three times; the cause was not found.

## Not done, not known

- One Bluetooth controller has been played with, on an iPhone: it works, and
  disconnecting it pauses. Home, the screenshot gestures and a controller without
  Select are open.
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
