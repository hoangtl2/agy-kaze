// Studio owns the mascot, input, and drag. This subtree only paints its companion.
function mountItachiCrowRig(root = document) {
  const hosts = new Map();
  const motion = matchMedia('(prefers-reduced-motion: no-preference)');
  const selector = '.ag-cs-crab';
  const parts = ['tail', 'far', 'feet', 'body', 'head', 'eye', 'lid', 'tips', 'wing', 'cover', 'feather'];

  function syncFlame(flame) {
    if (!flame) return;
    let mode = 'off';
    for (const entry of hosts.values()) {
      if (entry.flame !== flame) continue;
      if (entry.state === 'error') { mode = 'flare'; break; }
      if (entry.state === 'thinking') mode = 'smolder';
    }
    flame.dataset.flame = mode;
  }

  function setPose(host, entry) {
    clearTimeout(entry.timer);
    const state = host.dataset.animation || 'idle';
    entry.state = state;
    syncFlame(entry.flame);
    entry.rig.dataset.pose = state;
    delete entry.rig.dataset.beat;
    if (!motion.matches) return;

    function beat(name, duration, next) {
      entry.rig.dataset.beat = name;
      entry.timer = setTimeout(next, duration);
    }
    if (state === 'typing') {
      const down = () => beat('down', 210, up);
      const up = () => beat('up', 390, down);
      beat('up', 160, down);
    } else if (state === 'idle' || state === 'sleeping') {
      // Let the initial static pose paint before the single breath.
      entry.timer = setTimeout(() => beat('inhale', 2400, () => {
        entry.rig.dataset.beat = 'exhale';
      }), 32);
    } else if (['happy', 'error', 'tickle', 'idle-wave'].includes(state)) {
      beat('accent', state === 'happy' ? 225 : 155, () => {
        entry.rig.dataset.beat = 'settle';
      });
    }
  }

  function attach(host) {
    if (hosts.has(host)) return;
    const rig = document.createElement('span');
    rig.className = 'itachi-crow';
    rig.setAttribute('aria-hidden', 'true');
    for (const name of parts) {
      const layer = document.createElement('span');
      layer.className = 'crow-' + name;
      rig.append(layer);
    }
    const composer = host.closest('.surface-composer');
    let flame = composer?.querySelector(':scope > .itachi-amaterasu');
    if (composer && !flame) {
      flame = document.createElement('span');
      flame.className = 'itachi-amaterasu';
      flame.setAttribute('aria-hidden', 'true');
      for (const part of ['left', 'right', 'embers']) {
        const layer = document.createElement('span');
        layer.className = 'ash-' + part;
        flame.append(layer);
      }
      composer.append(flame);
    }
    const hit = document.createElement('span');
    const mangekyo = document.createElement('span');
    hit.className = 'itachi-crow-hit';
    mangekyo.className = 'itachi-mangekyo';
    for (const el of [hit, mangekyo]) el.setAttribute('aria-hidden', 'true');
    const entry = {rig, flame, composer, hit, mangekyo, mangekyoTimer: 0, timer: 0, state: ''};
    entry.stopPointer = event => event.stopPropagation();
    entry.cast = event => {
      event.stopPropagation();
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
    hit.addEventListener('pointerdown', entry.stopPointer);
    hit.addEventListener('click', entry.cast);
    hosts.set(host, entry);
    setPose(host, entry);
    host.append(rig, hit, mangekyo);
  }

  function detach(host, entry) {
    clearTimeout(entry.timer);
    hosts.delete(host);
    if (entry.flame) {
      if ([...hosts.values()].some(other => other.flame === entry.flame)) syncFlame(entry.flame);
      else entry.flame.remove();
    }
    clearTimeout(entry.mangekyoTimer);
    entry.hit.removeEventListener('click', entry.cast);
    entry.hit.removeEventListener('pointerdown', entry.stopPointer);
    entry.hit.remove();
    entry.mangekyo.remove();
    entry.rig.remove();
  }

  function discover(node) {
    if (node.nodeType !== 1 || !root.contains(node) || node.closest('.itachi-crow')) return;
    if (node.matches(selector)) attach(node);
    else if (node.childElementCount) node.querySelectorAll(selector).forEach(attach);
  }

  const observer = new MutationObserver(records => {
    for (const [host, entry] of hosts) {
      if (!root.contains(host) || entry.rig.parentNode !== host || host.closest('.surface-composer') !== entry.composer) {
        detach(host, entry);
        if (root.contains(host)) attach(host);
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
    for (const [host, entry] of hosts) setPose(host, entry);
  }

  root.querySelectorAll(selector).forEach(attach);
  observer.observe(root, {subtree: true, childList: true, attributes: true, attributeFilter: ['data-animation']});
  motion.addEventListener('change', refreshMotion);
  return () => {
    observer.disconnect();
    motion.removeEventListener('change', refreshMotion);
    for (const [host, entry] of hosts) detach(host, entry);
  };
}
