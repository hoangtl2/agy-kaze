#!/usr/bin/env node
import {readFileSync} from 'node:fs';
import vm from 'node:vm';
import {performance} from 'node:perf_hooks';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

const usage = `Usage: bench-runtime.mjs [--json] [--strict] [--iterations N] [-h|--help]
  --iterations N or --iterations=N  Stress cycles per preset (1–100000, default 200)
  --json          Print one JSON report
  --strict        Exit 1 on a behavior, allocation or teardown failure
  Run Node with --expose-gc to include process heap snapshots after GC.`;
let iterations = 200, json = false, strict = false;
const args = process.argv.slice(2);
for (let i = 0; i < args.length; i++) {
  const arg = args[i];
  if (arg === '--json') json = true;
  else if (arg === '--strict') strict = true;
  else if (arg === '-h' || arg === '--help') {
    console.log(usage);
    process.exit(0);
  } else if (arg === '--iterations' || arg.startsWith('--iterations=')) {
    const value = arg === '--iterations' ? args[++i] : arg.slice('--iterations='.length);
    iterations = Number(value);
    if (!/^\d+$/.test(value) || iterations < 1 || iterations > 100000) {
      console.error(`Invalid --iterations value\n${usage}`);
      process.exit(2);
    }
  } else {
    console.error(`Invalid argument: ${arg}\n${usage}`);
    process.exit(2);
  }
}

const dir = path.dirname(fileURLToPath(import.meta.url));
const source = file => readFileSync(path.join(dir, file), 'utf8');
const cues = source('composer-cues.js');
const elapsed = start => Number((performance.now() - start).toFixed(3));

