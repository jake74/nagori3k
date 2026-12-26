# The iPhone and iPad app: first stage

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
| `App/Timing.swift` | **processor speed and frame limit for each game: change them here, nowhere else** |
| `App/GameSession.swift`, `GameView.swift` | one run of one game: web view, pausing, saves; the pause menu |
| `App/GameServer.swift` | the server on 127.0.0.1 that the page comes from |
| `App/Saves.swift` | the saves on disk |
| `App/Automation.swift` | launch arguments for measured runs; does nothing without them |
| `web/` | the page: canvas, sound, touch buttons, handing over saves |
| `UITests/`, `test.sh` | goes through the app by its buttons, in the simulator |

- **A game's life.** Tapping a tile makes a `GameSession`: it reads the game's
  saves, opens a server on a free port and loads the page, which starts the
  core. Ending it closes the server and lets go of the web view; the web
  process, and the game's 300 MB with it, goes too. The next game gets a new one.
- **The server** looks a request up in a table of six paths (page, script, the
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

For the next stage: a controller or better touch controls write the same word
of buttons that `web/game.js` does, and options belong beside `Timing.of`.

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

`test.sh` once stood still for two minutes at every step from the fifth round:
XCTest waited for an animation it thought unfinished, while the app was idle and
answered every tap. It passed the other three times; the cause was not found.

## Not done, not known

- Touch controls like Android's, game controllers and an Options screen: next.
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
