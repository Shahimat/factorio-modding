import assert from 'node:assert/strict';
import { tmpdir } from 'node:os';
import { test, type TestContext } from 'node:test';

import { RunJournal, completedCleanly, describeEvent, describeStop, noComplaints, processChecks, protocolLine, stopDiagnosis } from '../../src/journal.ts';
import { parseEvent, type NativeEvent } from '../../src/protocol.ts';
import { runProcess, type ProcessResult } from '../../src/process.ts';

function protocolLineText(fields: Readonly<Record<string, unknown>>): string {
  return `  16.829 Script @__shm-ui-test-engine__/scenario-driver.lua:31: SHM_UI_TEST ${JSON.stringify({ protocol: 1, run_id: 'run-test', ...fields })}`;
}

const STARTED = protocolLineText({ tick: 0, type: 'started', scenario: 'orbital' });
const LOCATED = protocolLineText({ tick: 120, type: 'located', step: 'open', position: { x: 640, y: 393 } });
const INPUT = protocolLineText({ tick: 150, type: 'input', step: 'open', action: 'mouse_click' });
const STARTUP = [
  '   0.000 Initializing Steam API.',
  '   0.000 Error SteamContextInterface.cpp:60: Steam API could not be initialized: Cannot create IPC pipe to Steam client process.  Steam is probably not running.',
  '   0.290 Info ModManager.cpp:455: FeatureFlag: expansion, expansion-shaders, freezing, quality, rail-bridges, segmented-units, space-travel, spoiling',
];
const GUARD = '  18.301 Script @__shm-orbital-logistics__/src/gui/events/on_gui_click.lua:13: OL-GUI-ERROR on_gui_click: Unknown filter type: accumulator';

interface FakeGameOptions {
  readonly lines: readonly string[];
  readonly timeoutMs: number;
  readonly noEventMs?: number;
}

/** A child process prints the journal of a game while the runner composition of the launchers listens. */
async function runFakeGame(t: TestContext, options: FakeGameOptions): Promise<{
  readonly result: ProcessResult;
  readonly events: readonly NativeEvent[];
  readonly logged: readonly string[];
  readonly checks: ReturnType<typeof processChecks>;
}> {
  const script = `${options.lines.map((line) => `console.log(${JSON.stringify(line)});`).join(' ')} setInterval(() => {}, 1000);`;
  const journal = new RunJournal();
  const events: NativeEvent[] = [];
  const logged: string[] = [];
  t.mock.method(console, 'log', (text: string) => { logged.push(text); });
  const result = await runProcess({
    binary: process.execPath, args: ['-e', script], cwd: tmpdir(), timeoutMs: options.timeoutMs, killGraceMs: 100, fatalGraceMs: 50,
    ...(options.noEventMs === undefined ? {} : { noEventMs: options.noEventMs }),
    onLine: protocolLine(journal, 'run-test', {
      label: 'native', phase: 'the unit-test phase', observe: (event) => { events.push(event); },
    }),
  });
  return { result, events, logged, checks: processChecks(result, journal) };
}

function stopped(overrides: Partial<ProcessResult> = {}): ProcessResult {
  return {
    reason: 'timeout', code: 1, signal: null, diagnostics: [], log: '', elapsedMs: 180_000,
    firstActivityMs: undefined, lastActivityMs: undefined,
    fatalLines: [], logTail: [], lineCount: 0, ...overrides,
  };
}

test('protocol lines carry elapsed time and step; a guard line stops the run and names its class and line', async (t) => {
  // Regression: the console printed `native: located` without the step and the time, and a guard line did not stop the run.
  const game = await runFakeGame(t, {
    timeoutMs: 5000,
    lines: [
      ...STARTUP, STARTED, LOCATED, INPUT,
      protocolLineText({ tick: 580, type: 'located', step: 'expand', position: { x: 641, y: 393 } }),
      GUARD,
    ],
  });
  assert.equal(game.result.reason, 'fatal-line');
  assert.equal(game.events.length, 4);
  assert.deepEqual(game.logged.map((line) => line.replace(/^\[\+\d+\.\ds\] /, '')), [
    'native: started orbital (tick 0)',
    'native: located step=open (640, 393) (tick 120)',
    'native: input step=open mouse_click (tick 150)',
    'native: located step=expand (641, 393) (tick 580)',
  ]);
  for (const line of game.logged) assert.match(line, /^\[\+\d+\.\ds\] native: /);
  const failed = game.checks.filter((check) => !check.passed);
  assert.deepEqual(failed.map((check) => check.name), ['process completed', 'fatal journal line [mod-handler]']);
  assert.equal(failed[1]?.detail, GUARD);
  const detail = failed[0]?.detail ?? '';
  const first = detail.split('\n')[0] ?? '';
  assert.match(first, /^fatal-line; code=(null|0); signal=(SIGTERM|SIGKILL|null)$/);
  // The outcome opens the diagnosis exactly once.
  assert.equal(detail.split('\n').filter((line) => line.startsWith('fatal-line;')).length, 1);
  assert.match(detail, /\nelapsed \d+\.\d s; protocol events: 4 \(first at \+\d+\.\ds, last at \+\d+\.\ds\); last step: expand \(located \+\d+\.\ds, input not sent\); last event: located step=expand \(641, 393\) \(\+\d+\.\ds, tick 580\)\n/);
  assert.match(detail, /fatal journal lines:\n  \[mod-handler\] \+\d+\.\ds .*OL-GUI-ERROR on_gui_click: Unknown filter type: accumulator\n/);
  assert.match(detail, /log tail \(last 8 of 8 lines; a fatal line ends with ← its class\):\n/);
  assert.ok(detail.split('\n').at(-1)?.endsWith(`${GUARD} ← mod-handler`));
  // The benign `Error` lines of a startup are shown but never marked.
  assert.match(detail, /\n  \+\d+\.\ds    0.000 Error SteamContextInterface\.cpp:60: Steam API could not be initialized[^\n]*\n/);
  assert.doesNotMatch(detail, /Steam API could not be initialized[^\n]*←/);
});

