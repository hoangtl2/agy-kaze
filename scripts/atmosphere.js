// Furina hides its live layer after the intro. Keep our decoration beside it,
// below the glass and the conversation, without changing the host layout.
function mountAtmosphere(state, shell) {
  if (!state.wpEnabled || state.customWp || !['1-Liz', 'Itachi'].includes(state.themeName)) return;
  shell ??= document.getElementById('agy-live-bg-layer')?.parentElement;
  if (!shell) return;
  const doc = shell.ownerDocument;
  const scene = doc.createElement('agy-atmosphere');
  scene.id = 'agy-atmosphere';
  scene.dataset.preset = state.themeName;
  let mode = state.atmosphereMode;
  if (!mode) {
    try { mode = doc.defaultView?.localStorage.getItem('agy_kaze_motion_v1'); }
    catch { /* Storage may be disabled by the host. */ }
  }
  scene.dataset.mode = ['soft', 'reactive', 'off'].includes(mode) ? mode : 'cinematic';
  scene.setAttribute('aria-hidden', 'true');
  const layers = ['left', 'right', 'echo'];
  if (state.themeName === '1-Liz') layers.push('set', 'accent');
  for (const part of layers) {
    const layer = doc.createElement('span');
    layer.className = 'kaze-' + part;
    scene.append(layer);
  }

  function clearCue() { delete scene.dataset.cue; }
  function onAnimationStop(event) {
    // A new cue may already have replaced the animation that was cancelled.
    if (event.animationName === 'kaze-' + scene.dataset.cue) clearCue();
  }
  function visibility() {
    scene.toggleAttribute('data-paused', doc.hidden);
    if (doc.hidden) clearCue();
  }
  function focus(target) {
    scene.toggleAttribute('data-quiet', !!target?.closest?.('.surface-composer'));
  }
  function onFocus(event) { focus(event.target); }
  function onBlur(event) { focus(event.relatedTarget); }

  visibility();
  focus(doc.activeElement);
  scene.addEventListener('animationend', onAnimationStop);
  scene.addEventListener('animationcancel', onAnimationStop);
  doc.addEventListener('visibilitychange', visibility);
  shell.addEventListener('focusin', onFocus);
  shell.addEventListener('focusout', onBlur);
  shell.append(scene);
  return () => {
    shell.removeEventListener('focusin', onFocus);
    shell.removeEventListener('focusout', onBlur);
    doc.removeEventListener('visibilitychange', visibility);
    scene.removeEventListener('animationend', onAnimationStop);
    scene.removeEventListener('animationcancel', onAnimationStop);
    scene.remove();
  };
}