function harness() {
  const observers = new Set();
  const timers = new Map();
  const listeners = [];
  const stats = {createdNodes:0, detachedNodes:0, timerStarts:0, domNodes:0, peakDomNodes:0, peakTimers:0, closestCalls:0, querySelectorAllCalls:0, reflowReads:0};
  let now = 0, nextId = 0;

  // Run callbacks in deadline order, including timers scheduled by other callbacks.
  function tick(ms) {
    const end = now + ms;
    for (;;) {
      let next;
      for (const timer of timers.values()) {
        if (timer.at <= end && (!next || timer.at < next.at)) next = timer;
      }
      if (!next) break;
      timers.delete(next.id);
      now = next.at;
      next.fn();
    }
    now = end;
  }

  const capture = options => options === true || Boolean(options?.capture);
  class Target {
    addEventListener(type, fn, options) {
      listeners.push({target:this, type, fn, capture:capture(options)});
    }
    removeEventListener(type, fn, options) {
      const i = listeners.findIndex(l => l.target === this && l.type === type &&
        l.fn === fn && l.capture === capture(options));
      if (i !== -1) listeners.splice(i, 1);
    }
    emit(type, props = {}) {
      const event = {target:this, button:0, pointerId:1, stopPropagation() {}, ...props};
      for (const l of listeners) {
        if (l.type === type && (l.target === this || (l.target === document && l.capture))) l.fn(event);
      }
    }
  }

  class Element extends Target {
    constructor(tag, className = '') {
      super();
      this.tag = tag;
      this.className = className;
      this.nodeType = 1;
      this.dataset = {};
      this.children = [];
      this.parentNode = null;
      this.isConnected = false;
    }
    setAttribute() {} // aria-hidden has no effect on the selectors below.
    get childElementCount() { return this.children.length; }
    get offsetWidth() { stats.reflowReads++; return 100; }
    connect(value) {
      if (this.isConnected === value) return;
      this.isConnected = value;
      if (!value) stats.detachedNodes++;
      stats.domNodes += value ? 1 : -1;
      stats.peakDomNodes = Math.max(stats.peakDomNodes, stats.domNodes);
      for (const child of this.children) child.connect(value);
    }
    append(...nodes) {
      for (const node of nodes) {
        node.remove();
        this.children.push(node);
        node.parentNode = this;
        node.connect(this.isConnected);
      }
    }
    remove() {
      if (!this.parentNode) return;
      const siblings = this.parentNode.children;
      siblings.splice(siblings.indexOf(this), 1);
      this.parentNode = null;
      this.connect(false);
    }
    contains(node) {
      for (; node; node = node.parentNode) if (node === this) return true;
      return false;
    }
    matches(selector) {
      return selector.split(',').some(part => {
        const s = part.trim();
        return s === this.tag || s === '.' + this.className ||
          (this.tag === 'button' && s === 'button[type="submit"]');
      });
    }
    closest(selector) {
      stats.closestCalls++;
      for (let node = this; node; node = node.parentNode) if (node.matches(selector)) return node;
      return null;
    }
    querySelector(selector) {
      return this.children.find(child => child.matches(selector.replace(/^:scope > /, '')));
    }
    querySelectorAll(selector) {
      stats.querySelectorAllCalls++;
      const result = [];
      function visit(node) {
        for (const child of node.children) {
          if (child.matches(selector)) result.push(child);
          visit(child);
        }
      }
      visit(this);
      return result;
    }
  }

  const document = new Element('#document');
  document.defaultView = new Target();
  document.createElement = tag => { stats.createdNodes++; return new Element(tag); };
  document.hidden = false;
  document.isConnected = true;
  const fixture = [document];
  function addComposer() {
    const frame = new Element('div', 'surface-composer');
    const host = new Element('div', 'ag-cs-crab');
    const editor = new Element('textarea');
    const button = new Element('button');
    editor.value = 'Tiếng Việt';
    host.dataset.animation = 'idle';
    document.append(frame);
    frame.append(host, editor, button);
    fixture.push(frame, host, editor, button);
    return {frame, host, editor, button};
  }
  const {frame, host, editor, button} = addComposer();
  const motion = new Target();
  motion.matches = true;
  const context = vm.createContext({
    document, matchMedia:() => motion,
    Date:{now:() => now},
    MutationObserver:class {
      constructor(fn) { this.notify = fn; }
      observe() { observers.add(this); }
      disconnect() { observers.delete(this); }
    },
    setTimeout(fn, delay) {
      stats.timerStarts++;
      const id = ++nextId;
      timers.set(id, {id, fn, at:now + delay});
      stats.peakTimers = Math.max(stats.peakTimers, timers.size);
      return id;
    },
    clearTimeout(id) { timers.delete(id); }
  });
  vm.runInContext('Math.random = () => 0.5', context);
  function notify(records) {
    for (const observer of observers) observer.notify(records);
  }
  function pose(value, target = host) {
    target.dataset.animation = value;
    notify([{type:'attributes', target, attributeName:'data-animation'}]);
  }
  function residuals() {
    const leaks = {
      observers:observers.size, timers:timers.size, listeners:listeners.length,
      nodes:stats.domNodes - fixture.filter(el => el !== document && el.isConnected).length,
      datasetKeys:fixture.reduce((n, el) => n + Object.keys(el.dataset)
        .filter(key => el.className !== 'ag-cs-crab' || key !== 'animation').length, 0)
    };
    leaks.total = Object.values(leaks).reduce((a,b) => a+b, 0);
    return leaks;
  }
  return {context, document, frame, host, editor, button, timers, stats, tick, notify, pose, addComposer, residuals};
}