test('a run without a single protocol event reports the no-event cause together with the journal tail', async (t) => {
  const game = await runFakeGame(t, { timeoutMs: 5000, noEventMs: 300, lines: STARTUP });
  assert.equal(game.result.reason, 'no-events');
  assert.deepEqual(game.events, []);
  assert.deepEqual(game.logged, []);
  const failed = game.checks.filter((check) => !check.passed);
  assert.deepEqual(failed.map((check) => check.name), ['process completed']);
  const detail = failed[0]?.detail ?? '';
  assert.match(detail.split('\n')[0] ?? '', /^no-events; code=(null|0); signal=(SIGTERM|SIGKILL)$/);
  assert.match(detail, /\nelapsed \d+\.\d s; protocol events: 0 — the scenario was never reached; last step: none; last event: none\n/);
  assert.doesNotMatch(detail, /fatal journal lines:/);
  assert.match(detail, /log tail \(last 3 of 3 lines; a fatal line ends with ← its class\):\n(  \+\d+\.\ds [^\n]*\n){2}  \+\d+\.\ds    0\.290 Info ModManager\.cpp:455: FeatureFlag: [^\n]*$/);
});

test('a timeout names the elapsed time, the last step and the last event', async (t) => {
  const game = await runFakeGame(t, { timeoutMs: 300, lines: [...STARTUP, STARTED, LOCATED] });
  assert.equal(game.result.reason, 'timeout');
  const failed = game.checks.filter((check) => !check.passed);
  assert.deepEqual(failed.map((check) => check.name), ['process completed']);
  const detail = failed[0]?.detail ?? '';
  assert.match(detail.split('\n')[0] ?? '', /^timeout; code=(null|0); signal=(SIGTERM|SIGKILL)$/);
  assert.match(detail, /\nelapsed \d+\.\d s; protocol events: 2 \(first at \+\d+\.\ds, last at \+\d+\.\ds\); last step: open \(located \+\d+\.\ds, input not sent\); last event: located step=open \(640, 393\) \(\+\d+\.\ds, tick 120\)\n/);
});

test('a completed run keeps its one-line outcome and every process check passes', async (t) => {
  const game = await runFakeGame(t, { timeoutMs: 5000, lines: [...STARTUP, STARTED, LOCATED, INPUT, protocolLineText({ tick: 240, type: 'complete' })] });
  assert.equal(game.result.reason, 'complete');
  assert.equal(completedCleanly(game.result), true);
  assert.equal(game.logged.length, 4);
  assert.ok(game.logged[3] !== undefined && game.logged[3].endsWith(' native: complete (tick 240)'));
  assert.ok(game.checks.every((check) => check.passed));
  assert.match(game.checks[0]?.detail ?? '', /^complete; code=null; signal=SIGTERM$/);
});

test('an event of another run is a protocol error that names the phase', async (t) => {
  const game = await runFakeGame(t, {
    timeoutMs: 5000,
    lines: [STARTUP[0] ?? '', protocolLineText({ tick: 0, type: 'started', scenario: 'orbital', run_id: 'foreign' })],
  });
  assert.equal(game.result.reason, 'protocol-error');
  assert.deepEqual(game.result.diagnostics, ['[protocol] wrong run identity in the unit-test phase']);
  assert.deepEqual(game.checks.map((check) => [check.name, check.passed]), [
    ['process completed', false], ['process diagnostic', false],
  ]);
});

