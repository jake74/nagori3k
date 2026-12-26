#!/bin/sh
# Goes through the app in a simulator by its own buttons. Run ios/build.sh first.
#
#   ios/test.sh <simulator id> "<Tempest 3000 disc image>" [test name]
#
# Pictures of the screens are left in build/ios/shots, the app's logs in its
# Documents folder. Use a simulator made for this: files are put in it.
set -e
OUT=$(cd "$(dirname "$0")/.." && pwd)/build/ios; SIM="$1"
export TEST_RUNNER_SHOTS="$OUT/shots"
mkdir -p "$TEST_RUNNER_SHOTS"
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" >/dev/null
xcrun simctl install "$SIM" "$OUT/dd/Build/Products/Release-iphonesimulator/nagori3k.app"
cp -c "$2" "$(xcrun simctl get_app_container "$SIM" gg.dekiru.nagori3k data)/Documents/Tempest 3000.iso" 2>/dev/null || \
  cp "$2" "$(xcrun simctl get_app_container "$SIM" gg.dekiru.nagori3k data)/Documents/Tempest 3000.iso"
# "On My iPhone" in the Files app. 12 GB of nothing, to be slow enough to cancel; it takes no room here.
FILES=$(xcrun simctl get_app_container "$SIM" com.apple.DocumentsApp groups | sed -n 's/^group.com.apple.FileProvider.LocalStorage[[:space:]]*//p')
mkdir -p "$FILES/File Provider Storage"; mkfile -n 12g "$FILES/File Provider Storage/Another game.iso"
cd "$OUT/project"
xcodebuild -project nagori3k.xcodeproj -scheme UITests -destination "id=$SIM" -derivedDataPath "$OUT/dd" CODE_SIGNING_ALLOWED=NO ARCHS=arm64 \
  ${3:+-only-testing:UITests/UITests/$3} test 2>&1 | grep -E "Test Case|error:|\*\* TEST|Executed"
