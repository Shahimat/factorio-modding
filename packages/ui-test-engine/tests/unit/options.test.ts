import assert from 'node:assert/strict';
import { test } from 'node:test';

import { gameVersion, parseOptions } from '../../src/options.ts';

test('PoC defaults do not invert the negative case into a passing run', () => {
  assert.deepEqual(parseOptions([]), { scenario: 'counter', negative: false, displayScale: 1, timeoutMs: 90_000, help: false });
  assert.deepEqual(parseOptions(['--scenario', 'orbital', '--negative', '--timeout', '12']), { scenario: 'orbital', negative: true, displayScale: 1, timeoutMs: 12_000, help: false });
  assert.equal(parseOptions(['--help']).help, true);
});

test('GUI scale is explicit, bounded and cannot silently fall back to a default', () => {
  for (const scale of [1, 1.25, 1.5, 2]) assert.equal(parseOptions(['--display-scale', String(scale)]).displayScale, scale);
  for (const value of ['', '0', '0.5', '1.1', '3', 'NaN', 'Infinity', '--negative']) {
    assert.throws(() => parseOptions(['--display-scale', value]), /\[arguments\]/);
  }
  assert.throws(() => parseOptions(['--display-scale']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--display-scale', '1', '--display-scale', '2']), /\[arguments\]/);
});

test('timeouts are bounded integers and unknown or repeated flags are rejected', () => {
  for (const value of ['', '0', '-1', '601', '1.5', 'NaN', 'Infinity', '1e2', '--negative']) {
    assert.throws(() => parseOptions(['--timeout', value]), /\[arguments\]/);
  }
  assert.equal(parseOptions(['--timeout', '1']).timeoutMs, 1000);
  assert.equal(parseOptions(['--timeout', '600']).timeoutMs, 600_000);
  assert.throws(() => parseOptions(['--timeout']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--negative', '--negative']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--timeout', '1', '--timeout', '2']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--mod-directory', 'personal-profile']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--scenario']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--scenario', '../untrusted']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--scenario', 'counter', '--scenario', 'orbital']), /\[arguments\]/);
});

test('only the supported Factorio version track is accepted', () => {
  assert.equal(gameVersion('Version: 2.1.24 (build 87808, mac-arm64, steam)\nVersion: 64'), '2.1.24');
  for (const value of ['Version: 2.0.77', 'Version: 3.1.0', 'Version: 2.10.1', 'unrelated 2.1.24', '']) {
    assert.throws(() => gameVersion(value), /\[version\]/);
  }
});
