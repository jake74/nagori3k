// The page's side of a running game (docs/ios-app.md). The core runs on
// threads of its own (core/tools/wasm/host.cpp) and draws on the canvas itself.
// This thread plays the sound the core leaves in a ring of shared memory,
// writes the buttons held into a shared word, and hands changed saves to the
// app. The app calls nuancePause and nuanceResume.
//
// Told to the app: "running", "paused", "failed", "save" (name, data), "log"
// and, if config.report is set, "stat" once a second.
'use strict';

var app = window.webkit.messageHandlers.app;
function tell(kind, text) { app.postMessage({ kind: kind, text: text || '' }); }

// config.json, from the app: { game, options: [], env: {}, saves: { name: base64 }, volume, report }
var config = null;

// Offsets in the Shared structure of host.cpp.
var BUTTONS = 0, STATE = 1, AUDIO_WRITE = 2, AUDIO_READ = 3, RETRO_FRAMES = 4, GAME_FRAMES = 5, AUDIO_LOST = 6, RING_FRAMES = 7, PAUSE = 8, PAUSED = 9, RING = 64;
var shared = 0; // address, once the core is up

// Fresh views each time: the memory may have grown since the last look.
function words() { return new Int32Array(Module.wasmMemory.buffer, shared, 16); }

// --- Sound ---

var audio = null, audioSilence = 0, audioPlayed = 0, audioPeak = 0, bPrimed = false;

function startAudio()
{
  audio = new AudioContext({ sampleRate: 32000, latencyHint: 'interactive' });
  var node = audio.createScriptProcessor(1024, 0, 2), gain = audio.createGain();
  gain.gain.value = config.volume;
  node.onaudioprocess = function(event) {
    var left = event.outputBuffer.getChannelData(0), right = event.outputBuffer.getChannelData(1), n = left.length, got = 0;
    if(shared)
    {
      var w = words(), ringFrames = w[RING_FRAMES];
      var read = Atomics.load(w, AUDIO_READ) >>> 0, have = ((Atomics.load(w, AUDIO_WRITE) >>> 0) - read) >>> 0;
      var ring = new Int16Array(Module.wasmMemory.buffer, shared + RING, ringFrames * 2);
      // A sixteenth of a second in hand before playing (again): a batch that
      // comes late is then not heard as a click.
      if(!bPrimed && have >= 2048) bPrimed = true;
      if(bPrimed && have < n) bPrimed = false;
      got = bPrimed ? n : 0;
      for(var i = 0; i < got; i++)
      {
        var at = ((read + i) & (ringFrames - 1)) * 2;
        left[i] = ring[at] / 32768; right[i] = ring[at + 1] / 32768;
        audioPeak = Math.max(audioPeak, Math.abs(ring[at]));
      }
      Atomics.store(w, AUDIO_READ, (read + got) | 0);
    }
    for(var j = got; j < n; j++) left[j] = right[j] = 0;
    audioPlayed += got; audioSilence += n - got;
  };
  node.connect(gain); gain.connect(audio.destination);
  audio.resume();
}

// --- Saves: files the core writes in /saves, which is memory only ---

var saved = {}; // name: the time of the version the app has

function sendSaves()
{
  if(!shared) return;
  Module.FS.readdir('/saves').forEach(function(name) {
    // The core writes to a .tmp and renames it, so any other file is whole.
    if(name[0] === '.' || /\.tmp$/.test(name)) return;
    var time = Module.FS.stat('/saves/' + name).mtime.getTime();
    if(saved[name] === time) return;
    var bytes = Module.FS.readFile('/saves/' + name), text = '';
    for(var i = 0; i < bytes.length; i += 32768) text += String.fromCharCode.apply(null, bytes.subarray(i, i + 32768));
    app.postMessage({ kind: 'save', text: name, data: btoa(text) });
    saved[name] = time;
  });
}

// --- Pause ---

var bPause = false, bFailed = false;

