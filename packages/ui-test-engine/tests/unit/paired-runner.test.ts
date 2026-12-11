import assert from 'node:assert/strict';
import { mkdir, mkdtemp, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import type { CaptureRole } from '../../src/capture-state.ts';
import { stopDiagnosis } from '../../src/journal.ts';
import { parseOptions } from '../../src/options.ts';
import { runPairedCaptures } from '../../src/paired-runner.ts';
import { profileFor } from '../../src/profiles.ts';
import type { StopReason } from '../../src/process.ts';

type Phase = Awaited<ReturnType<NonNullable<Parameters<typeof runPairedCaptures>[7]>>>;

interface FakePhaseOptions {
  readonly output: string;
  readonly role: CaptureRole;
  readonly reason: StopReason;
}

/** A phase result as the launcher returns it, without a game: no events and a missing PNG. */
function fakePhase(options: FakePhaseOptions): Phase {
  const completed = options.reason === 'complete';
  const process = {
    reason: options.reason, code: completed ? 0 : null, signal: null, diagnostics: [], log: `log-${options.role}`,
    elapsedMs: 1000, firstActivityMs: undefined, lastActivityMs: undefined, fatalLines: [], logTail: [], lineCount: 1,
  };
  return {
    role: options.role, runId: `run-test-${options.role}`, events: [],
    checks: [{name: 'process completed', passed: completed, detail: options.reason}],
    process, png: join(options.output, `missing-${options.role}.png`),
    ...(completed ? {} : { diagnosis: stopDiagnosis(process) }),
  };
}

interface PhaseReport {
  readonly role: string;
  readonly process: { readonly reason: string };
  readonly diagnosis?: { readonly reason: string; readonly elapsedMs: number };
}
interface Report {
  readonly schema: number;
  readonly passed: boolean;
  readonly checks: readonly { readonly name: string; readonly passed: boolean; readonly detail: string }[];
  readonly phases: readonly PhaseReport[];
}

/** The report JSON is outside the type system: readers below touch only the declared fields. */
async function readReport(output: string): Promise<Report> {
  const value: unknown = JSON.parse(await readFile(join(output, 'report.json'), 'utf8'));
  if (typeof value !== 'object' || value === null) throw new Error('report.json must contain an object');
  return value as Report;
}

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
          return fakePhase({output, role, reason: role === interrupted ? 'interrupted' : 'complete'});
        });
      assert.deepEqual(launched, interrupted === 'before' ? ['before'] : ['before', 'after']);
      assert.equal(code, 1); // Missing PNGs remain FAIL, regardless of process completion.
      const report = await readReport(output);
      assert.equal(report.schema, 2);
      assert.equal(report.passed, false);
      assert.deepEqual(report.phases.map((phase) => phase.role), launched);
      if (interrupted !== undefined) {
        assert.equal(report.phases.at(-1)?.process.reason, 'interrupted');
        assert.ok(report.checks.some((check) => !check.passed && check.detail === 'interrupted'));
      }
      const log = await readFile(join(output, 'process.log'), 'utf8');
      assert.match(log, /log-before/);
      assert.equal(log.includes('log-after'), interrupted !== 'before');
    }
  } finally {
    await rm(repository, {recursive: true, force: true});
  }
});

test('a baseline stopped by a timeout, a fatal line or any other failure never spends the main deadline', async (t) => {
  // Regression: only `interrupted` skipped main, so after a baseline timeout the main phase ran its own full deadline.
  t.mock.method(console, 'log', () => {});
  const repository = await mkdtemp(join(tmpdir(), 'shm-ui-paired-runner-'));
  try {
    const failures = ['timeout', 'no-events', 'fatal-line', 'native-error', 'protocol-error', 'exit', 'spawn-error'] as const;
    for (const reason of failures) {
      const output = join(repository, `run-${reason}`);
      await mkdir(output);
      const launched: CaptureRole[] = [];
      const code = await runPairedCaptures(repository, profileFor('counter'), parseOptions([]),
        'unused-binary', 'unused-data', '2.1.24', output,
        async (_repository, _profile, _options, _binary, _data, _output, role) => {
          launched.push(role);
          return fakePhase({output, role, reason});
        });
      assert.deepEqual(launched, ['before'], reason);
      assert.equal(code, 1, reason);
      const report = await readReport(output);
      assert.deepEqual(report.phases.map((phase) => phase.role), ['before'], reason);
      const baseline = report.phases[0];
      assert.equal(baseline?.process.reason, reason);
      assert.equal(baseline?.diagnosis?.reason, reason);
      assert.equal(baseline?.diagnosis?.elapsedMs, 1000);
      assert.ok(report.checks.some((check) => check.name === 'before: process completed' && !check.passed && check.detail === reason));
      assert.equal((await readFile(join(output, 'process.log'), 'utf8')).includes('log-after'), false);
    }
    // A main phase that fails keeps its own diagnosis next to the completed baseline.
    const output = join(repository, 'run-after-timeout');
    await mkdir(output);
    const code = await runPairedCaptures(repository, profileFor('counter'), parseOptions([]),
      'unused-binary', 'unused-data', '2.1.24', output,
      async (_repository, _profile, _options, _binary, _data, _output, role) => fakePhase({
        output, role, reason: role === 'after' ? 'timeout' : 'complete',
      }));
    assert.equal(code, 1);
    const report = await readReport(output);
    assert.deepEqual(report.phases.map((phase) => phase.diagnosis?.reason), [undefined, 'timeout']);
  } finally {
    await rm(repository, {recursive: true, force: true});
  }
});
