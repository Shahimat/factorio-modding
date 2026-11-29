import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

import { parsePerfSample, stats, summarizePerf, throughput, type PerfSample } from './pods-summary.ts';

const entry = fileURLToPath(new URL('./run.ts', import.meta.url));

for (const args of [['unknown'], ['managed', 'unexpected'], ['static', 'extra'], ['intake', '300']]) {
  test(`rejects invalid probe arguments before launching Factorio: ${args.join(' ')}`, () => {
    const result = spawnSync(process.execPath, [entry, ...args], { encoding: 'utf8', timeout: 10_000 });
    assert.equal(result.status, 1);
    assert.equal(result.signal, null);
    assert.match(result.stderr, /Usage: node .*depot\/run\.ts/);
    assert.doesNotMatch(result.stdout, /Artifacts:/);
  });
}

test('rejects a pods platform count outside 2..1000 before launching Factorio', () => {
  for (const count of ['1', '1001', 'abc', '-5']) {
    const result = spawnSync(process.execPath, [entry, 'pods', count], { encoding: 'utf8', timeout: 10_000 });
    assert.equal(result.status, 1);
    assert.match(result.stderr, /Usage: node .*depot\/run\.ts/);
    assert.doesNotMatch(result.stdout, /Artifacts:/);
  }
});

test('parses a pods sample line: profiler text and integer counters of one pass', () => {
  const line = '  18.984 Script @__shm-ui-test-engine__/scenario.lua:127: PODS_T pass full 6 total=Duration: 0.071811ms cap=Duration: 0.069165ms pods=2 busy=1 inflight=54';
  assert.deepEqual(parsePerfSample(line), {
    kind: 'pass', variant: 'full', budget: '6',
    fields: { total: 0.071811, cap: 0.069165, pods: 2, busy: 1, inflight: 54 },
  });
  assert.equal(parsePerfSample('  1.000 Script @__shm-ui-test-engine__/control.lua:10: SHM_UI_TEST {"type":"complete"}'), undefined);
});

test('stats reports min, median, max and the shares above 1 ms and 4 ms', () => {
  assert.deepEqual(stats([3, 1, 2]), { n: 3, min: 1, median: 2, max: 3, mean: 2, above1ms: 2 / 3, above4ms: 0 });
  assert.equal(stats([4, 2]).median, 3);
  assert.deepEqual(stats([]), { n: 0, min: 0, median: 0, max: 0, mean: 0, above1ms: 0, above4ms: 0 });
});

test('summarize splits passes into all, full-budget and idle and derives throughput', () => {
  const lines = [
    'PODS_T pass full 6 total=Duration: 0.500000ms pods=6 busy=0',
    'PODS_T pass full 6 total=Duration: 2.000000ms pods=0 busy=1',
    'PODS_T pass full 6 total=Duration: 1.500000ms pods=2 busy=1',
  ];
  const samples: PerfSample[] = [];
  for (const line of lines) {
    const sample = parsePerfSample(line);
    assert.ok(sample !== undefined);
    if (sample !== undefined) samples.push(sample);
  }
  const summary = summarizePerf(samples, 50);
  assert.deepEqual(summary.groups.map((group) => group.key), ['pass full 6 all', 'pass full 6 full', 'pass full 6 idle']);
  const all = summary.groups[0];
  assert.ok(all !== undefined);
  assert.deepEqual(all.ms['total'], { n: 3, min: 0.5, median: 1.5, max: 2, mean: 4 / 3, above1ms: 2 / 3, above4ms: 0 });
  assert.equal(all.counters['podsSum'], 8);
  assert.equal(all.counters['busySum'], 2);
  assert.deepEqual(throughput(all, 25), { podsPerSecond: 8 / 60, podsPerSecondPerDonor: 8 / 60 / 25, busyShare: 0.2, itemsPerPod: 0 });
});
