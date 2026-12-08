/* Exercise the production page observer independently of the SDK and native bridge. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const source = fs.readFileSync('android-production/overlays/ads-state.js', 'utf8');

function attach(document) {
  const ticks = [];
  const sent = [];
  vm.runInNewContext(source, {
    document,
    window: { addEventListener() {}, NovaForceAndroidAdScreen: { postMessage: x => sent.push(x) } },
    MutationObserver: class {
      constructor(fn) { this.fn = fn; ticks.push(this); this.active = true; }
      observe() {}
      disconnect() { this.active = false; }
    }
  });
  return { sent, tick: () => [...ticks].forEach(c => { if (c.active) c.fn(); }) };
}

const menu = { dataset: {mode: 'menu'} };
const level1 = attach({ getElementById: id => id === 'app' ? menu : null });
for (const state of ['playing', 'paused', 'menu', 'playing', 'over', 'over', 'playing']) {
  menu.dataset.mode = state;
  level1.tick();
}
assert.deepEqual(level1.sent, ['menu', 'playing', 'paused', 'menu', 'playing', 'results', 'playing']);

let final, showing = false, label = '';
const level2 = attach({
  getElementById: id => id === 'csFinalPanel' ? final : null,
  body: { classList: { contains: () => showing } }
});
final = {
  dataset: {done: '0'}, parentElement: {style: {display: 'none'}},
  querySelector: () => ({textContent: label})
};
level2.tick();
showing = true;
final.parentElement.style.display = 'block'; // begins landing cinematic: not an ad slot
level2.tick();
assert.deepEqual(level2.sent, ['other']);
label = 'EAGLE ONE · DEBRIEF';
final.dataset.done = '1';
level2.tick();
showing = false;
final.parentElement.style.display = 'none';
level2.tick();
showing = true;
final.parentElement.style.display = 'block';
final.dataset.done = '0';
label = 'EAGLE ONE · MAYDAY';
level2.tick();
assert.deepEqual(level2.sent, ['other', 'results', 'other', 'results']);
console.log('Android ad screen observer: both levels, landing cinematic and duplicate reports passed.');
