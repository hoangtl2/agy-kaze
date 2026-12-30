// Studio owns the crab. Keep one independent gesture controller per perch.
function mountLizStageRig(root = document) {
  const motion = matchMedia('(prefers-reduced-motion: no-preference)');
  const doc = root.ownerDocument || root;
  const isHidden = () => !!doc?.hidden;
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
  const eventTypes = ['pointerdown', 'pointermove', 'pointerleave', 'pointercancel', 'pointerup', 'click', 'dblclick'];
  const showDurations = {glint:1100, encore:1500, finale:2200};

  const cues = mountComposerCues(root, {get matches() { return canAnimate(); }}, 'liz',
    frame => frame.dataset.encore || frame.dataset.finale, stopPulse);

  function layer(className, parent) {
    const el = document.createElement('span');
    el.className = className;
    el.setAttribute('aria-hidden', 'true');
    if (parent) parent.append(el);
    return el;
  }

  function effect(name, first, second) {
    return reusableArtwork(() => {
      const show = layer(name);
      layer(first, show);
      layer(second, show);
      if (name !== 'liz-glint') {
        for (let i = 0; i < 12; i++) layer('liz-mote', show);
      }
      return show;
    });
  }

  const artwork = {
    glint: effect('liz-glint', 'liz-prism', 'liz-harmonic'),
    encore: effect('liz-encore', 'liz-gold', 'liz-ruby'),
    finale: effect('liz-finale', 'liz-crest', 'liz-arc')
  };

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
    // Rapid typing restarts the same 480 ms pulse on this frame.
    const running = pulses.get(frame);
    if (running?.playState === 'running') {
      running.currentTime = 0;
      return;
    }
    if (running) stopPulse(frame);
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

  function detached(host, frame) {
    return host.isConnected === false || frame.isConnected === false;
  }

  function clearShow(entry) {
    if (!entry.show) return;
    clearTimeout(entry.end);
    entry.show?.remove();
    entry.show = null;
    entry.effect = undefined;
    delete entry.cat.dataset.effect;
  }

  function attach(host) {
    if (hosts.has(host)) return;
    const frame = host.closest('.surface-composer');
    if (!frame) return;
    if (stages.get(frame)?.parentNode !== frame) stages.set(frame, layer('liz-stage', frame));
    const hit = layer('liz-cat-hit');
    const cat = layer('liz-cat');
    const body = layer('liz-body', cat);
    layer('liz-lids', body);
    layer('liz-jewel', body);
    host.append(hit, cat);
    let blink, charge, hold, ring, start;
    let suppress = false;
    const entry = {frame, cat, hit, refresh, destroy, blur};
    hosts.set(host, entry);

    function blinkOnce() {
      cat.dataset.blink = '1';
      blink = setTimeout(scheduleBlink, 115);
    }

    function scheduleBlink() {
      if (blink !== undefined) {
        clearTimeout(blink);
        blink = undefined;
        if (cat.dataset.blink) delete cat.dataset.blink;
      }
      if (cat.dataset.pose === 'idle' && !entry.show && !start && canAnimate()) {
        blink = setTimeout(blinkOnce, 3200 + Math.random() * 3100);
      }
    }

    function cancelPress() {
      if (!start) return;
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

    function play(name) {
      cancelPress();
      if (detached(host, frame)) return;
      if (name !== 'glint') {
        cues.cancel(host, frame);
        cues.atmosphere(name === 'finale' ? 'finale' : 'burst');
      }
      const replay = entry.effect === name;
      clearShow(entry);
      if (replay) {
        // Commit the neutral pose and rim before restarting their CSS animations.
        sync(frame);
        void cat.offsetWidth;
      }
      const show = entry.show = artwork[name]();
      entry.effect = cat.dataset.effect = name;
      host.append(show);
      scheduleBlink();
      sync(frame);
      entry.end = setTimeout(finishShow, showDurations[name]);
    }

    function finishShow() {
      clearShow(entry);
      sync(frame);
      scheduleBlink();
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
          if (detached(host, frame)) return cancelPress();
          ring = layer('liz-charge', host);
          cat.dataset.charge = '1';
        }, 110);
        hold = setTimeout(() => {
          if (detached(host, frame)) return cancelPress();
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
        clearShow(entry);
      }
      if (cat.dataset.pose !== nextPose) cat.dataset.pose = nextPose;
      cues.pose(host, frame, prevPose, nextPose);
      sync(frame);
      scheduleBlink();
    }

    function destroy() {
      cues.detach(host);
      cues.cancel(host, frame);
      cancelPress();
      clearShow(entry);
      clearTimeout(blink);
      for (const type of eventTypes) hit.removeEventListener(type, handlers[type]);
      hit.remove();
      cat.remove();
      hosts.delete(host);
      sync(frame);
    }
    for (const type of eventTypes) hit.addEventListener(type, handlers[type]);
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
