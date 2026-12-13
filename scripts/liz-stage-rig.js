// Studio owns the crab. Keep one independent gesture controller per perch.
function mountLizStageRig(root = document) {
  const motion = matchMedia('(prefers-reduced-motion: no-preference)');
  const doc = root.ownerDocument || root;
  const isHidden = () => Boolean(doc?.hidden);
  const canAnimate = () => motion.matches && !isHidden();
  const hosts = new Map();
  const stages = new Map();
  const pulses = new Map();

  const cues = mountComposerCues(root, {get matches() { return canAnimate(); }}, 'liz',
    frame => frame.dataset.encore || frame.dataset.finale, stopPulse);

  function layer(name, parent) {
    const el = document.createElement('span');
    el.className = 'liz-' + name;
    el.setAttribute('aria-hidden', 'true');
    parent.append(el);
    return el;
  }

  function stopPulse(frame) {
    pulses.get(frame)?.cancel();
    pulses.delete(frame);
  }

  function input({target}) {
    if (!canAnimate() || typeof target?.matches !== 'function' ||
        !(target.isContentEditable || target.matches('textarea'))) return;
    const frame = target.closest('.surface-composer');
    if (typeof frame?.animate !== 'function' || frame.dataset.send || frame.dataset.encore || frame.dataset.finale) return;
    stopPulse(frame);
    const pulse = frame.animate([
      {transform:'scale(.66, .36)', opacity:.86},
      {transform:'scale(1)', opacity:1, offset:.24},
      {transform:'scale(1.06, .12)', opacity:.76}
    ], {pseudoElement:'::before', duration:480, easing:'ease-out'});
    pulses.set(frame, pulse);
    pulse.onfinish = () => {
      if (pulses.get(frame) === pulse) pulses.delete(frame);
    };
  }

  function sync(frame) {
    const entries = [...hosts.values()].filter(entry => entry.frame === frame);
    const stage = stages.get(frame);
    for (const name of ['encore', 'finale']) {
      if (entries.some(entry => entry.effect === name)) {
        stopPulse(frame);
        frame.dataset[name] = '1';
      } else delete frame.dataset[name];
    }
    if (!entries.length) {
      stage.remove();
      stages.delete(frame);
      stopPulse(frame);
      return;
    }
    const poses = entries.map(entry => entry.cat.dataset.pose);
    stage.dataset.stage = poses.includes('error') ? 'flare' : poses.includes('thinking') ? 'rehearse'
      : poses.includes('typing') ? 'tempo' : 'off';
  }

  function attach(host) {
    const frame = host.closest('.surface-composer');
    if (!frame || hosts.has(host)) return;
    if (!stages.has(frame)) stages.set(frame, layer('stage', frame));
    const hit = layer('cat-hit', host);
    const cat = layer('cat', host);
    const body = layer('body', cat);
    layer('lids', body);
    layer('jewel', body);
    let blink, charge, hold, end, ring, show, start;
    let suppress = false;
    const entry = {frame, cat, hit, refresh, destroy};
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

    function clearShow() {
      clearTimeout(end);
      show?.remove();
      show = null;
      delete entry.effect;
      delete cat.dataset.effect;
    }

    function play(name) {
      cancelPress();
      if (name !== 'glint') cues.cancel(host, frame);
      const replay = entry.effect === name;
      clearShow();
      if (replay) {
        // Commit the neutral pose and rim before restarting their CSS animations.
        sync(frame);
        void cat.offsetWidth;
        if (name !== 'glint') void frame.offsetWidth;
      }
      show = layer(name, host);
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
      scheduleBlink();
      sync(frame);
      end = setTimeout(() => {
        clearShow();
        sync(frame);
        scheduleBlink();
      }, {glint:1100, encore:1500, finale:2200}[name]);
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
          ring = layer('charge', host);
          cat.dataset.charge = '1';
        }, 110);
        hold = setTimeout(() => {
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
      cat.dataset.pose = nextPose;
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

  const observer = new MutationObserver(records => {
    if (records.some(record => record.type === 'childList')) {
      for (const [host, entry] of hosts) {
        if (!root.contains(host) || host.closest('.surface-composer') !== entry.frame ||
            entry.cat.parentNode !== host || entry.hit.parentNode !== host) {
          entry.destroy();
          if (root.contains(host)) attach(host);
        }
      }
    }
    for (const record of records) {
      if (record.type === 'attributes') hosts.get(record.target)?.refresh();
      else for (const node of record.addedNodes) {
        if (node.nodeType !== 1 ||
            (typeof node.className === 'string' && node.className.startsWith('liz-')) ||
            !root.contains(node)) continue;
        if (node.matches('.ag-cs-crab')) attach(node);
        else if (node.childElementCount) node.querySelectorAll('.ag-cs-crab').forEach(attach);
      }
    }
  });
  root.querySelectorAll('.ag-cs-crab').forEach(attach);
  observer.observe(root, {subtree:true, childList:true, attributes:true, attributeFilter:['data-animation']});
  motion.addEventListener('change', refreshMotion);
  doc?.addEventListener?.('visibilitychange', refreshVisibility);
  root.addEventListener('input', input, true);
  return () => {
    observer.disconnect();
    cues.destroy();
    motion.removeEventListener('change', refreshMotion);
    doc?.removeEventListener?.('visibilitychange', refreshVisibility);
    root.removeEventListener('input', input, true);
    for (const entry of hosts.values()) entry.destroy();
    for (const frame of pulses.keys()) stopPulse(frame);
  };
}
