# Where things stand

Written 2026-11-16, at the end of the first long working session, and
kept up since (last on 2026-12-26), for whoever picks
this up next. The detailed history is in
[android-plan.md](android-plan.md) and, in the core fork,
`core/docs/apps-plan.md` and `core/docs/arm64-jit-plan.md`.

## What works

- **Mac app** (`mac/App`, built by `./build.sh` into `build/nagori3k.app`):
  library with cover art, play in a window or full screen, Options in three
  tabs (Game, Controls, Per Game), controller and keyboard mapping, analogue stick
  and trigger steering, frame rate limit and counter, stretch, high scores
  kept. macOS 14 or later, Apple silicon.
- **Android app** (`android/`, `./build-native.sh` then
  `./gradlew :app:assembleDebug`): the same, plus a pause menu (tap, Back,
  or Start and Select together) from which Options can be reached during a
  game. Tested on a Xiaomi Pad Mini, Android 16. Android 10 minimum, Arm64.
- **Tempest 3000** runs at the original's speed on both, at 30 frames a
  second in ordinary play. The busiest scenes dip to roughly 18-26.

## Open (updated 2026-11-18)

1. **Not yet released, on `main` since 0.3:** the `.chd` fix (CD-format
   CHDs load; Android loads games off the main thread, so a slow or failed
   load no longer freezes and closes the app) and two rounds of speed work in
   the core (busy scenes about 13% faster, then about 15% more, on the Mac;
   about 5% overall on the Pad, felt by Jake as "a little faster and a little
   smoother"). Both apps are built with them; the Pad has the build. A
   0.3.1 or 0.4 would carry all of it.
   Also ten fixes from a code review (2026-12-24): Android 10 no longer
   crashes at launch; temporary files are deleted when a game ends;
   deleting high scores works while a game is paused; no answer from
   Wikipedia no longer hides cover art for a week. **Not yet tried by a
   person:** sound carrying on when headphones or Bluetooth come and go
   (Android), the first d-pad press after the menu on a controller whose
   d-pad is a hat, and, on the Mac, switching the stick off with trigger
   steering on, and switching to another app with a key held.
2. **Speed is parked again, at a natural stop.** The core's speed plan and
   its results are in `core/docs/speed-plan.md`,
   `core/docs/speed-stage0-results.md` and
   `core/docs/speed-stage1-results.md`. Measured on the Pad, the heaviest
   scene a script can reach (level 7, claw sweeping, firing, superzapper)
   runs the processors at the console's own speed: 21-22 fps there is the
   game's own slowdown, and the Pad has only about 8% to spare. Jake has
   seen about 12 fps in a busier scene, not yet found by script. The open
   choice is whether to let the processors run faster than the console's in
   busy scenes (smoother than the original, a change of faithfulness).
   **Compiler settings, tried 2026-12-24 and not adopted:** building the core
   with link-time and profile-guided optimisation together. On the Mac,
   with no speed limit, the busy stretch (game frames 1770 to 2400) went from
   58.3 to 60.2 fps (+3.2%, five runs of each, no overlap), frames 900 to 1770
   from 65.3 to 67.1 (+2.8%), and later frames did not change (47.9, 48.0).
   Either one alone was within the noise. The differential test was clean.
   The Mac does not need it, and it would mean keeping a profile file in step
   with the core and the compiler. Not measured on the Pad, which would need
   a profile of its own, made with the NDK's compiler. It needs no change to
   the core: `-fprofile-instr-use` in the CMake flags and
   `CMAKE_INTERPROCEDURAL_OPTIMIZATION=ON`.
3. **Not yet tried by a person:** on the Mac, the icon in the Dock, the
   Game and Controls tabs' layout, capturing a button on the mapping
   screen, switching games; the update banner's buttons on the Mac; "Check
   now" in Options; touch controls hiding when a controller is used;
   auto-fire.
4. **If the Mac app ever crashes,** look for `nagori3k-*.ips` (without
   `-cli`) in `~/Library/Logs/DiagnosticReports/`. The one crash reported so
   far (2026-11-16) was most likely a test run of the command-line player.

5. **Processor threads, on the `feat/mpe-threads` branch, not on `main`
   (2026-12-26).** Options has an Experiment section: run the four processors
   at the same time, and their speed (Console pace, 1x, 1.5x, 2x). Off by
   default. A Poco phone went from 16 to 25.5 fps in Tempest 3000 at 1x, and
   29.5 at 1.5x. Also there: a fix for Merlin Racing freezing in a race.
   Details in `core/docs/mpe-threads.md`.
   - **The pace is not settled.** Jake finds the switch on, 1x and a limit of
     24 closest to a real NUON, from memory; videos of consoles suggest 16-18
     on average. To be checked against a real console, then made automatic
     for Tempest 3000 only.
   - **Per Game tab (2026-12-27), all three apps.** Speed, frame rate limit,
     steering, controller message and high scores sit in a Tempest 3000 block
     and count for that game only; it is known by the name on the disc. Every
     other game runs at 1x with no limit, has the plain d-pad controller, and
     its triggers are buttons. This also ends Merlin Racing hanging on its
     first screens, which any limit caused.
   - Console pace (60% speed, ignores the frame rate limit) has not been
     played by hand.
   - Merlin Racing does not get past its first screens with any frame rate
     limit; set it to Uncapped. The default is 30.
6. **iPhone.** The core runs as WebAssembly in a web view on an iPhone 15 Pro,
   in a test app: the `wasm-port` branch of the core, `docs/wasm-port.md`.
   Next is a proper app, starting with pause and resume, since leaving the
   app ends the game.

## Touch controls

Android only (2026-11-17, released in 0.3), shaped over a morning of Jake
playing it on the Pad. **Not yet checked:** hiding when a controller is
used, auto-fire, and any phone. `TouchControls.kt` is a single view over
the game that draws and handles every touch itself (one finger per pointer
id), sending straight to `Native`. The left half, below the top strip, is
an invisible stick: where the thumb first touches is its centre, and the
distance left or right from there (full speed at `STICK_RANGE_DP`, 90 dp,
at the top of the file) goes to the core through `Native.setStick`, so the
flywheel, Sensitivity and Weight apply as for a controller. Letting go
centres it. Turning the thumb back by `STICK_REVERSE_DP` (10 dp) from the
furthest it went moves the centre to that point, so the claw starts the
other way at once; past the reach the centre is dragged along. A spinner
seen from above (`drawKnob`) shows where the thumb goes. While a thumb
steers, the knob travels under it as a ghost (`KNOB_HELD_OPACITY`: its
lines at about a tenth of full white; a tenth of their resting strength
was invisible on the Pad),
and it stays, at full strength, where the thumb lifted: that place is
remembered (`touchKnob` in the settings). The d-pad (four pointed arms,
PlayStation style, as wide as the knob's inner circle) sits centrally above
the knob with a gap, fades out while a thumb is steering, and returns a
moment after. Everything is drawn at 80% of its nominal opacity (`OPACITY`).
Jake (2026-11-17): "much better, plays very well". The first version turned the claw by the distance dragged, like
a knob (`Native.addSpinner`, still there, unused); Jake found the claw
stopped after every stroke and playing took endless swipes. Buttons (A, B,
Start, Menu) are one list in the file; the d-pad is separate.
Settings keys: `touchControls` ("auto", "always", "never"), `autoFire`,
and `touchSpinner` (on by default). Only Tempest 3000 gets the spinner
(`Game.isTempest3000`, by the disc's label; Jake, 2026-12-26). Other games, and
Tempest 3000 with the setting off, get no knob, no steering, the d-pad in
the knob's place, and L and R (`otherGames` in the button list).
After the thumb lifts, the drawn knob runs down by the Weight (`knobKeep`,
the core flywheel's curve).
Auto shows the controls when no controller is connected, hides them on a
controller key or a real stick push, and shows them again on a tap.
The tuning constant is `STICK_RANGE_DP` (90) at the top of
`TouchControls.kt`, with the reasoning. Log lines (tag `nagori3k`, debug):
`touch: show (...)` / `touch: hide (...)`, `touch: <button> down` / `up`,
and `touch: stick <-1..1>` (at most twice a second).

## The logo and icons

The red line is an infinity loop with a ring on its upper edge, on black.
`art/icon.svg` is the loop alone: the icons of all the apps are made from it.
`art/nagori3k.svg` has the name under it, for the README and the website.
`swift tools/make-icons.swift`, run from the repository root, makes every
size; the results are committed, so this is only needed when either changes.

## Signed Mac build

`./build.sh`, then `NOTARY_ISSUER=<App Store Connect issuer ID>
mac/release.sh`, makes `build/release/nagori3k-<version>.dmg`: signed with
the Developer ID certificate (in its own keychain on the build machine),
hardened, with the one entitlement that lets the core generate code,
notarised and stapled. `mac/release.sh --local` makes a hardened build for
trying on the build machine only. The first submission to Apple (0.1) took
most of a day to clear; 0.1.1 took a few minutes. The 0.1.1 disk image has been
opened and run on a second Mac (2026-11-17).

## Update check

Both apps ask GitHub once, when they open and at most once in 24 hours,
for `https://api.github.com/repos/jake74/nagori3k/releases/latest` (only
`User-Agent: nagori3k/<version>` goes with it). If its `tag_name` is a
newer version than the app's own, the library shows a banner (Download
opens `html_url`; What's new shows `body`; Skip this version remembers it).
Nothing is downloaded. Options, Game tab, "Updates": a switch (on by
default), "Check now" (ignores the limit and the switch, and clears a
skip) and the version. Any failure is silent. Code: `mac/App/Updates.swift`
and `android/.../Updates.kt`; settings keys `checkForUpdates`,
`skippedUpdateVersion`, `lastUpdateCheck`.

Test hooks: Mac `--update-url <address>`, Android intent string extra
`updateUrl` (file:// address or plain path as well as https://). Either
replaces the GitHub address and forces a check at launch. Each check logs
one line, `nagori3k: update: available|up to date|skipped|check failed ...`
(standard error on the Mac, logcat tag `nagori3k` on Android).
`./build/nagori3k.app/Contents/MacOS/nagori3k --update-url file:///x.json --quit-after 6`
is enough to try it with a hand-written JSON file.

The repository is public (since 2026-11-17), so the real address answers.
If it ever stops answering (404, no network), nothing is shown.

## Releases

Release 0.3 (2026-11-17) is the latest on the repository's releases page:
the Mac disk image, the Android APK and the RetroArch core for Apple
silicon Macs with its install notes. It adds the Android touch controls.
0.2 before it was the first whose apps check for updates, so people on 0.2
are told about 0.3 by the app; 0.1.1 does not check. (0.1 was withdrawn
for two scanline faults.)

To make the next one: raise the version in `build.sh` (both plist keys)
and `android/app/build.gradle.kts` (`versionCode` and `versionName`),
build both, run `mac/release.sh`, zip the core as before (the dylib, its
`.info`, the BIOS files and `nuance.cfg` under `system/nuance`, the core's
licence and `INSTALL.txt`), and create the release with `gh`.

## Signed Android build

`cd android && ./gradlew :app:assembleRelease` makes
`app/build/outputs/apk/release/app-release.apk`, signed with nagori3k's own
key (made 2026-11-16). The key is `~/.android-keys/nagori3k-release.jks` on
the build machine, alias `nagori3k`; its password is in the macOS Keychain
under "nagori3k Android release key". Neither is in this repository, and
without them the release build comes out unsigned. **Back the key up:** an
app can only be updated by a build signed with the same key.

The signed build has been made and its signature checked, but not yet run
on a device. It cannot be installed over the debug build: that one has to
be removed first, which removes its settings and high scores.

## Licence

Decided 2026-11-16: the code here is 3-Clause BSD, Copyright Jake Smith
(`LICENSE`), matching the emulator contributors' licence. The core keeps
its own terms. The project's rule is no ads, no selling, no profit. The
repository was made public on 2026-11-17.

## Not started

- Touch controls and phones (put off deliberately).
- Other games. Only `.iso` and `.chd` load; `.mdf` and `.zip` do not.
- iOS: dropped, because apps there cannot generate code and Tempest 3000
  needs that to run at speed.

## Disc images

`.iso` and `.chd` load (on `main`; release 0.3 only loads DVD-format CHDs). Both
are read in place, the `.chd` decompressed a hunk at a time as the game asks for
it (`core/src/discimage.cpp`, since 2026-12-24); only the game's boot file, about
5 MB, is written to a temporary folder. Before that a `.chd` was unpacked to a
700 MB image at every start: 4.7 s (DVD) and 5.8 s (CD) on the Mac, now under
0.05 s. A game's first read of a file takes about 27 ms on the Mac against 7 ms
from an `.iso`; the reads after it are normally fetched ahead on another thread.
Both kinds of CHD work: `chdman createdvd` (plain sectors) and `chdman createcd`
(CD frames). Every byte of both test files was compared with the plain image.
The `.chd` now has to stay reachable while its game runs, as an `.iso` always did.
A damaged one is refused if its map is damaged; damage further in shows up only
when the game reads there. Both apps still clear temporary folders left by an
earlier run that was closed without warning.

## Things that are easy to get wrong

- **Updating the core.** After pushing a change in the fork:
  `cd core && git fetch origin && git merge --ff-only origin/macos-arm64`,
  then look at `git -C core log -1` before building. This step once failed
  without saying so, and both apps shipped a frame rate counter that read 0.
- **Installing on the Xiaomi Pad** needs a tap on the Pad for every
  `adb install`. Its wireless debugging port changes between sessions, and
  it can forget the pairing: then `adb connect` fails although the port is
  open. Pair again with a code from the Pad (`adb mdns services` shows the
  pairing port; the code expires quickly).
- **The Mac app's test options** must come in pairs (`--play <file>`,
  `--quit-after <seconds>`, `--full-screen yes`, `--report yes`,
  `--snapshot <folder>`). A word left over is taken by AppKit as a file to
  open, and then no window appears.
- **Enter initials with the d-pad**, not the stick. The README explains
  why.
- The NDK is on the external drive (`/Volumes/External/dev/android-ndk`)
  because the build machine's internal disk is nearly full.
