import assert from 'node:assert/strict';
import { test } from 'node:test';

import { NO_EVENT_TIMEOUT_MS, STALL_TIMEOUT_MS, gameVersion, parseOptions } from '../../src/options.ts';

test('PoC defaults do not invert the negative case into a passing run', () => {
  assert.deepEqual(parseOptions([]), {
    scenario: 'counter', negative: false, displayScale: 1, timeoutMs: 90_000,
    noEventTimeoutMs: NO_EVENT_TIMEOUT_MS, stallTimeoutMs: STALL_TIMEOUT_MS, help: false,
  });
  assert.deepEqual(parseOptions(['--scenario', 'orbital', '--negative', '--timeout', '12']), {
    scenario: 'orbital', negative: true, displayScale: 1, timeoutMs: 12_000,
    noEventTimeoutMs: NO_EVENT_TIMEOUT_MS, stallTimeoutMs: STALL_TIMEOUT_MS, help: false,
  });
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
  for (const flag of ['--timeout', '--no-event-timeout', '--stall-timeout']) {
    for (const value of ['', '0', '-1', '601', '1.5', 'NaN', 'Infinity', '1e2', '--negative']) {
      assert.throws(() => parseOptions([flag, value]), /\[arguments\]/);
    }
    assert.throws(() => parseOptions([flag]), /\[arguments\]/);
    assert.throws(() => parseOptions([flag, '1', flag, '2']), /\[arguments\]/);
  }
  assert.equal(parseOptions(['--timeout', '1']).timeoutMs, 1000);
  assert.equal(parseOptions(['--timeout', '600']).timeoutMs, 600_000);
  assert.equal(parseOptions(['--no-event-timeout', '30']).noEventTimeoutMs, 30_000);
  assert.equal(parseOptions(['--no-event-timeout', '600']).noEventTimeoutMs, 600_000);
  assert.equal(parseOptions(['--stall-timeout', '30']).stallTimeoutMs, 30_000);
  assert.equal(parseOptions(['--stall-timeout', '600']).stallTimeoutMs, 600_000);
  assert.throws(() => parseOptions(['--negative', '--negative']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--mod-directory', 'personal-profile']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--scenario']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--scenario', '../untrusted']), /\[arguments\]/);
  assert.throws(() => parseOptions(['--scenario', 'counter', '--scenario', 'orbital']), /\[arguments\]/);
});

test('the no-event bound keeps its margin over the slowest healthy start', () => {
  // Saved healthy runs reached their scenario in 8–45 s (counter 8 s, orbital 17–20 s, perf 25–37 s, save-load up to 45 s).
  const slowestHealthyStartMs = 45_000;
  assert.ok(NO_EVENT_TIMEOUT_MS >= 2 * slowestHealthyStartMs);
  // A long orbital deadline still ends a silent run long before the watchdog.
  assert.ok(NO_EVENT_TIMEOUT_MS < 180_000);
  assert.ok(parseOptions(['--scenario', 'orbital-v2', '--timeout', '300']).noEventTimeoutMs < 300_000);
});

test('the stall bound keeps its margin over the longest silence of a healthy run', () => {
  // Regression: a simulation that died between steps waited for the whole deadline. In the new
  // timeline of saved healthy runs the longest silence is 21.6 s (depot assignments), about
  // 12.5 s for the slowest passing orbital-v2 and up to 8.6 s for orbital; the slowest
  // simulation the host deadlines still accept stays under 15 s.
  const longestHealthySilenceMs = 21_500;
  const slowestAcceptedSilenceMs = 15_000;
  assert.ok(STALL_TIMEOUT_MS >= 2 * longestHealthySilenceMs);
  assert.ok(STALL_TIMEOUT_MS >= 2 * slowestAcceptedSilenceMs);
  assert.ok(STALL_TIMEOUT_MS < NO_EVENT_TIMEOUT_MS);
});

test('only the supported Factorio version track is accepted', () => {
  assert.equal(gameVersion('Version: 2.1.24 (build 87808, mac-arm64, steam)\nVersion: 64'), '2.1.24');
  for (const value of ['Version: 2.0.77', 'Version: 3.1.0', 'Version: 2.10.1', 'unrelated 2.1.24', '']) {
    assert.throws(() => gameVersion(value), /\[version\]/);
  }
});
