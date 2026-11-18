import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import { parseOptions } from '../../src/options.ts';
import { runPairedCaptures } from '../../src/paired-runner.ts';
import { profileFor } from '../../src/profiles.ts';
import type { CaptureRole } from '../../src/capture-state.ts';

test('interrupted baseline never launches main; completed or failed baseline can collect main diagnostics', async (t) => {
  t.mock.method(console, 'log', () => {});
  const repository = await mkdtemp(join(tmpdir(), 'shm-ui-paired-runner-'));
  try {
    for (const interrupted of ['before', 'after', undefined] as const) {
      const output = join(repository, `run-${interrupted ?? 'complete'}`);
      await mkdir(output);
      const launched: CaptureRole[] = [];
      const code = await runPairedCaptures(repository, profileFor('counter'), parseOptions([]),
        'unused-binary', 'unused-data', '2.1.24', output,
        async (_repository, _profile, _options, _binary, _data, _output, role) => {
          launched.push(role);
          const reason = role === interrupted ? 'interrupted' : 'complete';
          return {
            role, runId: `run-test-${role}`, events: [],
            checks: [{name: 'process completed', passed: reason === 'complete', detail: reason}],
            process: {reason, code: reason === 'complete' ? 0 : null,
              signal: reason === 'interrupted' ? 'SIGINT' : null, diagnostics: [], log: `log-${role}`},
            png: join(output, `missing-${role}.png`),
          };
        });
      assert.deepEqual(launched, interrupted === 'before' ? ['before'] : ['before', 'after']);
      assert.equal(code, 1); // Missing PNGs remain FAIL, regardless of process completion.
      const report = JSON.parse(await readFile(join(output, 'report.json'), 'utf8'));
      assert.equal(report.schema, 2);
      assert.equal(report.passed, false);
      assert.deepEqual(report.phases.map((phase: {role: string}) => phase.role), launched);
      if (interrupted !== undefined) {
        assert.equal(report.phases.at(-1).process.reason, 'interrupted');
        assert.ok(report.checks.some((check: {passed: boolean; detail: string}) => !check.passed && check.detail === 'interrupted'));
      }
      const log = await readFile(join(output, 'process.log'), 'utf8');
      assert.match(log, /log-before/);
      assert.equal(log.includes('log-after'), interrupted !== 'before');
    }
  } finally {
    await rm(repository, {recursive: true, force: true});
  }
});