// Tells the app "paused" once the core stands still, its saves are with the app
// and the sound is off: only then may the app be suspended, or the page dropped.
// A game that is still loading stops before its first frame.
function nuancePause()
{
  bPause = true;
  if(shared) { Atomics.store(words(), BUTTONS, 0); Atomics.store(words(), PAUSE, 1); }
  var sound = audio ? audio.suspend().catch(function() {}) : Promise.resolve();
  (function look() {
    if(!bPause) return; // going on already
    if(!bFailed && !(shared && Atomics.load(words(), PAUSED) === 1)) { setTimeout(look, 5); return; }
    sendSaves();
    Promise.race([sound, new Promise(function(r) { setTimeout(r, 500); })]).then(function() { if(bPause) tell('paused'); });
  })();
}

function nuanceResume()
{
  bPause = false; bPrimed = false; last = null;
  if(audio) audio.resume().catch(function(e) { tell('log', 'page: sound did not come back: ' + e); });
  if(shared) Atomics.store(words(), PAUSE, 0);
}

// --- Buttons. A finger may slide from one to another. ---

var buttons = Array.from(document.querySelectorAll('#pad b'));

function touched(event)
{
  event.preventDefault();
  var on = Array.from(event.touches).map(function(t) { return document.elementFromPoint(t.clientX, t.clientY); }), held = 0;
  buttons.forEach(function(b) {
    var bHeld = on.indexOf(b) >= 0;
    b.classList.toggle('held', bHeld);
    if(bHeld) held |= 1 << Number(b.dataset.button);
  });
  if(shared && !bPause) Atomics.store(words(), BUTTONS, held);
}
['touchstart', 'touchmove', 'touchend', 'touchcancel'].forEach(function(n) { document.addEventListener(n, touched, { passive: false }); });

// --- Once a second: saves, and the figures if they are asked for ---

var last = null, began = 0;

function second()
{
  if(!shared || bPause) return;
  sendSaves();
  if(!config.report) return;
  var w = words(), now = performance.now();
  var s = { t: now, retro: w[RETRO_FRAMES] >>> 0, game: w[GAME_FRAMES] >>> 0, played: audioPlayed, silence: audioSilence, lost: w[AUDIO_LOST] >>> 0 };
  if(last)
  {
    var rate = function(name) { return ((s[name] - last[name]) * 1000 / (s.t - last.t)); };
    tell('stat', 't ' + ((now - began) / 1000).toFixed(0) + ' s: game ' + rate('game').toFixed(1) + ' fps, drawn ' + rate('retro').toFixed(1) +
      ' fps, sound (peak ' + audioPeak + ') played ' + rate('played').toFixed(0) + '/s silence ' + rate('silence').toFixed(0) + '/s lost ' + (s.lost - last.lost) +
      ', game frame ' + s.game + ', memory ' + (Module.wasmMemory.buffer.byteLength >> 20) + ' MB');
    audioPeak = 0;
  }
  last = s;
}

// --- Starting the core ---

function failed(why) { if(!bFailed) { bFailed = true; tell('failed', why); } }

var Module = {
  canvas: document.getElementById('canvas'),
  print: function(text) { tell('log', text); },
  printErr: function(text) { tell('log', text); },
  onAbort: function(what) { failed('aborted: ' + what); },
  onRuntimeInitialized: function() {
    shared = Module._nuance_host_shared();
    if(bPause) Atomics.store(words(), PAUSE, 1); // asked while the core was on its way
    for(var name in Module.nuanceSaves) saved[name] = Module.FS.stat('/saves/' + name).mtime.getTime();
    began = performance.now();
    var timer = setInterval(function() {
      var state = words()[STATE];
      if(state === 0) return;
      clearInterval(timer);
      if(state === 1) tell('running'); else failed('the core could not load the game');
    }, 100);
    setInterval(second, 1000);
  }
};

window.addEventListener('error', function(e) { tell('log', 'page error: ' + e.message + ' at ' + e.filename + ':' + e.lineno); });

fetch('config.json').then(function(r) { return r.json(); }).then(function(given) {
  config = given;
  Module.arguments = ['0', config.game].concat(config.options);
  Module.nuanceEnv = config.env;
  Module.nuanceSaves = {};
  for(var name in config.saves) Module.nuanceSaves[name] = Uint8Array.from(atob(config.saves[name]), function(c) { return c.charCodeAt(0); });
  startAudio();
  var script = document.createElement('script');
  script.src = 'nuance_wasm.js';
  script.onerror = function() { failed('nuance_wasm.js did not load'); };
  document.body.appendChild(script);
}).catch(function(e) { failed('no config: ' + e); });
