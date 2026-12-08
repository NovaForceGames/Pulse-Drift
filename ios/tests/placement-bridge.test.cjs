const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');
const game = path.join(__dirname, '../PulseDrift');
const swift = fs.readFileSync(path.join(game, 'AdsBridge.swift'), 'utf8');
const script = swift.split('#"""')[1].split('"""#')[0];

function load(pathname, external = false) {
  const signals = [], observers = [];
  const mode = {dataset: {mode:'menu'}};
  const body = {classList: {contains: () => fixture.finale}};
  const finalPanel = {querySelector: () => fixture.finalButton ? {} : null};
  const fixture = {signals, finale:false, finalButton:false, setMode(value) { mode.dataset.mode = value; flush(mode); },
    refreshResult() { flush(body); flush(finalPanel); }};
  const document = {body, readyState:'complete', getElementById: (id) => ({app:mode, csFinalPanel:finalPanel})[id]};
  function flush(target) {
    for (const o of observers) if (o.target === target) o.callback();
  }
  class MutationObserver {
    constructor(callback) { this.callback = callback; }
    observe(target) { this.target = target; observers.push(this); }
  }
  vm.runInNewContext(script, {window:{webkit:{messageHandlers:{pulseDriftPlacements:{postMessage:(s)=>signals.push(s)}}}},
      location:{protocol:external ? 'https:' : 'file:',pathname}, document, MutationObserver});
  return fixture;
}

test('Build 14 real mode markers map start, flight/pause, game over, retry, and return to menu', () => {
  const contents = fs.readFileSync(path.join(game, 'Game/index.html'),'utf8');
  assert.match(contents, /<main id="app" data-mode="menu">/);
  assert.match(contents, /app\.dataset\.mode=mode/);
  assert.match(contents, /setMode\('over'\)/);
  const f = load('/App/Game/index.html');
  for (const m of ['playing','paused','over','playing','menu']) f.setMode(m);
  assert.deepEqual(f.signals,['menu','active','debrief','active','menu']);
});

test('Carrier uses only an actionable result, not flight or touchdown cinematics', () => {
  const contents = fs.readFileSync(path.join(game, 'Game/carrier-strike/realistic.html'),'utf8');
  assert.match(contents, /finalPanel\.id = "csFinalPanel"/);
  assert.match(contents, /document\.body\.classList\.add\("cs-finale"\)/);
  const f = load('/App/Game/carrier-strike/realistic.html');
  f.finale = true;
  f.refreshResult();
  assert.deepEqual(f.signals,['active']);
  f.finalButton = true;
  f.refreshResult();
  f.finale = false;
  f.refreshResult();
  assert.deepEqual(f.signals,['active','debrief','active']);
});

test('not injected into web origins or local privacy page', () => {
  assert.deepEqual(load('/App/Game/index.html', true).signals, []);
  assert.deepEqual(load('/App/Game/privacy.html').signals, []);
});
