#!/bin/sh
# Builds the iPhone and iPad app: the core as WebAssembly, then the app
# around it. Everything goes to build/ios (git-ignored). Installs nothing.
#
#   ios/build.sh                 for the simulator
#   TEAM=<team id> ios/build.sh device
#   TEAM=<team id> ios/build.sh archive   for the App Store (docs/ios-app.md)
#
# Needs Xcode, xcodegen, CMake, Ninja and Emscripten: either emcmake is on the
# PATH or EMSDK is the emsdk folder.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(dirname "$HERE"); OUT="$ROOT/build/ios"; P="$OUT/project"
command -v emcmake >/dev/null || . "${EMSDK:?set EMSDK to the emsdk folder}/emsdk_env.sh" >/dev/null 2>&1
case "$1" in device|archive) false;; esac || : "${TEAM:?set TEAM to the signing team}"

mkdir -p "$OUT"
emcmake cmake -S "$ROOT/core" -B "$ROOT/build/wasm" -G Ninja -DCMAKE_BUILD_TYPE=Release > "$OUT/core.log" 2>&1 \
  && cmake --build "$ROOT/build/wasm" >> "$OUT/core.log" 2>&1 || { tail -20 "$OUT/core.log"; exit 1; }

rm -rf "$P"; mkdir -p "$P/core" "$P/Assets.xcassets/AppIcon.appiconset"
cp -R "$HERE/App" "$HERE/UITests" "$HERE/web" "$HERE/project.yml" "$P"
# For tests only: fingers and a controller that a test moves (UITests/touches.js, TestController.swift).
if [ -n "$TEST_TOUCHES" ]; then
  cat "$HERE/UITests/touches.js" >> "$P/web/game.js"; cp "$HERE/UITests/TestController.swift" "$P/App"
  sed -i '' 's/SWIFT_ACTIVE_COMPILATION_CONDITIONS: ""/SWIFT_ACTIVE_COMPILATION_CONDITIONS: TEST_INPUT/' "$P/project.yml"
  echo "WITH TEST INPUT, not for use"
fi
rm "$P/UITests/touches.js" "$P/UITests/TestController.swift"
"$HERE/licences/build.sh" "$(dirname "$(command -v emcc)")" > "$P/Licences.txt"
cp "$ROOT/build/wasm/nuance_wasm.js" "$ROOT/build/wasm/nuance_wasm.wasm" "$P/core"
# One picture of 1024 points without transparency, which going through JPEG takes away.
sips -s format jpeg -s formatOptions 100 -z 1024 1024 "$ROOT/art/icon.png" --out "$OUT/icon.jpg" >/dev/null
sips -s format png "$OUT/icon.jpg" --out "$P/Assets.xcassets/AppIcon.appiconset/icon.png" >/dev/null
echo '{"info":{"author":"xcode","version":1}}' > "$P/Assets.xcassets/Contents.json"
echo '{"images":[{"filename":"icon.png","idiom":"universal","platform":"ios","size":"1024x1024"}],"info":{"author":"xcode","version":1}}' > "$P/Assets.xcassets/AppIcon.appiconset/Contents.json"

cd "$P"; xcodegen -q
if [ "$1" = archive ]; then
  [ -z "$TEST_TOUCHES" ] || { echo "not with test input"; exit 1; }
  rm -rf "$OUT/nagori3k.xcarchive"
  xcodebuild -quiet -project nagori3k.xcodeproj -scheme nagori3k -configuration Release -destination generic/platform=iOS -derivedDataPath "$OUT/dd" \
    -archivePath "$OUT/nagori3k.xcarchive" CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$TEAM" archive
  echo "built $OUT/nagori3k.xcarchive"
  exit
fi
if [ "$1" = device ]; then
  xcodebuild -quiet -project nagori3k.xcodeproj -scheme nagori3k -configuration Release -destination generic/platform=iOS -derivedDataPath "$OUT/dd" \
    CODE_SIGN_STYLE=Automatic DEVELOPMENT_TEAM="$TEAM" build
  echo "built $OUT/dd/Build/Products/Release-iphoneos/nagori3k.app"
else
  xcodebuild -quiet -project nagori3k.xcodeproj -scheme nagori3k -configuration Release -destination 'generic/platform=iOS Simulator' -derivedDataPath "$OUT/dd" \
    CODE_SIGNING_ALLOWED=NO ARCHS=arm64 build
  echo "built $OUT/dd/Build/Products/Release-iphonesimulator/nagori3k.app"
fi