// Wall time covers JS and synthetic timer callbacks, never the simulated delay.
// Keep the profile separate from the original single- and two-host budgets.
function profileActions(code, hitSelector, check) {
  const {context, host, frame, editor, tick, pose, stats, residuals} = harness();
  const unmount = vm.runInContext(code, context);
  const hit = host.querySelector(hitSelector);
  const baseline = stats.domNodes;
  const phases = {};
  let pulses = 0, rewinds = 0, activePulses = 0;
  // Only model the running WAAPI pulse and cancellation, not rendering cost.
  frame.animate = () => {
    pulses++;
    activePulses++;
    return {
      playState:'running',
      set currentTime(value) { if (value === 0) rewinds++; },
      cancel() { activePulses--; }
    };
  };

  function measure(name, action) {
    const samples = new Float64Array(iterations);
    stats.createdNodes = stats.detachedNodes = stats.timerStarts = 0;
    for (let i = 0; i < iterations; i++) {
      const start = performance.now();
      action();
      samples[i] = (performance.now() - start) * 1000;
    }
    samples.sort();
    const quantile = q => Number(samples[Math.ceil(q * iterations) - 1].toFixed(3));
    phases[name] = {
      medianUs:quantile(.5), p95Us:quantile(.95), p99Us:quantile(.99),
      createdNodes:stats.createdNodes, detachedNodes:stats.detachedNodes, timerStarts:stats.timerStarts
    };
    check(stats.domNodes === baseline, name + ' left transient nodes attached');
  }

  measure('idle', () => tick(6000));
  pose('typing');
  measure('typing', () => { editor.emit('input'); tick(100); });
  pose('waking');
  measure('click', () => { hit.emit('click'); tick(2300); });
  measure('doubleClick', () => { hit.emit('dblclick'); tick(2300); });
  measure('longPress', () => {
    hit.emit('pointerdown');
    tick(450);
    hit.emit('pointerup');
    hit.emit('click');
    tick(2300);
  });
  measure('pointerMove', () => {
    hit.emit('pointerdown', {clientX:0, clientY:0});
    hit.emit('pointermove', {clientX:12, clientY:0});
    tick(500);
    hit.emit('pointercancel');
  });
  // One synchronous job keeps the weakly referenced artwork alive. In a
  // browser GC is free to reclaim it between real user interactions.
  for (const key of ['doubleClick', 'longPress']) {
    const phase = phases[key];
    const rings = key === 'longPress' ? iterations : 0;
    const artworkSize = (phase.detachedNodes - rings) / iterations;
    check(artworkSize > 0 && phase.createdNodes === artworkSize + rings,
      key + ' missing artwork or rebuilding the same subtree');
  }
  check(phases.pointerMove.createdNodes === 0, 'drag did not cancel hold');
  if (hitSelector === '.liz-cat-hit') {
    check(pulses === 1 && rewinds === iterations - 1, 'typing pulse was not reused');
  }
  unmount();
  check(activePulses === 0 && residuals().total === 0, 'action profile leaked resources');
  return phases;
}

