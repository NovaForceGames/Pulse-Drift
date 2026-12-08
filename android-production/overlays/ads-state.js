/* Android production-only: report screen state, never game input, scores or rewards. */
(() => {
  'use strict';
  const bridge = window.NovaForceAndroidAdScreen;
  if (!bridge || typeof bridge.postMessage !== 'function') return;
  let previous;
  const resend = () => { if (previous) bridge.postMessage(previous); };
  window.addEventListener('novaforce-ad-screen-sync', resend);
  window.addEventListener('pageshow', resend);
  const report = (state) => {
    if (state === previous) return;
    previous = state;
    bridge.postMessage(state);
  };
  const menu = document.getElementById('app');
  if (menu) {
    const sync = () => {
      const state = { menu: 'menu', playing: 'playing', paused: 'paused', over: 'results' }[menu.dataset.mode];
      report(state || 'other');
    };
    new MutationObserver(sync).observe(menu, { attributes: true, attributeFilter: ['data-mode'] });
    sync();
    return;
  }
  report('other');
  // Ignore the landing cinematic and hidden data left behind by an old sortie.
  // The debrief has data-done=1; a crash panel uses a first-line MAYDAY label.
  const attach = () => {
    const panel = document.getElementById('csFinalPanel');
    if (!panel) return false;
    const container = panel.parentElement;
    const sync = () => {
      const shown = document.body.classList.contains('cs-finale') && container.style.display !== 'none';
      const crash = panel.querySelector('small')?.textContent.trim() === 'EAGLE ONE · MAYDAY';
      report(shown && (panel.dataset.done === '1' || crash) ? 'results' : 'other');
    };
    const watch = new MutationObserver(sync);
    watch.observe(document.body, { attributes: true, attributeFilter: ['class'] });
    watch.observe(container, { attributes: true, attributeFilter: ['style'] });
    watch.observe(panel, { childList: true, attributes: true, attributeFilter: ['data-done'] });
    sync();
    return true;
  };
  if (!attach()) {
    const watch = new MutationObserver(() => { if (attach()) watch.disconnect(); });
    watch.observe(document.body, { childList: true, subtree: true });
  }
})();
