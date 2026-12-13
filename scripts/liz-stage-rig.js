// Studio owns the crab. Keep one independent gesture controller per perch.
function mountLizStageRig(root = document) {
  const motion = matchMedia('(prefers-reduced-motion: no-preference)');
  const doc = root.ownerDocument || root;
  const isHidden = () => Boolean(doc?.hidden);
  const canAnimate = () => motion.matches && !isHidden();
  const hosts = new Map();
  const stages = new Map();
  const pulses = new Map();

  const pulseKeyframes = [
    {transform:'scale(.66, .36)', opacity:.86},
    {transform:'scale(1)', opacity:1, offset:.24},
    {transform:'scale(1.06, .12)', opacity:.76}
  ];
  const pulseOptions = {pseudoElement:'::before', duration:480, easing:'ease-out'};
  const showDurations = {glint:1100, encore:1500, finale:2200};

  const cues = mountComposerCues(root, {get matches() { return canAnimate(); }}, 'liz',
    frame => frame.dataset.encore || frame.dataset.finale, stopPulse);

  function layer(name, parent) {
    const el = document.createElement('span');
    el.className = 'liz-' + name;
    el.setAttribute('aria-hidden', 'true');
    if (parent) parent.append(el);
    return el;
  }

  function stopPulse(frame) {
    pulses.get(frame)?.cancel();
    pulses.delete(frame);
  }

  function input(event) {
    const target = event.target?.nodeType === 3 ? event.target.parentElement : event.target;
    if (!canAnimate() || typeof target?.matches !== 'function' ||
        !(target.isContentEditable || target.matches('textarea'))) return;
    const frame = target.closest('.surface-composer');
    if (frame?.isConnected === false || typeof frame?.animate !== 'function' ||
        frame.dataset.send || frame.dataset.encore || frame.dataset.finale) return;
    stopPulse(frame);
    const pulse = frame.animate(pulseKeyframes, pulseOptions);
    pulses.set(frame, pulse);
    pulse.onfinish = () => {
      if (pulses.get(frame) === pulse) pulses.delete(frame);
    };
  }

  function sync(frame) {
    let count = 0, hasEncore = false, hasFinale = false;
    let nextStage = 'off';
    for (const entry of hosts.values()) {
      if (entry.frame !== frame) continue;
      count++;
      if (entry.effect === 'encore') hasEncore = true;
      if (entry.effect === 'finale') hasFinale = true;
      const pose = entry.cat.dataset.pose;
      if (pose === 'error') nextStage = 'flare';
      else if (pose === 'thinking' && nextStage !== 'flare') nextStage = 'rehearse';
      else if (pose === 'typing' && nextStage === 'off') nextStage = 'tempo';
    }
    if (hasEncore || hasFinale) stopPulse(frame);
    if (hasEncore) {
      if (frame.dataset.encore !== '1') frame.dataset.encore = '1';
    } else if (frame.dataset.encore !== undefined) delete frame.dataset.encore;
    if (hasFinale) {
      if (frame.dataset.finale !== '1') frame.dataset.finale = '1';
    } else if (frame.dataset.finale !== undefined) delete frame.dataset.finale;

    const stage = stages.get(frame);
    if (count === 0) {
      stage?.remove();
      stages.delete(frame);
      stopPulse(frame);
      return;
    }
    if (stage.dataset.stage !== nextStage) stage.dataset.stage = nextStage;
  }

  function attach(host) {
    const frame = host.closest('.surface-composer');
    if (!frame || hosts.has(host)) return;
    if (stages.get(frame)?.parentNode !== frame) stages.set(frame, layer('stage', frame));
    const hit = layer('cat-hit');
    const cat = layer('cat');
    const body = layer('body', cat);
    layer('lids', body);
    layer('jewel', body);
    host.append(hit, cat);
    let blink, charge, hold, end, ring, show, start;
    let suppress = false;
    const entry = {frame, cat, hit, refresh, destroy, blur};
    hosts.set(host, entry);

    function scheduleBlink() {
      clearTimeout(blink);
      delete cat.dataset.blink;
      if (!canAnimate() || cat.dataset.pose !== 'idle' || show || start) return;
      blink = setTimeout(() => {
        cat.dataset.blink = '1';
        blink = setTimeout(scheduleBlink, 115);
      }, 3200 + Math.random() * 3100);
    }

    function cancelPress() {
      clearTimeout(charge);
      clearTimeout(hold);
      start = null;
      ring?.remove();
      ring = null;
      delete cat.dataset.charge;
    }

    function blur() {
      if (!start) return;
      cancelPress();
      scheduleBlink();
    }

    function clearShow() {
      clearTimeout(end);
      show?.remove();
      show = null;
      delete entry.effect;
      delete cat.dataset.effect;
    }

    const detached = () => host.isConnected === false || frame.isConnected === false;

    function play(name) {
      cancelPress();
      if (detached()) return;
      if (name !== 'glint') cues.cancel(host, frame);
      const replay = entry.effect === name;
      clearShow();
      if (replay) {
        // Commit the neutral pose and rim before restarting their CSS animations.
        sync(frame);
        void cat.offsetWidth;
      }
      show = layer(name);
      entry.effect = cat.dataset.effect = name;
      if (name === 'glint') {
        layer('prism', show);
        layer('harmonic', show);
      } else {
        if (name === 'finale') {
          layer('crest', show);
          layer('arc', show);
        } else {
          layer('gold', show);
          layer('ruby', show);
        }
        for (let i = 0; i < 12; i++) layer('mote', show);
      }
      host.append(show);
      scheduleBlink();
      sync(frame);
      end = setTimeout(() => {
        clearShow();
        sync(frame);
        scheduleBlink();
      }, showDurations[name]);
    }

    function release(event) {
      if (!start || start.pointerId !== event.pointerId) return;
      cancelPress();
      scheduleBlink();
    }

    function abandon(event) {
      if (start && start.pointerId !== event.pointerId) return;
      suppress = false;
      release(event);
    }

    const handlers = {
      pointerdown(event) {
        event.stopPropagation();
        if (event.button !== 0 || event.isPrimary === false || !canAnimate()) return;
        suppress = false;
        cancelPress();
        start = event;
        scheduleBlink();
        charge = setTimeout(() => {
          if (detached()) return cancelPress();
          ring = layer('charge', host);
          cat.dataset.charge = '1';
        }, 110);
        hold = setTimeout(() => {
          if (detached()) return cancelPress();
          suppress = true;
          play('finale');
        }, 450);
      },
      pointermove(event) {
        if (start && start.pointerId === event.pointerId &&
            Math.hypot(event.clientX - start.clientX, event.clientY - start.clientY) > 8) {
          suppress = true;
          release(event);
        }
      },
      pointerleave: abandon,
      pointercancel: abandon,
      pointerup: release,
      click(event) {
        event.stopPropagation();
        if (canAnimate() && !suppress && !(event.detail > 1)) play('glint');
        suppress = false;
      },
      dblclick(event) {
        event.stopPropagation();
        if (canAnimate()) play('encore');
      }
    };

    function refresh(force = false) {
      const prevPose = cat.dataset.pose;
      const nextPose = host.dataset.animation || 'idle';
      if (!force && nextPose === prevPose && canAnimate()) return;
      if (!canAnimate()) {
        cancelPress();
        clearShow();
      }
      if (cat.dataset.pose !== nextPose) cat.dataset.pose = nextPose;
      cues.pose(host, frame, prevPose, nextPose);
      sync(frame);
      scheduleBlink();
    }

    function destroy() {
      cues.cancel(host, frame);
      cancelPress();
      clearShow();
      clearTimeout(blink);
      for (const [type, fn] of Object.entries(handlers)) hit.removeEventListener(type, fn);
      hit.remove();
      cat.remove();
      hosts.delete(host);
      sync(frame);
    }
    for (const [type, fn] of Object.entries(handlers)) hit.addEventListener(type, fn);
    refresh(true);
  }

  function refreshMotion() {
    cues.reset();
    for (const frame of pulses.keys()) stopPulse(frame);
    for (const entry of hosts.values()) entry.refresh(true);
  }

  function refreshVisibility() {
    if (isHidden()) {
      cues.reset();
      for (const frame of pulses.keys()) stopPulse(frame);
    }
    for (const entry of hosts.values()) entry.refresh(true);
  }

  function cancelPresses() {
    for (const entry of hosts.values()) entry.blur();
  }

  const managedRoot = /^liz-(?:cat|cat-hit|stage)(?:\s|$)/;
  function isInternal(node) {
    return typeof node.className === 'string' && node.className.startsWith('liz-');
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
        if (!contained || stages.get(entry.frame)?.parentNode !== entry.frame ||
            host.closest('.surface-composer') !== entry.frame ||
            entry.cat.parentNode !== host || entry.hit.parentNode !== host) {
          entry.destroy();
          if (contained) attach(host);
        }
      }
    }
    for (const record of records) {
      if (record.type === 'attributes') hosts.get(record.target)?.refresh();
      else for (const node of record.addedNodes) {
        if (node.nodeType !== 1 || isInternal(node) || !root.contains(node)) continue;
        if (node.matches('.ag-cs-crab')) attach(node);
        else if (node.childElementCount) node.querySelectorAll('.ag-cs-crab').forEach(attach);
      }
    }
  });
  root.querySelectorAll('.ag-cs-crab').forEach(attach);
  observer.observe(root, {subtree:true, childList:true, attributes:true, attributeFilter:['data-animation']});
  motion.addEventListener('change', refreshMotion);
  doc?.addEventListener?.('visibilitychange', refreshVisibility);
  doc?.defaultView?.addEventListener?.('blur', cancelPresses);
  root.addEventListener('input', input, {capture: true, passive: true});
  return () => {
    observer.disconnect();
    cues.destroy();
    motion.removeEventListener('change', refreshMotion);
    doc?.removeEventListener?.('visibilitychange', refreshVisibility);
    doc?.defaultView?.removeEventListener?.('blur', cancelPresses);
    root.removeEventListener('input', input, true);
    for (const entry of hosts.values()) entry.destroy();
    for (const frame of pulses.keys()) stopPulse(frame);
  };
}