const failures = [];
function benchmark(name, file, mount, hitSelector, prefixes, nodeBudget) {
  const {context, document, frame, host, editor, button, timers, stats, tick, notify, pose, addComposer, residuals} = harness();
  const code = `${cues}\n${source(file)}\n${mount}()`;
  const unmount = vm.runInContext(code, context);
  const hit = host.querySelector(hitSelector);
  const before = failures.length;
  function check(condition, message) {
    if (!condition) failures.push(`${name}: ${message}`);
  }

  // Each delivery sees the current pose. A single large batch would see only the last one.
  stats.closestCalls = stats.querySelectorAllCalls = 0;
  const start = performance.now();
  for (let i = 0; i < iterations; i++) {
    for (const value of ['idle','idle','typing','typing','thinking','thinking','happy','happy','error','idle']) pose(value);
  }
  const {closestCalls, querySelectorAllCalls} = stats;
  check(!closestCalls && !querySelectorAllCalls, 'attribute mutations traversed the DOM');

  // Connected, nonempty subtrees would trigger discovery scans without the prefix guard.
  const addedNodes = Array.from({length:10}, (_, i) => {
    const node = document.createElement('span');
    node.className = prefixes[i % prefixes.length] + '-noise';
    node.append(document.createElement('span'));
    return node;
  });
  for (let i = 0; i < iterations; i++) {
    host.append(...addedNodes);
    notify([{type:'childList', target:host, addedNodes}]);
    for (const node of addedNodes) node.remove();
    notify([{type:'childList', target:host, addedNodes:[], removedNodes:addedNodes}]);
  }
  const noise = {ms:elapsed(start), closestCalls, querySelectorAllCalls,
    internalClosestCalls:stats.closestCalls - closestCalls,
    internalQuerySelectorAllCalls:stats.querySelectorAllCalls - querySelectorAllCalls};
  check(noise.internalClosestCalls === 0 && !noise.internalQuerySelectorAllCalls,
    'internal mutations triggered traversal');

  stats.peakDomNodes = stats.domNodes;
  stats.peakTimers = timers.size;
  stats.reflowReads = 0;
  const thrashStart = performance.now();
  for (let i = 0; i < iterations; i++) {
    if (i) tick(2250); // Let the previous hold expire so both send paths can play.
    editor.emit('keydown', {key:'Enter', isComposing:true});
    editor.emit('keydown', {key:'Enter', keyCode:229});
    editor.emit('keydown', {key:'Enter'});
    tick(125);
    button.emit('click');
    for (const value of ['idle','typing','thinking','happy','error','idle']) pose(value);
    hit.emit('click');
    hit.emit('dblclick');
    hit.emit('pointerdown');
    tick(110);
    hit.emit('pointercancel');
    hit.emit('pointerdown');
    tick(450);
    hit.emit('pointerup');
    hit.emit('click'); // Suppressed after a hold.
  }
  const thrash = {ms:elapsed(thrashStart), peakDomNodes:stats.peakDomNodes,
    peakTimers:stats.peakTimers, reflowReads:stats.reflowReads};
  check(thrash.reflowReads <= iterations, 'more than one layout read per cycle');
  check(thrash.peakDomNodes <= nodeBudget, `peak DOM nodes exceeded ${nodeBudget}`);

  document.hidden = true;
  document.emit('visibilitychange');
  const hiddenTimers = timers.size;
  check(hiddenTimers === 0, 'timers remained while hidden');
  document.hidden = false;
  document.emit('visibilitychange');
  const resumedTimers = timers.size;
  check(resumedTimers > hiddenTimers, 'idle timers did not resume');
  // Keep idle timers out of the charge checks. Measure two frames separately
  // from the single-host thrash budget above.
  pose('waking');
  const second = addComposer();
  notify([{type:'childList', target:document, addedNodes:[second.frame], removedNodes:[]}]);
  pose('waking', second.host);
  const otherHit = second.host.querySelector(hitSelector);
  const prefix = '.' + prefixes[0];
  const rigSelector = prefix + (name === '1-Liz' ? '-cat' : '-crow');
  const effect = name === '1-Liz' ? 'finale' : 'susanoo';
  const charged = (node, active) =>
    Boolean(node.querySelector(prefix + '-charge')) === active &&
    node.querySelector(rigSelector).dataset.charge === (active ? '1' : undefined);

  editor.emit('compositionstart');
  editor.emit('keydown', {key:'Enter'});
  const imeBlocked = !frame.dataset.send && !frame.querySelector(prefix + '-send');
  editor.emit('compositionend');
  editor.emit('keydown', {key:'Enter'});
  const imeResumed = frame.dataset.send === '1' && !!frame.querySelector(prefix + '-send') &&
    !second.frame.dataset.send;
  check(imeBlocked && imeResumed, 'composition did not gate Enter on the active frame');
  tick(500);

  hit.emit('pointerdown');
  otherHit.emit('pointerdown', {pointerId:2});
  tick(110);
  const charging = charged(host, true) && charged(second.host, true) && timers.size === 2;
  document.defaultView.emit('blur');
  const blurTimers = timers.size;
  const cleared = charged(host, false) && charged(second.host, false);
  tick(450);
  const blurCancelled = charging && cleared && blurTimers === 0 &&
    !frame.dataset[effect] && !second.frame.dataset[effect];
  check(blurCancelled, 'blur failed to cancel charge rings and hold timers');

  const first = {host, frame};
  let isolatedCycles = 0;
  for (let i = 0; i < iterations; i++) {
    hit.emit('pointerdown');
    otherHit.emit('pointerdown', {pointerId:2});
    tick(110);
    const reverse = i % 2;
    const bothCharging = charged(host, true) && charged(second.host, true);
    const cancelled = reverse ? second : first;
    const held = reverse ? first : second;
    (reverse ? otherHit : hit).emit('pointercancel', {pointerId:reverse ? 2 : 1});
    const isolated = bothCharging && charged(cancelled.host, false) && charged(held.host, true);
    tick(340);
    if (isolated && !cancelled.frame.dataset[effect] && held.frame.dataset[effect] === '1' &&
        held.host.querySelector(prefix + '-' + effect)) isolatedCycles++;
    tick(2250);
  }
  check(isolatedCycles === iterations, 'gestures crossed composer boundaries');
  const stress = {imeBlocked, imeResumed, blurCancelled, blurTimers, isolatedCycles};

  second.editor.emit('keydown', {key:'Enter'});
  otherHit.emit('pointerdown', {pointerId:2});
  // Unmount with a live cue and pending hold to exercise synchronous cleanup.
  editor.emit('keydown', {key:'Enter'});
  hit.emit('pointerdown');
  tick(110);
  unmount();
  const leaks = residuals();
  check(leaks.total === 0, `teardown left ${JSON.stringify(leaks)}`);
  const phases = profileActions(code, hitSelector, check);
  return {ok:before === failures.length, noise, thrash, stress, phases, hiddenTimers, resumedTimers, leaks};
}