test('every protocol event reads as a line with its step, test or capture role', () => {
  const text = (fields: Readonly<Record<string, unknown>>): string => {
    const event = parseEvent(protocolLineText({ ...fields, tick: 7 }));
    assert.ok(event);
    return describeEvent(event);
  };
  assert.equal(text({ type: 'started', scenario: 'counter', tests: ['Counter › increments'] }), 'started counter (1 test)');
  assert.equal(text({ type: 'test-start', id: '1', name: 'Counter › increments' }), 'test-start #1 Counter › increments');
  assert.equal(text({
    type: 'test-end', id: '1', name: 'Counter › increments', passed: false, duration: 20, error: 'wrong caption',
    checks: [{ name: 'caption', passed: false, detail: 'expected 1' }],
  }), 'FAIL Counter › increments (1 assertions): wrong caption');
  assert.equal(text({ type: 'capture-request', role: 'after' }), 'capture-request after');
  assert.equal(text({ type: 'located', step: '1:2', position: { x: 1.5, y: -2 } }), 'located step=1:2 (1.5, -2)');
  assert.equal(text({ type: 'located', position: { x: 1.5, y: -2 } }), 'located (1.5, -2)');
  assert.equal(text({ type: 'input', step: 'drag', action: 'mouse_drag' }), 'input step=drag mouse_drag');
  assert.equal(text({ type: 'checkpoint', checks: [{ name: 'state', expected: true, actual: true }], frame: { x: 0, y: 0, width: 1, height: 1 } }), 'checkpoint (1 assertions)');
  assert.equal(text({
    type: 'result',
    checks: [{ name: 'a', expected: 1, actual: 1 }, { name: 'b', expected: 'x', actual: 'y' }],
  }), 'result (2 assertions, 1 failed)');
  assert.equal(text({ type: 'capture', role: 'before' }), 'capture before');
  assert.equal(text({ type: 'complete' }), 'complete');
  assert.equal(text({ type: 'error', source: 'simulation', message: 'line one\nline two' }), 'error simulation: line one');
});

test('the journal follows steps of scenarios, specs and runner markers', () => {
  const journal = new RunJournal();
  journal.record({ label: 'located step=open (1, 2)', elapsedMs: 100, step: 'open', input: false });
  assert.deepEqual(journal.lastStep, { step: 'open', locatedMs: 100, inputMs: undefined });
  journal.record({ label: 'input step=open mouse_click', elapsedMs: 130, step: 'open', input: true });
  assert.deepEqual(journal.lastStep, { step: 'open', locatedMs: 100, inputMs: 130 });
  journal.record({ label: 'located step=1:2 (1, 2)', elapsedMs: 900, step: '1:2', input: false });
  journal.record({ label: 'ready', elapsedMs: 950 });
  assert.deepEqual(journal.lastStep, { step: '1:2', locatedMs: 900, inputMs: undefined });
  assert.equal(journal.events, 4);
  assert.deepEqual(journal.lastEvent, { label: 'ready', elapsedMs: 950 });
  const marker = new RunJournal();
  marker.record({ label: 'saving finished', elapsedMs: 40_000, input: true });
  assert.equal(marker.lastStep, undefined);
});

test('a stop diagnosis adds runner facts to the outcome line and cuts very long journal lines', () => {
  const long = `Error while running event ${'a'.repeat(600)}`;
  const result = stopped({
    reason: 'fatal-line', elapsedMs: 1_230, firstActivityMs: undefined, lineCount: 40,
    fatalLines: [{ class: 'mod-handler', line: long, elapsedMs: 1_100 }], logTail: [{ elapsedMs: 1_100, text: long }],
  });
  const text = describeStop(stopDiagnosis(result), ['0 bytes', 'manual-write.log']);
  const lines = text.split('\n');
  assert.equal(lines[0], 'fatal-line; code=1; signal=null; 0 bytes; manual-write.log');
  assert.equal(lines[1], 'elapsed 1.2 s; protocol events: 0 — the scenario was never reached; last step: none; last event: none');
  assert.equal(lines[2], 'fatal journal lines:');
  assert.equal(lines[3]?.length, '  [mod-handler] +1.1s '.length + 501);
  assert.ok(lines[3]?.endsWith('…'));
  assert.equal(lines[4], 'log tail (last 1 of 40 lines; a fatal line ends with ← its class):');
  assert.ok(lines[5]?.endsWith('… ← mod-handler'));
  assert.equal(lines.length, 6);

  const reached = stopped({
    firstActivityMs: 16_840, lastActivityMs: 99_506, lineCount: 190,
    logTail: [{ elapsedMs: 99_506, text: '  99.506 Script @x: result' }],
  });
  const journal = new RunJournal();
  journal.record({ label: 'result (61 assertions, 7 failed)', elapsedMs: 99_506, tick: 6120 });
  const timeout = describeStop(stopDiagnosis(reached, journal)).split('\n');
  assert.equal(timeout[0], 'timeout; code=1; signal=null');
  assert.equal(timeout[1], 'elapsed 180.0 s; protocol events: 1 (first at +16.8s, last at +99.5s); last step: none; last event: result (61 assertions, 7 failed) (+99.5s, tick 6120)');
  assert.equal(timeout[2], 'log tail (last 1 of 190 lines; a fatal line ends with ← its class):');
  assert.equal(timeout[3], '  +99.5s   99.506 Script @x: result');

  const stalledJournal = new RunJournal();
  stalledJournal.record({ label: 'located step=confirm (1, 2)', elapsedMs: 44_391, tick: 1640, step: 'confirm', input: false });
  const stalled = describeStop(stopDiagnosis(stopped({
    reason: 'stalled', elapsedMs: 155_000, firstActivityMs: 16_840, lastActivityMs: 95_000, lineCount: 5,
  }), stalledJournal)).split('\n');
  assert.equal(stalled[0], 'stalled; code=1; signal=null');
  assert.equal(stalled[1], 'elapsed 155.0 s; protocol events: 1 (first at +16.8s, last at +95.0s, silent for 60.0 s); last step: confirm (located +44.4s, input not sent); last event: located step=confirm (1, 2) (+44.4s, tick 1640)');
  assert.equal(stalled.length, 2);
});

