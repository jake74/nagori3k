#!/bin/sh
# Compares the functions of web/touch.js with those of Android's TouchControls.kt,
# taken from the source as it is now. KOTLINC and JAVA_HOME say where those are.
set -e
HERE=$(cd "$(dirname "$0")" && pwd); ROOT=$(dirname "$HERE"); OUT="$ROOT/build/ios/touch"; KT="$ROOT/android/app/src/main/java/gg/dekiru/nagori3k/TouchControls.kt"
mkdir -p "$OUT"
{
  echo 'import kotlin.math.*'
  grep -E '^(private )?const val STICK_(RANGE|REVERSE)_DP' "$KT"
  sed -n '/^fun dpadHit(/,/^}/p; /^fun knobKeep(/,/^}/p' "$KT"
  echo 'const val density = 1f; @JvmField var stick = 0f; fun setStick(x: Float) { stick = x }'
  sed -n '/^    private class Track(/,/^    }/p; /^    private fun steer(/,/^    }/p' "$KT" | sed 's/^    private /    /'
  cat <<'K'
fun main() {
    for (r in listOf(53.36f, 70f)) for (x in -80..80) for (y in -80..80) println("d $r $x $y ${dpadHit(x.toFloat(), y.toFloat(), r)}")
    for (w in 0..200) println("k $w ${knobKeep(w)}")
    // A thumb wandering in quarter points, by the same sums as below.
    var seed = 1L; fun next(n: Int): Int { seed = seed * 16807 % 2147483647; return (seed % n).toInt() }
    repeat(200) { val t = Track(0, 200f, 200f, 0); var way = 1
        repeat(200) { if (next(12) == 0) way = -way; t.x += way * next(60) / 4f; steer(t); println("s ${t.x} $stick ${t.originX} ${t.extremeX}") } }
}
K
} > "$OUT/kotlin.kt"
"${KOTLINC:-kotlinc}" "$OUT/kotlin.kt" -include-runtime -d "$OUT/kotlin.jar" 2>/dev/null
"${JAVA_HOME:+$JAVA_HOME/bin/}java" -jar "$OUT/kotlin.jar" > "$OUT/kotlin.txt"
node - "$HERE/web/touch.js" "$OUT/kotlin.txt" <<'J'
const fs = require('fs'), vm = require('vm');
vm.runInThisContext(fs.readFileSync(process.argv[2], 'utf8'));
const count = { d: 0, k: 0, s: 0 }, worst = { d: 0, k: 0, s: 0 };
let seed = 1, n = 0, t, way;
const next = m => { seed = seed * 16807 % 2147483647; return seed % m; };
for (const line of fs.readFileSync(process.argv[3], 'utf8').trim().split('\n')) {
  const [kind, ...v] = line.split(' '), a = v.map(Number); let off;
  if (kind === 'd') off = Math.abs(dpadHit(a[1], a[2], a[0]) - a[3]);
  if (kind === 'k') off = Math.abs(knobKeep(a[0]) - a[1]);
  if (kind === 's') {
    if (n++ % 200 === 0) { t = { x: 200, originX: 200, extremeX: 200 }; way = 1; }
    if (next(12) === 0) way = -way;
    t.x += way * next(60) / 4;
    const stick = steer(t);
    off = Math.max(...[t.x, stick, t.originX, t.extremeX].map((x, i) => Math.abs(x - a[i])));
  }
  count[kind]++; worst[kind] = Math.max(worst[kind], off);
}
for (const [kind, name] of [['d', 'dpadHit'], ['k', 'knobKeep'], ['s', 'steer']]) console.log(`${name}: ${count[kind]} values, furthest apart ${worst[kind]}`);
if (!count.d || !count.k || !count.s || worst.d || worst.k > 1e-6 || worst.s > 1e-4) { console.log('NOT the same'); process.exit(1); }
J