async function heapAfterGC() {
  if (!global.gc) return null;
  // Let the VM finish its job and release weak references before sampling.
  await new Promise(resolve => setImmediate(resolve));
  global.gc();
  return process.memoryUsage().heapUsed;
}

const heapBefore = await heapAfterGC();
// Budgets include four fixture elements plus the rig, its largest effect and charge ring.
const presets = {
  '1-Liz':benchmark('1-Liz', 'liz-stage-rig.js', 'mountLizStageRig', '.liz-cat-hit', ['liz'], 32),
  Itachi:benchmark('Itachi', 'itachi-crow-rig.js', 'mountItachiCrowRig', '.itachi-crow-hit', ['itachi','crow'], 80)
};
const memory = {initialPostGcBytes:heapBefore, finalPostGcBytes:await heapAfterGC(),
  peakRssKiB:process.resourceUsage().maxRSS};
const ok = !failures.length;
if (json) {
  console.log(JSON.stringify({schemaVersion:1, ok, iterations, presets, memory, failures}));
} else {
  const rows = [['Preset','Noise ms','Thrash ms','Peak DOM','Peak timers','Reflows','Hidden timers','Leaks','Status']];
  for (const [name, {noise, thrash, hiddenTimers, leaks, ok}] of Object.entries(presets)) {
    rows.push([name, noise.ms.toFixed(3), thrash.ms.toFixed(3), thrash.peakDomNodes,
      thrash.peakTimers, thrash.reflowReads, hiddenTimers, leaks.total, ok ? 'PASS' : 'FAIL']);
  }
  const widths = rows[0].map((_, i) => Math.max(...rows.map(row => String(row[i]).length)));
  console.log(`Runtime benchmark (${iterations} cycles per preset)`);
  for (const row of rows) console.log(row.map((v,i) => String(v).padStart(widths[i])).join('  '));
  console.log('Preset  Action  Median/P95/P99 (us)  Created  Detached  Timers');
  for (const [name, {phases}] of Object.entries(presets)) {
    for (const [key, p] of Object.entries(phases)) {
      console.log(name, key, `${p.medianUs}/${p.p95Us}/${p.p99Us}`, p.createdNodes, p.detachedNodes, p.timerStarts);
    }
  }
  console.log(`Node peak RSS: ${memory.peakRssKiB} KiB`);
  if (heapBefore !== null) console.log(`Node heap after GC (bytes): ${heapBefore} -> ${memory.finalPostGcBytes}`);
  for (const failure of failures) console.error(failure);
}
if (strict && !ok) process.exitCode = 1;