test('process checks fail for a fatal line even when the protocol completed, and list every diagnostic', () => {
  const late = stopped({
    reason: 'complete', signal: 'SIGTERM',
    fatalLines: [{ class: 'game-crash', line: 'Factorio crashed. Generating symbolized stacktrace, please wait ...', elapsedMs: 70_100 }],
    logTail: [{ elapsedMs: 70_100, text: 'Factorio crashed. Generating symbolized stacktrace, please wait ...' }], lineCount: 12,
  });
  const checks = processChecks(late);
  assert.deepEqual(checks.map((check) => [check.name, check.passed]), [
    ['process completed', false], ['fatal journal line [game-crash]', false],
  ]);
  assert.match(checks[0]?.detail ?? '', /^complete; code=1; signal=SIGTERM\n/);

  const diagnosed = stopped({ diagnostics: ['[process] output pipes still open after exit'] });
  assert.deepEqual(processChecks(diagnosed).map((check) => check.name), ['process completed', 'process diagnostic']);
  assert.equal(processChecks(diagnosed)[1]?.detail, '[process] output pipes still open after exit');
  assert.equal(processChecks(diagnosed)[0]?.detail, 'timeout; code=1; signal=null\nelapsed 180.0 s; protocol events: 0 — the scenario was never reached; last step: none; last event: none');
});

test('one failing check per fatal class lists every distinct line of that class', () => {
  const grouped = stopped({
    fatalLines: [
      { class: 'game-crash', line: 'Factorio crashed. Generating symbolized stacktrace, please wait ...', elapsedMs: 30 },
      { class: 'game-crash', line: "   1.203 Error SDLWindow.cpp:191: SDL couldn't be initialized. SDL_Error: No available video device", elapsedMs: 1_230 },
      { class: 'mod-load', line: '   0.860 Error Util.cpp:81: Mods failed to load and loading minimal mode failed. The mod error can be found in the log file.', elapsedMs: 900 },
    ],
  });
  const checks = processChecks(grouped);
  assert.deepEqual(checks.map((check) => [check.name, check.passed, check.detail.split('\n').length]), [
    ['process completed', false, 6], ['fatal journal line [game-crash]', false, 2], ['fatal journal line [mod-load]', false, 1],
  ]);
  assert.ok(checks[1]?.detail.endsWith("SDL couldn't be initialized. SDL_Error: No available video device"));
});

test('a clean completion needs the protocol verdict, and nothing may be left to report after it', () => {
  // Regression: only the passing verdict was asserted; no stop reason may pass for complete.
  assert.equal(completedCleanly(stopped({ reason: 'complete', code: 0, signal: null })), true);
  assert.equal(completedCleanly(stopped({ reason: 'complete', code: null, signal: 'SIGTERM' })), true);
  assert.equal(completedCleanly(stopped({ reason: 'complete', code: 1, signal: null })), false);
  for (const reason of ['native-error', 'timeout', 'exit', 'stalled', 'no-events', 'fatal-line', 'protocol-error', 'interrupted', 'spawn-error'] as const) {
    assert.equal(completedCleanly(stopped({ reason, code: 0, signal: null })), false, reason);
  }
  assert.equal(noComplaints(stopped()), true);
  // Regression: a fatal journal line printed after `complete` has to fail a run.
  assert.equal(noComplaints(stopped({ reason: 'complete', fatalLines: [{ class: 'mod-handler', line: 'OL-TICK-ERROR after complete', elapsedMs: 1 }] })), false);
  assert.equal(noComplaints(stopped({ diagnostics: ['[process] forced end of output wait'] })), false);
});
