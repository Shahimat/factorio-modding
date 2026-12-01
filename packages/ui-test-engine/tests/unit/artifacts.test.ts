import assert from 'node:assert/strict';
import { lstat, mkdir, mkdtemp, readFile, readdir, readlink, realpath, rm, symlink, utimes, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { test } from 'node:test';

import { cleanupRuns, referencedRunIds } from '../../src/artifacts.ts';

const EPOCH = 1_700_000_000;
const RUNTIME = {
  'mods/driver/control.lua': 'generated mod copy',
  'temp/cache/runtime.dat': 'generated temporary data',
  'profiles/before/mods/driver/control.lua': 'generated baseline phase',
  'profiles/after/temp/runtime.dat': 'generated main phase',
  'crop-cache.dat': 'generated crop cache',
  'config.ini': 'generated configuration',
  'steam_appid.txt': 'generated app id',
};
const EVIDENCE = {
  'process.log': 'complete process log',
  'factorio-current.log': 'additional game diagnostics',
  'before-ui.png': 'before crop bytes',
  'after-ui.png': 'after crop bytes',
  'script-output/ui-test/before.png': 'full before PNG bytes',
  'script-output/ui-test/after.png': 'full after PNG bytes',
};

interface FixtureOptions {
  readonly passed?: boolean;
  readonly scenario?: string;
  readonly displayScale?: number;
  readonly negative?: boolean;
  readonly time?: number;
  readonly directoryTime?: number;
  readonly reportTime?: number;
  readonly runtime?: boolean;
}

interface FixtureRun {
  readonly path: string;
  readonly files: Readonly<Record<string, string>>;
}

async function tree(root: string, files: Readonly<Record<string, string>>): Promise<void> {
  for (const [name, text] of Object.entries(files)) {
    const path = join(root, name);
    await mkdir(dirname(path), { recursive: true });
    await writeFile(path, text);
  }
}

async function run(root: string, id: string, options: FixtureOptions = {}): Promise<FixtureRun> {
  const path = join(root, id);
  const report = {
    runId: id, passed: options.passed ?? true, scenario: options.scenario ?? 'counter',
    negative: options.negative ?? false,
    ...(options.displayScale === undefined ? {} : { displayScale: options.displayScale }),
  };
  const files = {
    ...EVIDENCE, ...(options.runtime === false ? {} : RUNTIME),
    'report.json': JSON.stringify(report),
  };
  await tree(path, files);
  const time = EPOCH + (options.time ?? 0);
  await utimes(join(path, 'report.json'), time, EPOCH + (options.reportTime ?? options.time ?? 0));
  await utimes(path, time, EPOCH + (options.directoryTime ?? options.time ?? 0));
  return { path, files };
}

async function fixture(work: (root: string) => Promise<void>): Promise<void> {
  // Resolve the OS temp directory itself: /tmp or /var can be symlinks on macOS.
  const root = await mkdtemp(join(await realpath(tmpdir()), 'ui-artifacts-'));
  try { await work(root); }
  finally { await rm(root, { recursive: true, force: true }); }
}

function bytes(files: Readonly<Record<string, string>>): number {
  return Object.values(files).reduce((total, text) => total + Buffer.byteLength(text), 0);
}

test('recognized finalized world reports participate in retention; legacy probes trim runtime without losing evidence', async () => {
  await fixture(async (root) => {
    for (const [id, time] of [['run-world-old', 1], ['run-world-new', 2]] as const) {
      const created = await run(root, id, {time});
      await writeFile(join(created.path, 'report.json'), JSON.stringify({
        runId: id, passed: true, owner: 'ui-test-engine', context: 'ordinary-world-control',
        suite: 'all', process: {reason: 'complete'},
      }));
      await utimes(join(created.path, 'report.json'), EPOCH + time, EPOCH + time);
    }
    for (const id of ['run-probe-old', 'run-probe-new']) {
      const created = await run(root, id);
      await writeFile(join(created.path, 'report.json'), JSON.stringify({
        runId: id, passed: true, ...(id === 'run-probe-old' ? {context: 'ordinary-world-control'} : {}),
        process: id === 'run-probe-old' ? 'complete' : 'native-error',
      }));
    }
    const result = await cleanupRuns(root, {dryRun: false});
    assert.ok(result.removedRuns.includes('run-world-old'));
    assert.ok(!result.removedRuns.includes('run-world-new'));
    for (const id of ['run-probe-old', 'run-probe-new']) {
      assert.ok(result.trimmedRuns.includes(id));
      assert.equal(JSON.parse(await readFile(join(root, id, 'report.json'), 'utf8')).runId, id);
      await missing(join(root, id, 'mods'));
    }
  });
});

async function missing(path: string): Promise<void> {
  await assert.rejects(lstat(path), { code: 'ENOENT' });
}

async function evidencePreserved(fixtureRun: FixtureRun): Promise<void> {
  for (const name of [...Object.keys(EVIDENCE), 'report.json']) {
    assert.equal(await readFile(join(fixtureRun.path, name), 'utf8'), fixtureRun.files[name], name);
  }
}

async function runtimeRemoved(path: string): Promise<void> {
  for (const name of ['mods', 'temp', 'crop-cache.dat', 'config.ini', 'steam_appid.txt']) await missing(join(path, name));
}

interface Snapshot {
  readonly path: string;
  readonly kind: string;
  readonly mtime: number;
  readonly data?: string;
}

async function snapshot(root: string): Promise<Snapshot[]> {
  const entries: Snapshot[] = [];
  async function visit(path: string, name: string): Promise<void> {
    const stat = await lstat(path);
    if (stat.isSymbolicLink()) entries.push({ path: name, kind: 'link', mtime: stat.mtimeMs, data: await readlink(path) });
    else if (stat.isDirectory()) {
      entries.push({ path: name, kind: 'directory', mtime: stat.mtimeMs });
      for (const child of (await readdir(path)).sort()) await visit(join(path, child), `${name}/${child}`);
    } else entries.push({ path: name, kind: 'file', mtime: stat.mtimeMs, data: (await readFile(path)).toString('base64') });
  }
  await visit(root, '');
  return entries;
}

test('retention keeps one PASS and three FAILs, with negative runs sharing the FAIL quota', async () => {
  await fixture(async (root) => {
    const oldPass = await run(root, 'run-pass-old', { time: 1 });
    const newestPass = await run(root, 'run-pass-new', { time: 9 });
    const failures: FixtureRun[] = [];
    for (let i = 1; i <= 5; i++) failures.push(await run(root, `run-fail-${i}`, {
      passed: false, time: i, negative: i === 2 || i === 5,
    }));
    const result = await cleanupRuns(root, { dryRun: false });
    assert.deepEqual(result.removedRuns, ['run-fail-1', 'run-fail-2', 'run-pass-old']);
    assert.deepEqual(result.trimmedRuns, ['run-fail-3', 'run-fail-4', 'run-fail-5', 'run-pass-new']);
    assert.deepEqual(result.protectedRuns, []);
    assert.deepEqual(result.skippedRuns, []);
    const removedBytes = bytes(oldPass.files) + bytes(failures[0]!.files) + bytes(failures[1]!.files);
    assert.equal(result.freedBytes, removedBytes + 4 * bytes(RUNTIME));
    await missing(oldPass.path);
    for (const kept of [newestPass, ...failures.slice(2)]) {
      await evidencePreserved(kept);
      await runtimeRemoved(kept.path);
    }
  });
});

test('scenario and displayScale have separate quotas and omitted scale groups with scale 1', async () => {
  await fixture(async (root) => {
    for (const [scenario, scale, label] of [
      ['counter', 1, 'counter-one'], ['counter', 2, 'counter-two'], ['orbital', 1, 'orbital-one'],
    ] as const) {
      for (let i = 1; i <= 2; i++) await run(root, `run-${label}-pass-${i}`, {
        scenario, ...(scale === 1 && i === 1 ? {} : { displayScale: scale }), time: i,
      });
      for (let i = 1; i <= 4; i++) await run(root, `run-${label}-fail-${i}`, {
        scenario, ...(scale === 1 && i === 1 ? {} : { displayScale: scale }), time: i, passed: false,
      });
    }
    const result = await cleanupRuns(root, { dryRun: false });
    assert.deepEqual(result.removedRuns, [
      'run-counter-one-fail-1', 'run-counter-one-pass-1',
      'run-counter-two-fail-1', 'run-counter-two-pass-1',
      'run-orbital-one-fail-1', 'run-orbital-one-pass-1',
    ]);
    assert.equal(result.trimmedRuns.length, 12);
    assert.deepEqual(result.skippedRuns, []);
  });
});

test('newest uses directory/report mtime rather than run name order', async () => {
  await fixture(async (root) => {
    const latestDirectory = await run(root, 'run-a-directory', { directoryTime: 50, reportTime: 1 });
    const latestReport = await run(root, 'run-z-report', { directoryTime: 2, reportTime: 40 });
    const result = await cleanupRuns(root, { dryRun: false });
    assert.deepEqual(result.removedRuns, ['run-z-report']);
    assert.deepEqual(result.trimmedRuns, ['run-a-directory']);
    assert.equal((await lstat(latestDirectory.path)).mtimeMs, (EPOCH + 50) * 1000);
    await evidencePreserved(latestDirectory);
    await missing(latestReport.path);
  });
});

test('canonical references preserve old PASS/FAIL evidence while allowing runtime trimming', async () => {
  await fixture(async (root) => {
    const runs = join(root, 'runs');
    const canonical = join(root, 'canonical');
    const references = ['run-ref-md', 'run-ref-fact', 'run-ref-goal', 'run-ref-case'];
    const kept: FixtureRun[] = [];
    for (let i = 0; i < references.length; i++) kept.push(await run(runs, references[i]!, { passed: i === 0, time: i }));
    const newest = await run(runs, 'run-new-pass', { time: 20 });
    for (let i = 1; i <= 4; i++) await run(runs, `run-new-fail-${i}`, { passed: false, time: 20 + i });
    await tree(canonical, {
      'README.md': '.work/ui-test-engine/run-ref-md/report.json',
      '.oc/data/engine-facts/engine-ui-simulations.yml': 'checked_on: run-ref-fact',
      '.oc/goals/goal--orbital-route-dynamics.yaml': 'note: .work/ui-test-engine/run-ref-goal/process.log',
      '.oc/data/verification-cases/orbital-route-shows-schedule-loop.yml': 'source: .work/ui-test-engine/run-ref-case/report.json',
    });
    const protectedRunIds = await referencedRunIds([canonical]);
    assert.deepEqual([...protectedRunIds].sort(), references.slice().sort());
    const result = await cleanupRuns(runs, { protectedRunIds, dryRun: false });
    assert.deepEqual(result.protectedRuns, references.slice().sort());
    assert.deepEqual(result.removedRuns, ['run-new-fail-1']);
    for (const retained of [...kept, newest]) {
      await evidencePreserved(retained);
      await runtimeRemoved(retained.path);
    }
  });
});

test('active markers and explicit active IDs are entirely untouched and do not consume retention', async () => {
  await fixture(async (root) => {
    const marked = await run(root, 'run-active-marker', { time: 30 });
    const explicit = await run(root, 'run-active-explicit', { time: 40 });
    const dangling = await run(root, 'run-active-dangling', { time: 50 });
    const directoryMarker = await run(root, 'run-active-directory', { time: 60 });
    const invalid = await run(root, 'run-active-invalid', { time: 70 });
    await writeFile(join(marked.path, '.active.json'), '{}');
    await symlink(join(root, 'nonexistent'), join(dangling.path, '.active.json'));
    await mkdir(join(directoryMarker.path, '.active.json'));
    await writeFile(join(invalid.path, '.active.json'), 'not JSON');
    await writeFile(join(invalid.path, 'report.json'), '{');
    const before = await Promise.all([marked, explicit, dangling, directoryMarker, invalid].map((entry) => snapshot(entry.path)));
    const completed = await run(root, 'run-completed', { time: 1 });
    const result = await cleanupRuns(root, {
      dryRun: false, activeRunIds: new Set(['run-active-explicit']),
      protectedRunIds: new Set(['run-active-marker', 'run-active-explicit']),
    });
    assert.deepEqual(result.removedRuns, []);
    assert.deepEqual(result.trimmedRuns, ['run-completed']);
    assert.deepEqual(result.skippedRuns, [
      'run-active-dangling', 'run-active-directory', 'run-active-explicit', 'run-active-invalid', 'run-active-marker',
    ]);
    assert.deepEqual(result.protectedRuns, []);
    assert.deepEqual(await Promise.all([marked, explicit, dangling, directoryMarker, invalid].map((entry) => snapshot(entry.path))), before);
    await evidencePreserved(completed);
    assert.equal(result.freedBytes, bytes(RUNTIME));
  });
});

test('missing, malformed, mismatched and non-final reports are skipped without touching data', async () => {
  await fixture(async (root) => {
    const reports: Record<string, string> = {
      'run-malformed': '{',
      'run-mismatched': JSON.stringify({ runId: 'run-other', passed: true, scenario: 'counter' }),
      'run-array': '[]',
      'run-null': 'null',
      'run-string-passed': JSON.stringify({ runId: 'run-string-passed', passed: 'false', scenario: 'counter' }),
      'run-empty-scenario': JSON.stringify({ runId: 'run-empty-scenario', passed: false, scenario: ' \t' }),
      'run-missing-scenario': JSON.stringify({ runId: 'run-missing-scenario', passed: false }),
      'run-scale-string': JSON.stringify({ runId: 'run-scale-string', passed: false, scenario: 'counter', displayScale: '2' }),
      'run-scale-null': JSON.stringify({ runId: 'run-scale-null', passed: false, scenario: 'counter', displayScale: null }),
      'run-scale-zero': JSON.stringify({ runId: 'run-scale-zero', passed: false, scenario: 'counter', displayScale: 0 }),
    };
    await tree(join(root, 'run-missing'), RUNTIME);
    for (const [id, report] of Object.entries(reports)) await tree(join(root, id), { ...RUNTIME, 'report.json': report });
    const linked = join(root, 'run-report-link');
    await tree(linked, RUNTIME);
    const outsideReport = join(root, 'external-report.json');
    await writeFile(outsideReport, JSON.stringify({ runId: 'run-report-link', passed: true, scenario: 'counter' }));
    await symlink(outsideReport, join(linked, 'report.json'));
    const before = await snapshot(root);
    const result = await cleanupRuns(root, { dryRun: false });
    assert.deepEqual(result.skippedRuns, [...Object.keys(reports), 'run-missing', 'run-report-link'].sort());
    assert.deepEqual(result.removedRuns, []);
    assert.deepEqual(result.trimmedRuns, []);
    assert.equal(result.freedBytes, 0);
    assert.deepEqual(await snapshot(root), before);
  });
});

test('non-run directories, invalid names, files and symlink run roots are never traversed or removed', async () => {
  await fixture(async (root) => {
    const runs = join(root, 'runs');
    const outside = await run(root, 'outside-target');
    for (const id of ['udp-proof-running', 'notes', 'run_bad', 'run-', 'run-bad_name']) {
      await run(runs, id, { time: 1 });
    }
    await symlink(outside.path, join(runs, 'run-link'));
    await writeFile(join(runs, 'run-regular-file'), 'not a generated run directory');
    const before = await snapshot(root);
    const result = await cleanupRuns(runs, { dryRun: false });
    assert.deepEqual(result.skippedRuns, ['run-link', 'run-regular-file']);
    assert.deepEqual(result.removedRuns, []);
    assert.deepEqual(result.trimmedRuns, []);
    assert.equal(result.freedBytes, 0);
    assert.deepEqual(await snapshot(root), before);
    const alias = join(root, 'alias');
    await symlink(runs, alias);
    const withAlias = await snapshot(root);
    assert.equal((await cleanupRuns(alias, { dryRun: false })).freedBytes, 0);
    assert.equal((await cleanupRuns(join(alias, 'notes'), { dryRun: false })).freedBytes, 0);
    assert.deepEqual(await snapshot(root), withAlias);
  });
});

test('retained runs trim only known runtime entries and preserve report/log/PNG plus unknown notes', async () => {
  await fixture(async (root) => {
    const retained = await run(root, 'run-retained');
    const notes = {
      'notes.md': 'user-owned investigation notes',
      'screenshots/custom.png': 'additional user screenshot',
      'script-output/ui-test/notes.txt': 'extra capture explanation',
      'cache/user-data.txt': 'a name resembling runtime is not enough',
      'save.zip': 'unknown save evidence',
    };
    await tree(retained.path, notes);
    const result = await cleanupRuns(root, { dryRun: false });
    assert.deepEqual(result.trimmedRuns, ['run-retained']);
    assert.deepEqual(result.removedRuns, []);
    assert.deepEqual(result.skippedRuns, []);
    assert.equal(result.freedBytes, bytes(RUNTIME));
    await evidencePreserved(retained);
    await runtimeRemoved(retained.path);
    for (const [name, value] of Object.entries(notes)) assert.equal(await readFile(join(retained.path, name), 'utf8'), value);
  });
});

test('unknown data also blocks whole-run expiry without blocking safe runtime trimming', async () => {
  await fixture(async (root) => {
    const first = await run(root, 'run-old-notes', { time: 1 });
    const second = await run(root, 'run-old-script-output', { time: 2 });
    await tree(first.path, { 'notes.md': 'keep user notes' });
    await tree(second.path, { 'script-output/ui-test/extra.png': 'keep extra capture' });
    for (const entry of [first, second]) await utimes(entry.path, EPOCH, EPOCH);
    await run(root, 'run-newest', { time: 3 });
    const result = await cleanupRuns(root, { dryRun: false });
    assert.deepEqual(result.removedRuns, []);
    assert.deepEqual(result.skippedRuns, ['run-old-notes', 'run-old-script-output']);
    assert.deepEqual(result.trimmedRuns, ['run-newest', 'run-old-notes', 'run-old-script-output']);
    await evidencePreserved(first);
    await evidencePreserved(second);
    assert.equal(await readFile(join(first.path, 'notes.md'), 'utf8'), 'keep user notes');
    assert.equal(await readFile(join(second.path, 'script-output/ui-test/extra.png'), 'utf8'), 'keep extra capture');
  });
});

test('runtime-looking names with unexpected types are preserved as unknown user data', async () => {
  await fixture(async (root) => {
    const old = await run(root, 'run-old', { runtime: false, time: 1 });
    await tree(old.path, { 'mods': 'this is a user file, not a mod directory', 'config.ini/notes.txt': 'this is a user directory' });
    await utimes(old.path, EPOCH + 1, EPOCH + 1);
    await run(root, 'run-new', { time: 2 });
    const result = await cleanupRuns(root, { dryRun: false });
    assert.deepEqual(result.removedRuns, []);
    assert.deepEqual(result.skippedRuns, ['run-old']);
    assert.deepEqual(result.trimmedRuns, ['run-new']);
    assert.equal(await readFile(join(old.path, 'mods'), 'utf8'), 'this is a user file, not a mod directory');
    assert.equal(await readFile(join(old.path, 'config.ini/notes.txt'), 'utf8'), 'this is a user directory');
  });
});

test('dry run is the default, leaves contents/mtimes unchanged, and computes the apply plan', async () => {
  await fixture(async (root) => {
    const old = await run(root, 'run-old', { time: 1 });
    const retained = await run(root, 'run-new', { time: 2 });
    const before = await snapshot(root);
    const plan = await cleanupRuns(root);
    assert.deepEqual(plan.removedRuns, ['run-old']);
    assert.deepEqual(plan.trimmedRuns, ['run-new']);
    assert.equal(plan.freedBytes, bytes(old.files) + bytes(RUNTIME));
    assert.deepEqual(await snapshot(root), before);
    assert.deepEqual(await cleanupRuns(root, { dryRun: true }), plan);
    assert.deepEqual(await snapshot(root), before);
    assert.deepEqual(await cleanupRuns(root, { dryRun: false }), plan);
    await missing(old.path);
    await evidencePreserved(retained);
  });
});

test('trimming preserves retention timestamps and repeated cleanup is idempotent', async () => {
  await fixture(async (root) => {
    const referenced = await run(root, 'run-reference', { time: 1 });
    const previous = await run(root, 'run-present', { time: 2 });
    const options = { protectedRunIds: new Set(['run-reference']), dryRun: false };
    await cleanupRuns(root, options);
    assert.equal((await lstat(referenced.path)).mtimeMs, (EPOCH + 1) * 1000);
    assert.equal((await lstat(previous.path)).mtimeMs, (EPOCH + 2) * 1000);
    const next = await run(root, 'run-next', { time: 3 });
    const result = await cleanupRuns(root, options);
    assert.deepEqual(result.removedRuns, ['run-present']);
    assert.deepEqual(result.trimmedRuns, ['run-next']);
    assert.deepEqual(result.protectedRuns, ['run-reference']);
    await evidencePreserved(referenced);
    await evidencePreserved(next);
    const repeated = await cleanupRuns(root, options);
    assert.deepEqual(repeated, {
      removedRuns: [], trimmedRuns: [], protectedRuns: ['run-reference'], skippedRuns: [], freedBytes: 0,
    });
  });
});

test('ttl expiry removes runs beyond quotas, spares documented evidence and blocks on unknown files', async () => {
  await fixture(async (root) => {
    const expiredPass = await run(root, 'run-expired-pass', { time: 1 });
    const freshPass = await run(root, 'run-fresh-pass', { time: 8 });
    const freshFail = await run(root, 'run-fresh-fail', { passed: false, time: 9 });
    const documented = await run(root, 'run-expired-documented', { time: 3 });
    const unknown = await run(root, 'run-expired-unknown', { passed: false, time: 4 });
    await tree(unknown.path, { 'notes.md': 'user notes' });
    const probe = await run(root, 'run-expired-probe', { time: 2 });
    await writeFile(join(probe.path, 'report.json'), JSON.stringify({
      runId: 'run-expired-probe', passed: true, process: 'complete',
    }));
    for (const entry of [unknown, probe]) {
      await utimes(join(entry.path, 'report.json'), EPOCH + 4, EPOCH + 4);
      await utimes(entry.path, EPOCH + 4, EPOCH + 4);
    }
    const result = await cleanupRuns(root, {
      dryRun: false, ttlMs: 5000, now: (EPOCH + 10) * 1000, protectedRunIds: new Set(['run-expired-documented']),
    });
    assert.ok(result.removedRuns.includes('run-expired-pass'), 'sole pass must expire by ttl despite the pass quota');
    assert.ok(result.removedRuns.includes('run-expired-probe'), 'legacy probe must fully expire instead of trimming only');
    assert.ok(result.skippedRuns.includes('run-expired-unknown'), 'unknown files must still block whole-run removal');
    assert.deepEqual(result.protectedRuns, ['run-expired-documented']);
    assert.ok(!result.removedRuns.includes('run-fresh-pass'));
    assert.ok(!result.removedRuns.includes('run-fresh-fail'));
    await missing(expiredPass.path);
    await missing(probe.path);
    await evidencePreserved(freshPass);
    await evidencePreserved(freshFail);
    await evidencePreserved(documented);
    assert.equal(await readFile(join(unknown.path, 'notes.md'), 'utf8'), 'user notes');
  });
});

test('runtime symlinks and symlinks in expired runs are unlinked without sizing or changing targets', async () => {
  await fixture(async (root) => {
    const runs = join(root, 'runs');
    const external = join(root, 'external');
    await tree(external, { 'large.bin': 'external target content '.repeat(4096) });
    const old = await run(runs, 'run-old', { time: 1 });
    await symlink(external, join(old.path, 'mods', 'external'));
    await symlink(old.path, join(old.path, 'mods', 'cycle'));
    await utimes(old.path, EPOCH + 1, EPOCH + 1);
    const retained = await run(runs, 'run-retained', { runtime: false, time: 2 });
    await symlink(external, join(retained.path, 'mods'));
    await symlink(join(external, 'large.bin'), join(retained.path, 'config.ini'));
    const before = await snapshot(external);
    const plan = await cleanupRuns(runs);
    assert.deepEqual(plan.removedRuns, ['run-old']);
    assert.deepEqual(plan.trimmedRuns, ['run-retained']);
    assert.equal(plan.freedBytes, bytes(old.files));
    assert.deepEqual(await snapshot(external), before);
    assert.deepEqual(await cleanupRuns(runs, { dryRun: false }), plan);
    await missing(old.path);
    await missing(join(retained.path, 'mods'));
    await missing(join(retained.path, 'config.ini'));
    await evidencePreserved(retained);
    assert.deepEqual(await snapshot(external), before);
  });
});

test('reference scanner reads canonical text files only and never follows file/directory/ancestor symlinks', async () => {
  await fixture(async (root) => {
    const canonical = join(root, 'canonical');
    const external = join(root, 'external');
    await tree(canonical, {
      'README.md': '`run-md` and .work/ui-test-engine/run-md/report.json',
      'nested/entity.yml': 'proof: run-yml',
      'goal.yaml': 'proof: run-yaml',
      'proof.html': '<a href="run-html/after-ui.png">proof</a>',
      'UPPER.MD': 'run-upper',
      'ignored.txt': 'run-ignored-txt',
      'boundary.md': 'notrun-false prefix_run-false run-bad_name run-good-hyphens-123',
    });
    await tree(external, { 'proof.md': 'run-external-only', 'nested/proof.yml': 'run-ancestor-only' });
    await symlink(join(external, 'proof.md'), join(canonical, 'linked.md'));
    await symlink(external, join(canonical, 'linked-directory'));
    await symlink(canonical, join(canonical, 'cycle'));
    const alias = join(root, 'alias');
    await symlink(external, alias);
    const result = await referencedRunIds([
      canonical, join(canonical, 'README.md'), join(canonical, 'linked.md'),
      alias, join(alias, 'nested'), join(alias, 'nested/proof.yml'), join(root, 'missing'),
    ]);
    assert.deepEqual([...result].sort(), [
      'run-good-hyphens-123', 'run-html', 'run-md', 'run-upper', 'run-yaml', 'run-yml',
    ]);
    assert.deepEqual([...await referencedRunIds([join(canonical, 'README.md')])], ['run-md']);
  });
});

test('missing roots are harmless and filesystem-root cleanup is rejected', async () => {
  await fixture(async (root) => {
    assert.deepEqual(await cleanupRuns(join(root, 'missing'), { dryRun: false }), {
      removedRuns: [], trimmedRuns: [], protectedRuns: [], skippedRuns: [], freedBytes: 0,
    });
    assert.deepEqual([...await referencedRunIds([])], []);
    await assert.rejects(cleanupRuns('/', { dryRun: false }), /\[artifacts\]/);
  });
});
