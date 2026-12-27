// The controls on the screen: Android's TouchControls.kt, carried over. The
// numbers in it were tuned by play and are the same here (its dp are CSS
// pixels); TouchControls.kt has the reasons at length. ios/test-touch.sh compares
// the three functions below with the Kotlin ones.
//
// They are pieces of SVG over the picture that are only ever moved, turned and
// faded, which costs no painting. Input goes from here straight into the memory
// the core reads. While nothing changes, nothing runs.
'use strict';

// How far the thumb has to be from the centre of the invisible stick for full speed.
var STICK_RANGE = 90;
// Come back this far from the furthest point and the claw turns the other way at once.
var STICK_REVERSE = 10;

// Which d-pad directions a touch at (dx, dy) from its centre presses: bit 0
// Up, 1 Down, 2 Left, 3 Right. Each covers 120 degrees, so there are diagonals.
function dpadHit(dx, dy, radius)
{
  var r = Math.hypot(dx, dy);
  if(r < radius * 0.18 || r > radius) return 0;
  var a = Math.atan2(dy, dx) * 180 / Math.PI; // 0 = right, 90 = down
  return (a >= -150 && a <= -30 ? 1 : 0) | (a >= 30 && a <= 150 ? 2 : 0) | (Math.abs(a) >= 120 ? 4 : 0) | (Math.abs(a) <= 60 ? 8 : 0);
}

// Where the stick is, -1 to 1, with the thumb at t.x. Moves the centre when the
// thumb turns back or runs past the reach. t: { x, originX, extremeX }
function steer(t)
{
  var side = t.x >= t.originX ? 1 : -1;
  // Further out on this side than before, or over on the other side of the centre: a new furthest point.
  if((t.x - t.extremeX) * side > 0 || (t.extremeX - t.originX) * side < 0) t.extremeX = t.x;
  // Come back far enough from it: that point is the new centre, and the thumb is now on its other side.
  if((t.extremeX - t.x) * side > STICK_REVERSE && t.extremeX !== t.originX) { t.originX = t.extremeX; t.extremeX = t.x; }
  // Past full speed the centre is dragged along, so it is never more than the reach away.
  if(t.x - t.originX > STICK_RANGE) t.originX = t.x - STICK_RANGE;
  if(t.originX - t.x > STICK_RANGE) t.originX = t.x + STICK_RANGE;
  return Math.max(-1, Math.min(1, (t.x - t.originX) / STICK_RANGE));
}

// The share of its speed the drawn knob keeps each 60th of a second once let go,
// by the Weight (0 to 200): the curve of the core's flywheel, so they stop together.
function knobKeep(weight)
{
  var i = weight / 100 * 0.85;
  if(i <= 0) return 0;
  if(i <= 0.7) return 0.60 + 0.39 * i;
  if(i <= 1) return 0.873 + (i - 0.7) * (0.94 - 0.873) / 0.3;
  var t = Math.min(i - 1, 1);
  return 0.94 + 0.035 * (1 - (1 - t) * (1 - t));
}

