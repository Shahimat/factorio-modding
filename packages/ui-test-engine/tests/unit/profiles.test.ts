import assert from 'node:assert/strict';
import { test } from 'node:test';

import { BUILTINS, isScenarioName, markerPoints, modList, profileFor, runOptions } from '../../src/profiles.ts';
import { isExcludedFromPack } from '../../../../tools/lib/pack-filter.ts';

test('counter stays base-only while orbital loads the real mod and installed expansion', () => {
  assert.deepEqual(profileFor('counter').mods, [{ name: 'shm-ui-test-fixture', source: 'packages/ui-test-engine/fixtures/counter' }]);
  const counter = modList(profileFor('counter')).mods;
  assert.ok(counter.some((item) => item.name === 'shm-ui-test-fixture' && item.enabled));
  assert.ok(BUILTINS.every((name) => counter.some((item) => item.name === name && !item.enabled)));
  const orbital = profileFor('orbital');
  assert.deepEqual(orbital.mods, [{ name: 'shm-orbital-logistics', source: 'mods/shm-orbital-logistics', libraries: ['gui-engine'] }]);
  assert.ok(BUILTINS.every((name) => modList(orbital).mods.some((item) => item.name === name && item.enabled)));
  assert.ok(!modList(orbital).mods.some((item) => item.name === 'shm-ui-test-fixture'));
  assert.ok(orbital.simulationMods.includes('shm-orbital-logistics'));
  assert.ok(orbital.simulationMods.includes('space-age'));
});

test('gui-engine E2E uses the shared Lua source and concrete base-only component examples', () => {
  const profile = profileFor('gui-engine');
  assert.equal(isScenarioName('gui-engine'), true);
  assert.deepEqual(profile.mods, [{
    name: 'shm-gui-engine-examples', source: 'packages/gui-engine/fixtures/shm-gui-engine-examples', libraries: ['gui-engine'],
  }]);
  assert.ok(modList(profile).mods.some((mod) => mod.name === 'shm-gui-engine-examples' && mod.enabled));
  assert.ok(profile.simulationMods.includes('shm-gui-engine-examples'));
  assert.ok(BUILTINS.every((name) => modList(profile).mods.some((item) => item.name === name && !item.enabled)));
  assert.deepEqual(profile.order, []);
  assert.equal(profile.imageCheck, 'counter');
  assert.equal(profile.specSource, 'packages/gui-engine/tests/e2e/gui-engine.spec.lua');
  assert.equal(profile.baselineSource, 'packages/gui-engine/tests/e2e/baseline.spec.lua');
  assert.match(runOptions(profile, 'run-gui', false), /spec=true/);
  assert.match(runOptions(profile, 'run-gui', false), /markers=\{\}/);
  assert.match(runOptions(profile, 'run-gui', false), /viewport=\{width=640, height=480\}/);
});

test('only registered scenarios are accepted; run options are local generated Lua data', () => {
  assert.equal(isScenarioName('orbital'), true);
  assert.equal(isScenarioName('counter'), true);
  assert.equal(isScenarioName('__proto__'), false);
  assert.equal(isScenarioName('../mod'), false);
  const options = runOptions(profileFor('orbital'), 'run-test', true);
  assert.match(options, /negative=true/);
  assert.match(options, /display_scale=1,/);
  assert.match(runOptions(profileFor('orbital'), 'run-scale', false, 2), /display_scale=2,/);
  assert.match(options, /"shm-orbital-logistics"/);
  assert.match(options, /viewport=\{width=1920, height=1080\}/);
  assert.match(options, /markers=\{\{x=64, y=0\}/);
  assert.match(runOptions(profileFor('counter'), 'run-test', false), /viewport=nil/);
  assert.deepEqual(markerPoints({ width: 1920, height: 1080 }), [{ x: 64, y: 0 }, { x: 1896, y: 1056 }]);
  assert.throws(() => runOptions(profileFor('counter'), 'bad"; code()', false), /\[profile\]/);
  assert.match(runOptions(profileFor('counter'), 'run-phase', false, 1, {role: 'before', nodePort: 12345}), /capture_role="before", node_port=12345/);
  assert.throws(() => runOptions(profileFor('counter'), 'run-phase', false, 1, {role: 'before', nodePort: 0}), /\[profile\]/);
});

test('the simulation setup adapter and debug marker stay outside the release archive', () => {
  assert.equal(isExcludedFromPack('tests/ui/adapter.lua'), true);
  assert.equal(isExcludedFromPack('tests/debug.lua'), true);
  assert.equal(isExcludedFromPack('runtime/overview_gui.lua'), false);
  assert.equal(isExcludedFromPack('control.lua'), false);
});

test('the orbital profile keeps one event order on a fast and a slow simulation', () => {
  const profile = profileFor('orbital');
  // The ring profile is retired with the planet ring: the route draws every
  // stop as the same slot button.
  assert.equal(isScenarioName('orbital-ring'), false);
  // The before capture waits for the checkpoint and lands before the
  // collapse and the result on both speeds.
  assert.ok(profile.order.indexOf('checkpoint') < profile.order.indexOf('capture:before'));
  assert.ok(profile.order.indexOf('capture:before') < profile.order.indexOf('located:collapse'));
  assert.ok(profile.order.indexOf('capture:before') < profile.order.indexOf('result'));
  const v2 = profileFor('orbital-v2');
  assert.ok(v2.order.indexOf('checkpoint') < v2.order.indexOf('capture:before'));
  assert.ok(v2.order.indexOf('capture:before') < v2.order.indexOf('located:select-depot'));
  assert.ok(v2.order.indexOf('result') < v2.order.indexOf('capture:after'));
});
