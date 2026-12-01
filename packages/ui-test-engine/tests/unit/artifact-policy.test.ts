import assert from 'node:assert/strict';
import { mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';

import { cleanupUiArtifacts } from '../../src/artifact-policy.ts';

test('ttl override expires even fresh unprotected runs while protected and active survive', async () => {
  const repository = await mkdtemp(join(tmpdir(), 'shm-ui-cleanup-ttl-'));
  try {
    const root = join(repository, '.work', 'ui-test-engine');
    const cases = join(repository, '.oc', 'data', 'verification-cases');
    await mkdir(cases, { recursive: true });
    await writeFile(join(cases, 'proof.yml'), 'evidence: .work/ui-test-engine/run-proof/report.json\n');
    for (const id of ['run-proof', 'run-latest', 'run-active']) {
      await mkdir(join(root, id), { recursive: true });
      await writeFile(join(root, id, 'report.json'), JSON.stringify({runId: id, scenario: 'counter', displayScale: 1, passed: true}));
    }
    await writeFile(join(root, 'run-active', '.active.json'), '{"pid":1}');
    const applied = await cleanupUiArtifacts(repository, false, 0);
    assert.deepEqual(applied.removedRuns, ['run-latest']);
    assert.deepEqual(applied.protectedRuns, ['run-proof']);
    assert.ok(applied.skippedRuns.includes('run-active'));
    assert.equal(JSON.parse(await readFile(join(root, 'run-proof', 'report.json'), 'utf8')).runId, 'run-proof');
  } finally {
    await rm(repository, { recursive: true, force: true });
  }
});

test('project cleanup discovers canonical proof references and never touches active runs', async () => {
  const repository = await mkdtemp(join(tmpdir(), 'shm-ui-cleanup-policy-'));
  try {
    const root = join(repository, '.work', 'ui-test-engine');
    // Each run has just one source, so skipping any canonical path loses its proof.
    const documents = {
      '.oc/data/engine-facts/engine-ui-simulations.yml': 'run-engine-fact',
      'README.md': 'run-repo-readme',
      'CHANGELOG.md': 'run-changelog',
      'packages/ui-test-engine/README.md': 'run-engine-readme',
      'packages/gui-engine/README.md': 'run-gui-readme',
    };
    const proofs = Object.values(documents).sort();
    for (const [path, id] of Object.entries(documents)) {
      const file = join(repository, path);
      await mkdir(dirname(file), { recursive: true });
      await writeFile(file, `.work/ui-test-engine/${id}/report.json\n`);
    }
    for (const id of [...proofs, 'run-latest', 'run-active']) {
      await mkdir(join(root, id, 'mods'), { recursive: true });
      await writeFile(join(root, id, 'mods', 'runtime.lua'), 'temporary runtime');
      await writeFile(join(root, id, 'report.json'), JSON.stringify({runId: id, scenario: 'counter', displayScale: 1, passed: true}));
    }
    await writeFile(join(root, 'run-active', '.active.json'), '{"pid":1}');
    const preview = await cleanupUiArtifacts(repository);
    assert.deepEqual(preview.protectedRuns, proofs);
    assert.equal(await readFile(join(root, 'run-engine-fact', 'mods', 'runtime.lua'), 'utf8'), 'temporary runtime');
    const applied = await cleanupUiArtifacts(repository, false);
    assert.deepEqual(applied.protectedRuns, proofs);
    assert.equal(await readFile(join(root, 'run-active', 'mods', 'runtime.lua'), 'utf8'), 'temporary runtime');
    for (const id of proofs) assert.equal(JSON.parse(await readFile(join(root, id, 'report.json'), 'utf8')).runId, id);
    assert.ok(!applied.removedRuns.includes('run-active'));
  } finally {
    await rm(repository, { recursive: true, force: true });
  }
});