// given: { spinner, weight, autoFire, shown, knob: [x, y] or null }. put(buttons, stick) is told of
// every change, in the core's joypad bits and -1 to 1; placed(x, y) where the knob was left.
function TouchControls(given, put, placed)
{
  var KNOB = 128, KNOB_INNER = 0.74, KNOB_HELD_OPACITY = 0.35, KNOB_DEGREES_PER_SECOND = 400;
  var DPAD_GAP = 40, DPAD_RETURN_MS = 800;
  var TOP_STRIP = 68, SLOP = 6, FADE_OUT_MS = 120, FADE_IN_MS = 220, OPACITY = 0.8;
  var NONE = 0, SPIN = 1, CTRL = 2;
  var bSpinner = given.spinner, knobAt = given.knob || [104, 104]; // from the left and the bottom
  var DPAD = bSpinner ? KNOB * KNOB_INNER : KNOB; // as wide as the knob's inner circle, or in the knob's place

  // bit: of the joypad. (cx, cy): the centre, from the side it is on and from the
  // bottom, or the top if top is set. The pause button, top left at (38, 34), is the app's own.
  var buttons = [
    { bit: 1 << 8, label: 'A', right: true, cx: 100, cy: 100, w: 96, h: 96, round: true },
    { bit: 1 << 0, label: 'B', right: true, cx: 196, cy: 164, w: 72, h: 72, round: true },
    { bit: 1 << 3, label: 'START', right: true, top: true, cx: 54, cy: 34, w: 76, h: 34 }
  ];
  // Other games may want the shoulder buttons.
  if(!bSpinner) buttons.push(
    { bit: 1 << 10, label: 'L', top: true, cx: 54, cy: 104, w: 76, h: 44 },
    { bit: 1 << 11, label: 'R', right: true, top: true, cx: 54, cy: 104, w: 76, h: 44 });
  var dpadBits = [1 << 4, 1 << 5, 1 << 6, 1 << 7]; // Up, Down, Left, Right

  // --- Drawing. Each piece is an SVG with (0, 0) in its middle. ---

  // White at Android's opacities, brighter when pressed.
  function share(alpha) { return (alpha / 255 * OPACITY).toFixed(4); }
  function shade(stroke, fill) { return 'stroke-opacity="' + share(stroke) + '" fill-opacity="' + share(fill) + '"'; }
  function piece(w, h, inside)
  {
    var holder = document.createElement('div');
    holder.innerHTML = '<svg width="' + w + '" height="' + h + '" viewBox="' + [-w / 2, -h / 2, w, h].join(' ') + '" fill="#fff" stroke="#fff" stroke-width="1.5" stroke-linejoin="round">' + inside + '</svg>';
    holder.firstChild.style.margin = -h / 2 + 'px 0 0 ' + -w / 2 + 'px';
    return document.getElementById('controls').appendChild(holder.firstChild);
  }
  function press(shape, bHeld)
  {
    shape.setAttribute('stroke-opacity', share(bHeld ? 0xDD : 0x70));
    shape.setAttribute('fill-opacity', share(bHeld ? 0x66 : 0x18));
  }

  buttons.forEach(function(b) {
    var size = b.round ? b.w * 0.34 : b.h * 0.42;
    b.drawn = piece(b.w + 2, b.h + 2, (b.round ? '<circle r="' + b.w / 2 + '" ' : '<rect x="' + -b.w / 2 + '" y="' + -b.h / 2 + '" width="' + b.w + '" height="' + b.h + '" rx="' + b.h / 2 + '" ') + shade(0x70, 0x18) + '/>' +
      '<text text-anchor="middle" dominant-baseline="central" stroke="none" font-size="' + size + '" fill-opacity="' + share(0x90) + '">' + b.label + '</text>');
  });

  // Four separate arms, each with a point on its inner end.
  var dpad = piece(DPAD + 2, DPAD + 2, [[0, -1], [0, 1], [-1, 0], [1, 0]].map(function(d) {
    var r = DPAD / 2, half = r * 0.27, outer = r * 0.98, tip = r * 0.22;
    var at = function(along, across) { return (d[0] * along - d[1] * across) + ' ' + (d[1] * along + d[0] * across); };
    return '<path d="M' + [at(tip, 0), at(tip + half, half), at(outer, half), at(outer, -half), at(tip + half, -half)].join('L') + 'Z" ' + shade(0x70, 0x18) + '/>';
  }).join(''));

  // The spinner from above: the body, and what turns: the grip round its edge and
  // the dimple that shows the turning.
  var body = null, wheel = null;
  if(bSpinner)
  {
    var r = KNOB / 2, grip = '';
    for(var i = 0; i < 24; i++) grip += '<path d="M0 ' + -r * 0.80 + 'V' + -r * 0.94 + '" transform="rotate(' + i * 15 + ')"/>';
    body = piece(KNOB + 2, KNOB + 2, '<g ' + shade(0x60, 0x14) + '><circle r="' + r + '"/><circle r="' + r * KNOB_INNER + '" fill="none"/></g>');
    wheel = piece(KNOB + 2, KNOB + 2, '<g ' + shade(0x60, 0) + '>' + grip + '</g><circle cy="' + -r * 0.44 + '" r="' + r * 0.16 + '" ' + shade(0x80, 0x30) + '/>');
  }

  // --- Layout ---

  var width = 0, height = 0, inset = { l: 0, t: 0, r: 0, b: 0 }, knob = { x: 0, y: 0 }, cross = { x: 0, y: 0 };

  function clamp(v, low, high) { return Math.max(low, Math.min(Math.max(low, high), v)); }
  function move(drawn, x, y, more) { drawn.style.transform = 'translate(' + x + 'px,' + y + 'px)' + (more || ''); }
  function moveKnob() { move(body, knob.x, knob.y); move(wheel, knob.x, knob.y, ' rotate(' + knobAngle + 'deg)'); }

  // Kept whole on the left half of the screen and below the top strip.
  function placeKnob(x, y)
  {
    var r = KNOB / 2;
    knob.x = clamp(x, inset.l + r, width / 2 - r);
    knob.y = clamp(y, inset.t + TOP_STRIP + r, height - inset.b - r);
  }

  // Centrally above the knob; below it if there is no room above. Without a
  // knob, in its place: as far in from the corner as A is from the other.
  function placeDpad()
  {
    var r = DPAD / 2;
    if(!bSpinner)
    {
      var margin = buttons[0].cy - buttons[0].h / 2;
      cross.x = inset.l + margin + r; cross.y = height - inset.b - margin - r;
    }
    else
    {
      var away = KNOB / 2 + DPAD_GAP + r, top = inset.t + TOP_STRIP;
      cross.y = knob.y - away;
      if(cross.y - r < top && knob.y + away + r <= height - inset.b) cross.y = knob.y + away;
      cross.y = Math.max(cross.y, top + r);
      cross.x = clamp(knob.x, inset.l + r, width - inset.r - r);
    }
    move(dpad, cross.x, cross.y);
  }

  function layout()
  {
    var safe = document.getElementById('safe').getBoundingClientRect(); // what the notch and the home bar leave
    width = window.innerWidth; height = window.innerHeight;
    inset = { l: safe.left, t: safe.top, r: width - safe.right, b: height - safe.bottom };
    buttons.forEach(function(b) {
      b.x = b.right ? width - inset.r - b.cx : inset.l + b.cx;
      b.y = b.top ? inset.t + b.cy : height - inset.b - b.cy;
      move(b.drawn, b.x, b.y);
    });
    if(bSpinner) { placeKnob(inset.l + knobAt[0], height - inset.b - knobAt[1]); moveKnob(); }
    placeDpad();
  }

  // --- Touch: one track for each finger ---

  var tracks = {}, spinId = null, held = 0, stick = 0, bStopped = false, bHidden = !given.shown;
  var dpadBackAt = 0;
  // The d-pad is for menus: while a thumb steers, and for a moment after, it is put away.
  function dpadAway() { return spinId !== null || performance.now() < dpadBackAt; }

  // The buttons pressed by a finger at (x, y).
  function under(x, y)
  {
    var mask = 0;
    buttons.forEach(function(b) {
      if(b.round ? Math.hypot(x - b.x, y - b.y) <= b.w / 2 + SLOP : Math.abs(x - b.x) <= b.w / 2 + SLOP && Math.abs(y - b.y) <= b.h / 2 + SLOP) mask |= b.bit;
    });
    var hit = dpadAway() ? 0 : dpadHit(x - cross.x, y - cross.y, DPAD / 2 + SLOP);
    dpadBits.forEach(function(bit, i) { if(hit & (1 << i)) mask |= bit; });
    return mask;
  }

  function down(t)
  {
    var x = t.clientX, y = t.clientY, mask = under(x, y), kind = mask ? CTRL : NONE;
    if(!mask && bSpinner && spinId === null && x < width / 2 && y > inset.t + TOP_STRIP)
    {
      // The knob goes under the thumb, fades to a ghost, and travels with it.
      kind = SPIN; spinId = t.identifier;
      setStick(0);
      placeKnob(x, y);
      draw();
    }
    tracks[t.identifier] = { kind: kind, originX: x, x: x, extremeX: x, mask: mask };
  }

  function moved(t)
  {
    var track = tracks[t.identifier];
    if(!track) return;
    if(track.kind === SPIN) { track.x = t.clientX; setStick(steer(track)); placeKnob(t.clientX, t.clientY); draw(); }
    else if(track.kind === CTRL) track.mask = under(t.clientX, t.clientY);
  }

  function up(t)
  {
    var track = tracks[t.identifier];
    delete tracks[t.identifier];
    if(!track || track.kind !== SPIN) return;
    // Letting go centres the stick; the core's flywheel carries the claw on, by the
    // Weight. The knob stays where the thumb lifted, and that is remembered.
    spinId = null; setStick(0);
    placeKnob(t.clientX, t.clientY);
    knobAt = [knob.x - inset.l, height - inset.b - knob.y];
    placed(knobAt[0], knobAt[1]);
    dpadBackAt = performance.now() + DPAD_RETURN_MS;
    setTimeout(draw, DPAD_RETURN_MS + 20);
    draw();
  }

  function updateHeld()
  {
    var want = 0;
    for(var id in tracks) if(tracks[id].kind === CTRL) want |= tracks[id].mask;
    if(given.autoFire && !bStopped && !bHidden) want |= buttons[0].bit;
    if(want === held) return;
    var changed = want ^ held;
    held = want;
    buttons.forEach(function(b) {
      if(!(changed & b.bit)) return;
      press(b.drawn.firstChild, held & b.bit);
      b.drawn.lastChild.setAttribute('fill-opacity', share(held & b.bit ? 0xEE : 0x90));
    });
    dpadBits.forEach(function(bit, i) { if(changed & bit) press(dpad.children[i], held & bit); });
    put(held, stick);
  }

  function setStick(x)
  {
    if(x === stick) return;
    stick = x;
    put(held, stick);
    draw();
  }

  function letGo()
  {
    tracks = {}; spinId = null;
    setStick(0); updateHeld(); draw();
  }

  var ended = new AbortController();
  function listen(name, act)
  {
    document.addEventListener(name, function(event) {
      event.preventDefault();
      if(!bStopped && !bHidden) { act(event); updateHeld(); }
    }, { passive: false, signal: ended.signal });
  }
  listen('touchstart', function(e) { Array.from(e.changedTouches).forEach(down); });
  listen('touchmove', function(e) { Array.from(e.touches).forEach(moved); }); // all: a resting finger may have lost its button
  listen('touchend', function(e) { Array.from(e.changedTouches).forEach(up); });
  listen('touchcancel', letGo);

  // --- What moves: the knob, and the fading. Runs only while something does. ---

  var knobAngle = 0, knobRate = 0, turnedAt = 0;
  var knobShown = 1, dpadShown = 1, fadedAt = 0, asked = false;
  var keep = knobKeep(given.weight);

  function draw() { if(!asked) { asked = true; requestAnimationFrame(frame); } }

  function frame()
  {
    asked = false;
    var now = performance.now(), dt;

    // Out quickly as the thumb comes down, back a little more gently.
    dt = fadedAt ? Math.min(now - fadedAt, 100) : 0;
    var fade = function(v, to) { return v < to ? Math.min(v + dt / FADE_IN_MS, to) : Math.max(v - dt / FADE_OUT_MS, to); };
    var knobTo = spinId === null ? 1 : KNOB_HELD_OPACITY, dpadTo = dpadAway() ? 0 : 1;
    knobShown = fade(knobShown, knobTo);
    if(dpadShown === 0) placeDpad(); // it follows the knob only while it cannot be seen
    dpadShown = fade(dpadShown, dpadTo);
    dpad.style.opacity = dpadShown;
    var bFading = knobShown !== knobTo || dpadShown !== dpadTo;
    fadedAt = bFading ? now : 0;
    if(!bSpinner) { if(bFading) draw(); return; }

    // Against the thumb, which is the way that looked right in play. Let go, it
    // runs down as the claw does.
    dt = turnedAt ? Math.min(now - turnedAt, 100) / 1000 : 0;
    if(stick !== 0) knobRate = -stick * KNOB_DEGREES_PER_SECOND;
    else if(knobRate !== 0)
    {
      knobRate *= Math.pow(keep, dt * 60);
      if(Math.abs(knobRate) < 4) knobRate = 0;
    }
    knobAngle = (knobAngle + knobRate * dt) % 360;
    turnedAt = knobRate !== 0 ? now : 0;
    body.style.opacity = wheel.style.opacity = knobShown;
    moveKnob();
    if(bFading || knobRate !== 0) draw();
  }

  var holder = document.getElementById('controls'), watch = new ResizeObserver(layout);
  layout();
  watch.observe(document.getElementById('safe'));
  window.addEventListener('resize', layout, { signal: ended.signal });
  holder.style.display = bHidden ? 'none' : '';
  updateHeld();

  // For a pause: everything is let go of, and fingers still down count for nothing afterwards.
  this.stop = function() { bStopped = true; letGo(); };
  this.go = function() { bStopped = false; updateHeld(); };
  // Put away while a controller is in use.
  this.show = function(bShown) { bHidden = !bShown; holder.style.display = bShown ? '' : 'none'; letGo(); };
  // For good, before another set takes their place.
  this.end = function() { this.stop(); ended.abort(); watch.disconnect(); holder.textContent = ''; };
}
