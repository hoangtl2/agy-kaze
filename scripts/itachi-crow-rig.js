// Studio owns the mascot, input, and drag. This subtree only paints its companion.
function mountItachiCrowRig(root = document) {
  const hosts = new Map();
  const motion = matchMedia('(prefers-reduced-motion: no-preference)');
  const doc = root.ownerDocument || root;
  const isHidden = () => !!doc?.hidden;
  const canAnimate = () => motion.matches && !isHidden();
  const selector = '.ag-cs-crab';
  const parts = ['tail', 'far', 'feet', 'body', 'head', 'eye', 'lid', 'tips', 'wing', 'cover', 'feather'].map(name => 'crow-' + name);
  const accentPoses = new Set(['happy', 'error', 'tickle', 'idle-wave']);
  const burningParts = ['glow', 'plasma', 'fronts', 'core', 'embers', 'sparks'];
  const susanooParts = ['shadow', 'glow', 'flames', 'avatar', 'ribs', 'slash', 'magatama', 'shock', 'sparks', 'sparks-b'];
  const bunshinDirs = ['distant-left', 'distant-right', 'left', 'up', 'right'];
  const bunshinParts = ['tail', 'body', 'head', 'wing'].map(name => 'crow-' + name);
  const abandonTypes = ['pointercancel', 'pointerleave'];
  const internalClassRe = /^(?:itachi-|bunshin-|susanoo-|ash-|crow-)/;

  function hasHost(predicate) {
    for (const entry of hosts.values()) if (predicate(entry)) return true;
    return false;
  }

  // The rim resonance ends before the last clone or aura disappears.
  const cues = mountComposerCues(root, {get matches() { return canAnimate(); }}, 'itachi', frame =>
    hasHost(entry => entry.composer === frame &&
      (entry.rig.dataset.bunshin || entry.rig.dataset.susanoo)));

  function syncFlame(flame) {
    if (!flame) return;
    let mode = 'off';
    for (const entry of hosts.values()) {
      if (entry.flame !== flame) continue;
      if (entry.state === 'error') { mode = 'flare'; break; }
      if (entry.state === 'thinking') mode = 'smolder';
      if (entry.state === 'typing' && mode === 'off') mode = 'stoke';
    }
    if (flame.dataset.flame !== mode) flame.dataset.flame = mode;
  }

  function setPose(host, entry) {
    clearTimeout(entry.timer);
    if (entry.state === 'idle') {
      clearTimeout(entry.blinkTimer);
      if (entry.rig.dataset.blink) delete entry.rig.dataset.blink;
    }
    const state = host.dataset.animation || 'idle';
    const prevPose = entry.state;
    // A completion replaces the ordinary happy feather for this pose.
    if (state === 'happy' && prevPose !== 'thinking' && canAnimate()) entry.rig.dataset.plume = '1';
    else delete entry.rig.dataset.plume;
    entry.state = state;
    cues.pose(host, entry.composer, prevPose, state);
    syncFlame(entry.flame);
    if (entry.rig.dataset.pose !== state) entry.rig.dataset.pose = state;
    delete entry.rig.dataset.beat;
    if (!canAnimate()) return;

    entry.animatePose(state);
  }

  // Pose changes reuse these callbacks. Only the deadlines change.
  function poseScheduler(entry) {
    const data = entry.rig.dataset;
    function beat(name, duration, next) {
      data.beat = name;
      entry.timer = setTimeout(next, duration);
    }
    function blink() {
      data.blink = '1';
      entry.blinkTimer = setTimeout(scheduleBlink, 110);
    }
    function scheduleBlink() {
      if (data.blink) delete data.blink;
      entry.blinkTimer = setTimeout(blink, 3600 + Math.random() * 3400);
    }
    const down = () => beat('down', 210, up);
    const up = () => beat('up', 390, down);
    const exhale = () => { data.beat = 'exhale'; };
    const inhale = () => beat('inhale', 2400, exhale);
    const settle = () => { data.beat = 'settle'; };
    return state => {
      if (state === 'typing') {
        beat('up', 160, down);
      } else if (state === 'idle' || state === 'sleeping') {
        if (state === 'idle') scheduleBlink();
        // Let the initial static pose paint before the single breath.
        entry.timer = setTimeout(inhale, 32);
      } else if (accentPoses.has(state)) {
        beat('accent', state === 'happy' ? 225 : 155, settle);
      }
    };
  }

  function endResonance(entry) {
    if (!entry.resonating) return;
    clearTimeout(entry.resonanceTimer);
    entry.resonating = false;
    const composer = entry.composer;
    if (composer?.dataset && !hasHost(other => other.composer === composer && other.resonating)) {
      delete composer.dataset.bunshin;
    }
  }

  function endSusanooResonance(entry) {
    if (!entry.susanooResonating) return;
    clearTimeout(entry.susanooResonanceTimer);
    entry.susanooResonating = false;
    const composer = entry.composer;
    if (composer?.dataset && !hasHost(other => other.composer === composer && other.susanooResonating)) {
      delete composer.dataset.susanoo;
    }
  }

  function cancelCharge(entry) {
    if (!entry.holding) return;
    clearTimeout(entry.chargeDelayTimer);
    clearTimeout(entry.holdTimer);
    entry.holding = false;
    entry.activePointerId = undefined;
    delete entry.rig.dataset.charge;
    entry.chargeRing?.remove();
    entry.chargeRing = null;
  }

  function clearSusanoo(entry) {
    if (!entry.susanoo) return;
    endSusanooResonance(entry);
    clearTimeout(entry.susanooTimer);
    entry.susanoo?.remove();
    entry.susanoo = null;
    delete entry.rig.dataset.susanoo;
    delete entry.mangekyo.dataset.susanoo;
  }

  function span(className, hidden = false) {
    const el = document.createElement('span');
    el.className = className;
    if (hidden) el.setAttribute('aria-hidden', 'true');
    return el;
  }

  function burningLayers(className) {
    const group = span(className);
    for (const part of burningParts) {
      const layer = span('ash-' + part);
      if (part === 'fronts') {
        for (let i = 0; i < 3; i++) {
          layer.append(span('ash-wave'));
        }
      }
      group.append(layer);
    }
    return group;
  }

  function endSurge(entry) {
    if (!entry.surge) return;
    clearTimeout(entry.surgeTimer);
    entry.surge?.remove();
    entry.surge = null;
  }

  function clearBunshin(entry) {
    endSurge(entry);
    endBurst(entry);
  }

  function endBurst(entry) {
    if (!entry.burst) return;
    endResonance(entry);
    clearTimeout(entry.bunshinTimer);
    entry.burst?.remove();
    entry.burst = null;
    delete entry.rig.dataset.bunshin;
    delete entry.mangekyo.dataset.bunshin;
  }

  // Only a new cast or teardown owns the press. An older aura may expire mid-hold.
  function resetCast(host, entry) {
    cancelCharge(entry);
    if (entry.mangekyo.dataset.active) {
      clearTimeout(entry.mangekyoTimer);
      delete entry.mangekyo.dataset.active;
      delete entry.rig.dataset.cast;
    }
    clearBunshin(entry);
    clearSusanoo(entry);
    cues.cancel(host, entry.composer);
  }

  const makeSusanoo = reusableArtwork(() => {
    const susanoo = span('itachi-susanoo', true);
    for (const part of susanooParts) {
      const layer = span('susanoo-' + part);
      if (part === 'flames') {
        for (let i = 0; i < 3; i++) {
          layer.append(span('susanoo-wave'));
        }
      }
      susanoo.append(layer);
    }
    return susanoo;
  });

  const makeBurst = reusableArtwork(() => {
    const burst = span('itachi-bunshin', true);
    for (const direction of bunshinDirs) {
      const clone = span('bunshin-clone');
      clone.dataset.flight = direction;
      for (const part of bunshinParts) {
        const layer = span(part);
        clone.append(layer);
      }
      burst.append(clone);
    }
    for (let i = 0; i < 6; i++) {
      const feather = span('bunshin-feather');
      feather.dataset.plume = String(i);
      burst.append(feather);
    }
    return burst;
  });

  function playSusanoo(host, entry) {
    if (host.isConnected === false || !canAnimate()) return;
    const restarting = entry.rig.dataset.susanoo || entry.rig.dataset.cast || entry.susanoo;
    resetCast(host, entry);
    // Commit cleared pose before triggering Susanoo keyframes.
    if (restarting) void entry.rig.offsetWidth;
    entry.rig.dataset.susanoo = '1';
    entry.mangekyo.dataset.susanoo = '1';
    if (entry.composer?.dataset) {
      entry.susanooResonating = true;
      entry.composer.dataset.susanoo = '1';
      entry.susanooResonanceTimer = setTimeout(() => endSusanooResonance(entry), 1400);
    }
    const susanoo = makeSusanoo();
    entry.susanoo = susanoo;
    host.append(susanoo);
    entry.susanooTimer = setTimeout(() => clearSusanoo(entry), 2250);
  }

  const makeSurge = reusableArtwork(() => burningLayers('ash-surge'));

  function playBunshin(host, entry) {
    if (host.isConnected === false || !canAnimate()) return;
    const restarting = entry.rig.dataset.bunshin || entry.rig.dataset.cast || entry.burst;
    resetCast(host, entry);
    // Commit the old pose and ripple before restarting their keyframes.
    if (restarting) void entry.rig.offsetWidth;
    entry.rig.dataset.bunshin = '1';
    entry.mangekyo.dataset.bunshin = '1';
    if (entry.composer?.dataset) {
      entry.resonating = true;
      entry.composer.dataset.bunshin = '1';
      entry.resonanceTimer = setTimeout(() => endResonance(entry), 850);
    }
    if (entry.flame) {
      for (const other of hosts.values()) {
        if (other.flame === entry.flame && other.surge) endSurge(other);
      }
      entry.surge = makeSurge();
      entry.flame.append(entry.surge);
      entry.surgeTimer = setTimeout(() => endSurge(entry), 2050);
    }
    const burst = makeBurst();
    entry.burst = burst;
    host.append(burst);
    entry.bunshinTimer = setTimeout(() => endBurst(entry), 1500);
  }

  function differentPointer(entry, event) {
    return entry.activePointerId !== undefined && event.pointerId !== undefined &&
      event.pointerId !== entry.activePointerId;
  }

  function attach(host) {
    if (hosts.has(host)) return;
    const rig = span('itachi-crow', true);
    for (const name of parts) {
      const layer = span(name);
      rig.append(layer);
    }
    const composer = host.closest('.surface-composer');
    let flame = composer?.querySelector(':scope > .itachi-amaterasu');
    if (composer && !flame) {
      flame = span('itachi-amaterasu', true);
      flame.append(burningLayers('ash-base'));
      composer.append(flame);
    }
    const hit = span('itachi-crow-hit', true);
    const mangekyo = span('itachi-mangekyo', true);
    const entry = {rig, flame, composer, hit, mangekyo, mangekyoTimer: 0, timer: 0, state: ''};
    entry.animatePose = poseScheduler(entry);
    let lastClick = -Infinity;
    let paired = false;
    let holdSuppressed = false;
    let hasCoords = false;
    let startX = 0;
    let startY = 0;
    entry.pointerDown = event => {
      event.stopPropagation();
      if (event.isPrimary === false || (event.button !== undefined && event.button !== 0)) return;
      cancelCharge(entry);
      holdSuppressed = false;
      if (!canAnimate()) return;
      entry.holding = true;
      entry.activePointerId = event.pointerId;
      hasCoords = typeof event.clientX === 'number' && typeof event.clientY === 'number';
      if (hasCoords) {
        startX = event.clientX;
        startY = event.clientY;
      }
      entry.chargeDelayTimer = setTimeout(() => {
        if (!entry.holding) return;
        if (host.isConnected === false) return cancelCharge(entry);
        entry.rig.dataset.charge = '1';
        const ring = span('itachi-charge', true);
        entry.chargeRing = ring;
        host.append(ring);
      }, 110);
      entry.holdTimer = setTimeout(() => {
        if (!entry.holding) return;
        if (host.isConnected === false) return cancelCharge(entry);
        cancelCharge(entry);
        holdSuppressed = true;
        lastClick = -Infinity;
        paired = false;
        playSusanoo(host, entry);
      }, 450);
    };
    entry.pointerMove = event => {
      if (!entry.holding || !hasCoords || differentPointer(entry, event)) return;
      if (typeof event.clientX !== 'number' || typeof event.clientY !== 'number') return;
      if (Math.hypot(event.clientX - startX, event.clientY - startY) > 8) {
        cancelCharge(entry);
      }
    };
    entry.cast = event => {
      event.stopPropagation();
      if (isHidden()) return;
      if (holdSuppressed) {
        holdSuppressed = false;
        lastClick = -Infinity;
        paired = false;
        return;
      }
      cancelCharge(entry);
      const now = Date.now();
      paired = now - lastClick <= 280;
      lastClick = paired ? -Infinity : now;
      if (paired) {
        playBunshin(host, entry);
        return;
      }
      clearSusanoo(entry);
      clearTimeout(entry.mangekyoTimer);
      if (mangekyo.dataset.active) {
        delete mangekyo.dataset.active;
        void mangekyo.offsetWidth; // Commit the reset before replaying the same CSS animation.
      }
      mangekyo.dataset.active = '1';
      rig.dataset.cast = '1';
      entry.mangekyoTimer = setTimeout(() => {
        delete mangekyo.dataset.active;
        delete rig.dataset.cast;
      }, motion.matches ? 1200 : 900);
    };
    entry.doubleClick = event => {
      event.stopPropagation();
      if (holdSuppressed) {
        holdSuppressed = false;
        lastClick = -Infinity;
        paired = false;
        return;
      }
      cancelCharge(entry);
      if (!paired) playBunshin(host, entry);
      paired = false;
      lastClick = -Infinity;
    };
    entry.release = event => {
      if (!differentPointer(entry, event)) cancelCharge(entry);
    };
    entry.abandon = event => {
      if (differentPointer(entry, event)) return;
      cancelCharge(entry);
      holdSuppressed = false;
    };
    hit.addEventListener('pointerup', entry.release);
    for (const type of abandonTypes) hit.addEventListener(type, entry.abandon);
    hit.addEventListener('dblclick', entry.doubleClick);
    hit.addEventListener('pointerdown', entry.pointerDown);
    hit.addEventListener('pointermove', entry.pointerMove);
    hit.addEventListener('click', entry.cast);
    hosts.set(host, entry);
    setPose(host, entry);
    host.append(hit, rig, mangekyo);
  }

  function detach(host, entry) {
    resetCast(host, entry);
    clearTimeout(entry.timer);
    clearTimeout(entry.blinkTimer);
    hosts.delete(host);
    if (entry.flame) {
      if (hasHost(other => other.flame === entry.flame)) syncFlame(entry.flame);
      else entry.flame.remove();
    }
    entry.hit.removeEventListener('pointerup', entry.release);
    for (const type of abandonTypes) entry.hit.removeEventListener(type, entry.abandon);
    entry.hit.removeEventListener('dblclick', entry.doubleClick);
    entry.hit.removeEventListener('click', entry.cast);
    entry.hit.removeEventListener('pointermove', entry.pointerMove);
    entry.hit.removeEventListener('pointerdown', entry.pointerDown);
    entry.hit.remove();
    entry.mangekyo.remove();
    entry.rig.remove();
  }

  function discover(node) {
    if (node.nodeType !== 1) return;
    if (isInternal(node)) return;
    if (!root.contains(node) || node.closest('.itachi-crow')) return;
    if (node.matches(selector)) attach(node);
    else if (node.childElementCount) node.querySelectorAll(selector).forEach(attach);
  }

  function cancelPresses() {
    for (const entry of hosts.values()) if (entry.holding) cancelCharge(entry);
  }

  const managedRoot = /^itachi-(?:crow|crow-hit|mangekyo|amaterasu)(?:\s|$)/;
  function isInternal(node) {
    return typeof node.className === 'string' && internalClassRe.test(node.className);
  }

  function needsReconciliation(record) {
    if (record.type !== 'childList') return false;
    // Some observer shims report moves with additions alone.
    for (const node of record.removedNodes ?? record.addedNodes) {
      if (!isInternal(node) || (record.removedNodes && managedRoot.test(node.className))) return true;
    }
    return false;
  }

  const observer = new MutationObserver(records => {
    if (records.some(needsReconciliation)) {
      for (const [host, entry] of hosts) {
        const contained = root.contains(host);
        if (!contained || entry.rig.parentNode !== host || entry.hit.parentNode !== host ||
            entry.mangekyo.parentNode !== host || (entry.flame && entry.flame.parentNode !== entry.composer) ||
            host.closest('.surface-composer') !== entry.composer) {
          detach(host, entry);
          if (contained) attach(host);
        }
      }
    }
    for (const record of records) {
      if (record.type === 'childList') record.addedNodes.forEach(discover);
      else {
        const entry = hosts.get(record.target);
        if (entry && entry.state !== (record.target.dataset.animation || 'idle')) {
          setPose(record.target, entry);
        }
      }
    }
  });
  function refreshMotion() {
    cues.reset();
    for (const [host, entry] of hosts) {
      if (!motion.matches) {
        cancelCharge(entry);
        clearBunshin(entry);
        clearSusanoo(entry);
      }
      setPose(host, entry);
    }
  }

  function refreshVisibility() {
    const hidden = isHidden();
    if (hidden) cues.reset();
    for (const [host, entry] of hosts) {
      if (hidden) resetCast(host, entry);
      setPose(host, entry);
    }
  }

  root.querySelectorAll(selector).forEach(attach);
  observer.observe(root, {subtree: true, childList: true, attributes: true, attributeFilter: ['data-animation']});
  motion.addEventListener('change', refreshMotion);
  doc?.addEventListener?.('visibilitychange', refreshVisibility);
  doc?.defaultView?.addEventListener?.('blur', cancelPresses);
  return () => {
    observer.disconnect();
    cues.destroy();
    motion.removeEventListener('change', refreshMotion);
    doc?.removeEventListener?.('visibilitychange', refreshVisibility);
    doc?.defaultView?.removeEventListener?.('blur', cancelPresses);
    for (const [host, entry] of hosts) detach(host, entry);
  };
}
