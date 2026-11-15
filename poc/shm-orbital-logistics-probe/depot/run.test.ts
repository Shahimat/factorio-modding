import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const entry = fileURLToPath(new URL('./run.ts', import.meta.url));

for (const args of [['unknown'], ['managed', 'unexpected']]) {
  test(`rejects invalid probe arguments before launching Factorio: ${args.join(' ')}`, () => {
    const result = spawnSync(process.execPath, [entry, ...args], { encoding: 'utf8', timeout: 10_000 });
    assert.equal(result.status, 1);
    assert.equal(result.signal, null);
    assert.match(result.stderr, /Usage: node .*depot\/run\.ts/);
    assert.doesNotMatch(result.stdout, /Artifacts:/);
  });
}
