// Fingers for tests, as XCTest has only one and a phone none. No part of the app:
// ios/build.sh puts this in only when TEST_TOUCHES is set.
//
// -env "NUANCE_TOUCHES=<from>-<to>:<x>,<y>[><x>,<y>...][!];..." Each entry is one
// finger: down at game frame <from>, evenly through the points, up at <to>, or
// taken away by the system with a "!". From the right or the bottom if negative.
'use strict';

(function() {
  var fingers = null;

  function send(name, changed)
  {
    var down = fingers.filter(function(f) { return f.touch && f.bDown; }).map(function(f) { return f.touch; });
    document.getElementById('canvas').dispatchEvent(new TouchEvent(name, { bubbles: true, cancelable: true, touches: down, targetTouches: down, changedTouches: [changed.touch] }));
  }

  function look()
  {
    requestAnimationFrame(look);
    if(!shared || !config) return;
    if(!fingers) fingers = (config.env.NUANCE_TOUCHES || '').split(';').filter(Boolean).map(function(entry, i) {
      var m = entry.match(/^(\d+)-(\d+):(.*?)(!?)$/);
      return { id: 1000 + i, from: +m[1], to: +m[2], bCancel: !!m[4], bDown: false, bDone: false,
        points: m[3].split('>').map(function(p) { return p.split(',').map(Number); }) };
    });
    var frame = Atomics.load(words(), GAME_FRAMES);
    fingers.forEach(function(f) {
      if(f.bDone || frame < f.from) return;
      var along = Math.min((frame - f.from) / (f.to - f.from), 1) * (f.points.length - 1), i = Math.min(Math.floor(along), f.points.length - 2);
      var a = f.points[Math.max(i, 0)], b = f.points[Math.max(i, 0) + 1] || a, part = i < 0 ? 0 : along - i;
      var x = a[0] + (b[0] - a[0]) * part, y = a[1] + (b[1] - a[1]) * part;
      if(a[0] < 0) x += innerWidth;
      if(a[1] < 0) y += innerHeight;
      var before = f.touch;
      f.touch = new Touch({ identifier: f.id, target: document.getElementById('canvas'), clientX: x, clientY: y });
      if(!f.bDown) { f.bDown = true; send('touchstart', f); tell('log', 'touch: down ' + f.id + ' frame ' + frame); }
      else if(frame >= f.to) { f.bDown = false; f.bDone = true; send(f.bCancel ? 'touchcancel' : 'touchend', f); tell('log', 'touch: up ' + f.id + ' frame ' + frame); }
      else if(before.clientX !== x || before.clientY !== y) send('touchmove', f);
    });
  }
  look();
})();
