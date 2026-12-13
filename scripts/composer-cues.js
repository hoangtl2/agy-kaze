// Observe submit intent before the host clears its editor. Never submit or edit here.
function mountComposerCues(root, motion, preset, busy, beforeSend) {
  const doc = root.ownerDocument || root;
  const active = () => Boolean(motion.matches && !doc?.hidden);
  const editor = 'textarea, [contenteditable="true"]';
  const button = 'button[type="submit"], [data-testid*="send"], [aria-label*="Send" i], [aria-label*="Gửi" i]';
  const sends = new Map();
  const completions = new Map();

  function clear(active, parent) {
    const cue = active.get(parent);
    if (!cue) return;
    clearTimeout(cue.timer);
    cue.node.remove();
    if (active === sends) delete parent.dataset.send;
    active.delete(parent);
  }

  function play(active, parent, name, duration) {
    clear(active, parent);
    const node = document.createElement('span');
    node.className = preset + '-' + name;
    node.setAttribute('aria-hidden', 'true');
    if (active === sends) {
      beforeSend?.(parent);
      parent.dataset.send = '1';
    }
    parent.append(node);
    active.set(parent, {node, started:Date.now(), timer:setTimeout(() => clear(active, parent), duration)});
  }

  function hasText(el) {
    if (typeof el?.matches !== 'function' || el.isConnected === false) return false;
    const text = el.matches('textarea') ? el.value : el.textContent;
    return typeof text === 'string' && text.trim().length > 0;
  }

  function frameHasText(frame) {
    for (const el of frame.querySelectorAll(editor)) if (hasText(el)) return true;
    return false;
  }

  function send(frame) {
    if (!frame || busy(frame)) return;
    const previous = sends.get(frame);
    if (previous) {
      if (Date.now() - previous.started < 120) return;
      clear(sends, frame);
      void frame.offsetWidth;
    }
    play(sends, frame, 'send', preset === 'liz' ? 440 : 420);
  }

  function keydown(event) {
    if (!active() || event.key !== 'Enter' || event.shiftKey || event.ctrlKey ||
        event.metaKey || event.altKey || event.repeat || event.isComposing || event.keyCode === 229) return;
    const field = event.target?.closest?.(editor);
    if (field && hasText(field)) send(field.closest?.('.surface-composer'));
  }

  function click(event) {
    if (!active()) return;
    if (event.button !== undefined && event.button !== 0) return;
    const frame = event.target?.closest?.(button)?.closest?.('.surface-composer');
    if (!frame || busy(frame)) return;
    const prev = sends.get(frame);
    if (prev && Date.now() - prev.started < 120) return;
    if (frameHasText(frame)) send(frame);
  }

  function cancel(host, frame) {
    clear(completions, host);
    clear(sends, frame);
  }

  function reset() {
    for (const frame of sends.keys()) clear(sends, frame);
    for (const host of completions.keys()) clear(completions, host);
  }

  root.addEventListener('keydown', keydown, {capture: true, passive: true});
  root.addEventListener('click', click, {capture: true, passive: true});
  return {
    pose(host, frame, previous, current) {
      if (current === 'thinking' || current === 'error') clear(completions, host);
      if (active() && previous === 'thinking' && current === 'happy' && frame && !busy(frame)) {
        play(completions, host, 'done', 950);
      }
    },
    cancel, reset,
    destroy() {
      root.removeEventListener('keydown', keydown, true);
      root.removeEventListener('click', click, true);
      reset();
    }
  };
}
