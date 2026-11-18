import assert from 'node:assert/strict';
import { mkdtemp, readdir, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { PNG } from 'pngjs';
import { test } from 'node:test';

import { failureReport, saveBounds, saveCrop } from '../../src/runner.ts';
import type { FrameProof, Raster } from '../../src/visual.ts';

function raster(width: number, height: number): Raster {
  const data = new Uint8Array(width * height * 4);
  for (let index = 0; index < data.length; index += 4) data[index] = index % 255;
  return {width, height, data};
}

test('failure report keeps schema 1 with a single failed launcher check', () => {
  const report = failureReport('run-1', 'counter', true, 2, new Error('no game binary'));
  assert.deepEqual(report, {
    schema: 1, runId: 'run-1', scenario: 'counter', displayScale: 2, negative: true, passed: false,
    checks: [{name: 'launcher', passed: false, detail: 'no game binary'}],
  });
  const plain = failureReport('run-1', 'counter', false, 1, 'not an error');
  assert.deepEqual(plain.checks, [{name: 'launcher', passed: false, detail: 'not an error'}]);
});

test('saveCrop and saveBounds write clipped diagnostic PNGs and skip missing geometry', async () => {
  const output = await mkdtemp(join(tmpdir(), 'shm-ui-runner-'));
  try {
    const image = raster(12, 12);
    const proof: FrameProof = {
      anchor: {x: 2, y: 2, width: 2, height: 2},
      region: {x: 1, y: 1, width: 4, height: 3},
      red: 1, green: 0, cyan: 0,
    };
    await saveCrop(output, 'before', image, proof);
    const cropped = PNG.sync.read(await readFile(join(output, 'before-ui.png')));
    assert.equal(cropped.width, 4);
    assert.equal(cropped.height, 5);

    await saveBounds(output, 'after', image, {x: 0, y: 0, width: 3, height: 3});
    const bounds = PNG.sync.read(await readFile(join(output, 'after-ui.png')));
    assert.equal(bounds.width, 3);
    assert.equal(bounds.height, 3);

    await saveBounds(output, 'none', image, undefined);
    await saveCrop(output, 'none', image, {...proof, anchor: undefined, region: undefined});
    assert.deepEqual(await readdir(output), ['after-ui.png', 'before-ui.png']);
  } finally {
    await rm(output, {recursive: true, force: true});
  }
});
