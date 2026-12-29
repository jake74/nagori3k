#!/bin/sh
# Writes the text behind Options, Licences: the notices of everything that is
# compiled into the app, taken from the sources themselves. ios/build.sh runs it.
# Add a part here when the core starts to use another library.
#
#   ios/licences/build.sh <emscripten folder> > Licences.txt
set -e
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(cd "$HERE/../.." && pwd); CORE="$ROOT/core"; DEPS="$CORE/third_party/libchdr/deps"
part() { printf '\n\n————————————————\n%s\n\n' "$1"; }
plain() { tr -d '\r' < "$1"; }
# The first comment of a C file, without its stars.
comment() { tr -d '\r' < "$1" | sed -n '/\/\*/,/\*\//p;/\*\//q' | sed -E 's#^ */?\*+/?##; s#\*+/##; s/^ //'; }

echo "nagori3k is built on Nuance, the NUON emulator by Mike Perry, and on the work of the Nuance contributors since. These are the licences of the software in this app."
part "nagori3k"; plain "$ROOT/LICENSE"
part "Nuance"; plain "$CORE/License.txt"
part "libchdr"; plain "$CORE/third_party/libchdr/LICENSE.txt"
part "miniz"; comment "$(ls "$DEPS"/miniz-*/miniz.c)"
part "Zstandard"; plain "$HERE/zstd.txt"
part "xxHash"; comment "$CORE/external/xxhash.h"
part "Emscripten"; plain "$1/LICENSE"
part "musl"; plain "$1/system/lib/libc/musl/COPYRIGHT"
part "Others"
echo "The LZMA SDK by Igor Pavlov, MurmurHash3 by Austin Appleby, and miniaudio and dr_flac by David Reid are in the public domain. The C++ library is from the LLVM project, under the Apache License 2.0 with LLVM Exceptions."
