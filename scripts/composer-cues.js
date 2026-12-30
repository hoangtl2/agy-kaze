// Observe submit intent before the host clears its editor. Never submit or edit here.
function mountComposerCues(root, motion, preset, busy, beforeSend) {
  const doc = root.ownerDocument || root;
  const active = () => Boolean(motion.matches && !doc?.hidden);
  const editor = 'textarea, [contenteditable="true"], [contenteditable="plaintext-only"], [contenteditable=""]';
  const button = 'button[type="submit"], [data-testid*="send"], [aria-label*="Send" i], [aria-label*="Gửi" i]';
  const sends = new Map();
  const completions = new Map();

  // Split panes can finish independently. Gestures cancel transient cues
  // without ending a host's thinking pose.
  const thinking = new Set();
  function trackThinking(host, enabled) {
    if (thinking.has(host) === enabled) return;
    if (enabled) thinking.add(host);
    else thinking.delete(host);
    doc.getElementById?.('agy-atmosphere')?.toggleAttribute('data-thinking', thinking.size > 0);
  }

  let composing = false;

  function compositionStart() { composing = true; }
  function compositionEnd() { composing = false; }

  function clear(active, parent) {
    const cue = active.get(parent);
    if (!cue) return;
    clearTimeout(cue.timer);
    cue.node.remove();
    if (active === sends) delete parent.dataset.send;
    active.delete(parent);
  }

  // Keep a single transient layer even when multiple composers share a shell.
  function atmosphere(name) {
    if (!active()) return;
    const scene = doc.getElementById?.('agy-atmosphere');
    if (!scene || scene.checkVisibility?.() === false) return;
    if (scene.dataset.cue === name) {
      for (const anim of scene.querySelector('.kaze-echo').getAnimations()) {
        if (anim.animationName === 'kaze-' + name) anim.currentTime = 0;
      }
    } else {
      scene.dataset.cue = name;
    }
  }

  function play(active, parent, name, duration) {
    if (!parent || parent.isConnected === false) return;
    if (active === completions) clear(active, parent);
    const node = document.createElement('span');
    node.className = preset + '-' + name;
    node.setAttribute('aria-hidden', 'true');
    if (active === sends) {
      beforeSend?.(parent);
      parent.dataset.send = '1';
    }
    atmosphere(name);
    parent.append(node);
    active.set(parent, {node, started:Date.now(), timer:setTimeout(() => clear(active, parent), duration)});
  }

  function hasText(el) {
    if (typeof el?.matches !== 'function' || el.isConnected === false) return false;
    const textarea = el.matches('textarea');
    if (textarea && (el.disabled || el.readOnly)) return false;
    const text = textarea ? el.value : el.textContent;
    return typeof text === 'string' && text.trim().length > 0;
  }

  function frameHasText(frame) {
    for (const el of frame.querySelectorAll(editor)) if (hasText(el)) return true;
    return false;
  }

  function send(frame, checkEditor = false) {
    if (!frame || frame.isConnected === false || busy(frame)) return;
    const previous = sends.get(frame);
    if (previous && Date.now() - previous.started < 120) return;
    if (checkEditor && !frameHasText(frame)) return;
    if (previous) {
      clear(sends, frame);
      void frame.offsetWidth;
    }
    play(sends, frame, 'send', preset === 'liz' ? 440 : 420);
  }

  function keydown(event) {
    if (!active() || event.key !== 'Enter' || event.shiftKey || event.ctrlKey ||
        event.metaKey || event.altKey || event.repeat || composing || event.isComposing || event.keyCode === 229) return;
    const target = event.target?.nodeType === 3 ? event.target.parentElement : event.target;
    const field = target?.closest?.(editor);
    if (field && hasText(field)) send(field.closest?.('.surface-composer'));
  }

  function click(event) {
    if (!active()) return;
    if (event.button !== undefined && event.button !== 0) return;
    const target = event.target?.nodeType === 3 ? event.target.parentElement : event.target;
    const btn = target?.closest?.(button);
    if (!btn || btn.disabled || btn.getAttribute?.('aria-disabled') === 'true') return;
    send(btn.closest?.('.surface-composer'), true);
  }

  function cancel(host, frame) {
    clear(completions, host);
    clear(sends, frame);
  }

  function reset() {
    composing = false;
    for (const frame of sends.keys()) clear(sends, frame);
    for (const host of completions.keys()) clear(completions, host);
  }

  root.addEventListener('compositionstart', compositionStart, {capture: true, passive: true});
  root.addEventListener('compositionend', compositionEnd, {capture: true, passive: true});
  root.addEventListener('keydown', keydown, {capture: true, passive: true});
  root.addEventListener('click', click, {capture: true, passive: true});
  return {
    pose(host, frame, previous, current) {
      if (!host || host.isConnected === false || frame?.isConnected === false) return;
      trackThinking(host, current === 'thinking');
      if (current === 'thinking' || current === 'error') clear(completions, host);
      if (active() && previous === 'thinking' && current === 'happy' && frame && !busy(frame)) {
        play(completions, host, 'done', 950);
      }
    },
    detach(host) { trackThinking(host, false); },
    atmosphere, cancel, reset,
    destroy() {
      for (const host of thinking) trackThinking(host, false);
      root.removeEventListener('compositionstart', compositionStart, true);
      root.removeEventListener('compositionend', compositionEnd, true);
      root.removeEventListener('keydown', keydown, true);
      root.removeEventListener('click', click, true);
      reset();
    }
  };
}

// Static, listener-free artwork only. Never take a live layer from another host.
// Keep at most one weak reference per effect so GC can reclaim idle subtrees.
function reusableArtwork(build) {
  let ref;
  return () => {
    const node = ref?.deref();
    if (node?.parentNode === null) return node;
    const fresh = build();
    if (!node && typeof WeakRef === 'function') ref = new WeakRef(fresh);
    return fresh;
  };
}
