#!/bin/sh
# Deletes Tempest 3000's high scores in every way there is, in a SIMULATOR, and
# looks at the stored file each time. It writes over the scores kept there.
#
#   ios/test-scores.sh <simulator id> "<Tempest 3000 disc image>"
set -e
HERE=$(cd "$(dirname "$0")" && pwd); SIM="$1"; BUNDLE=gg.dekiru.nagori3k
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" >/dev/null
xcrun simctl install "$SIM" "$HERE/../build/ios/dd/Build/Products/Release-iphonesimulator/nagori3k.app"
# Every install, and so every test, gives the app's data a new place.
look() { SAVES="$(xcrun simctl get_app_container "$SIM" "$BUNDLE" data)/Library/Application Support/saves"; FILE="$SAVES/tempest 3000.hiscores"; }

# The game's own table (core/src/libretro.cpp), with a hundredth of the scores: "planted".
table() { python3 - "$1" <<'PYTHON'
import re, struct, sys
names = ["N yak           ", "A flossie       ", "B shaggy        ", "C amber         ", "D copper        ", "E beefman       ", "F mooyork       ", "G goaty         "]
part = int(sys.argv[1])
shown = [n // part for n in range(10000, 2000, -1000)] # the text is rounder than the scores
scores = [n // part for n in (10000, 9123, 8456, 7789, 6123, 5456, 4789, 3123)]
text = "_^Mtempest 3000/ /^Phigh scorers/ / / /" + "/ / /".join(f"^P{i + 1}:^{n}^M{s:<10}" for i, (n, s) in enumerate(zip(names, shown)))
sys.stdout.buffer.write(b"T3KSCR01" + text.encode()[:338] + struct.pack(">8i", *scores))
PYTHON
}
say() { if [ ! -e "$FILE" ]; then echo "no file"; elif table 100 | cmp -s - "$FILE"; then echo "the planted table"; elif table 1 | cmp -s - "$FILE"; then echo "the game's own table"; else echo "SOMETHING ELSE"; fi; }

for t in testScoresKept testScoresDeletedInLibrary testScoresDeletedThenLeft testScoresDeletedThenPlayed; do
  look; mkdir -p "$SAVES"; table 100 > "$FILE"
  "$HERE/test.sh" "$SIM" "$2" $t | grep -E "passed|failed|error" || true
  look; echo "$t: afterwards $(say)"
done
