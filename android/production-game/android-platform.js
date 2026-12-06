(() => {
  'use strict';
  const parameters = new URLSearchParams(location.search);
  const preference = parameters.get('lang') || navigator.language || 'en';
  const language = /^tr(?:-|$)/i.test(preference) ? 'tr' : 'en';
  document.documentElement.lang = language;
  let foreground = true;
  const listeners = new Set();
  function notify() {
    for (const callback of listeners) callback(foreground && !document.hidden);
  }
  document.addEventListener('visibilitychange', notify);
  window.addEventListener('novaforce-visibility', event => {
    if (typeof event.detail?.active !== 'boolean') return;
    foreground = event.detail.active;
    notify();
  });
  function internalPath(path, context = {}) {
    const url = new URL(path, location.href);
    if (url.origin !== location.origin || !['http:', 'https:', 'file:'].includes(url.protocol))
      throw new Error('Expected a local game path');
    for (const [key, value] of Object.entries(context)) url.searchParams.set(key, String(value));
    url.searchParams.set('lang', language);
    return url.href;
  }
  const bridge = window.NovaForceAndroidAudio;
  const music = typeof bridge?.postMessage === 'function' ? Object.freeze({
    postMessage({ action, level } = {}) {
      if (!['start', 'level'].includes(action) || !Number.isFinite(level)) return;
      bridge.postMessage(JSON.stringify({ action, level: Math.max(0, Math.min(1, level)) }));
    }
  }) : null;
  window.PulseDriftAndroid = Object.freeze({
    language,
    music,
    active: () => foreground && !document.hidden,
    nativeForeground: () => foreground,
    internalPath,
    onActivityChange(callback) { listeners.add(callback); return () => listeners.delete(callback); },
  });
})();
