import assert from 'node:assert/strict';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { setTimeout as pause } from 'node:timers/promises';

import { Lines, runProcess, type ProcessOptions } from '../../src/process.ts';

function options(script: string): ProcessOptions {
  return {
    binary: process.execPath, args: ['-e', script], cwd: tmpdir(), timeoutMs: 3000, killGraceMs: 100,
    onLine: (line) => line === 'complete' ? 'complete' : undefined,
  };
}

test('line decoding preserves fragmented UTF-8, CRLF and the final unterminated line', () => {
  const found: string[] = [];
  const lines = new Lines((line) => found.push(line));
  const bytes = Buffer.from('GUI: готово\r\nsecond\nlast', 'utf8');
  for (let i = 0; i < bytes.length; i += 1) lines.push(bytes.subarray(i, i + 1));
  lines.finish();
  assert.deepEqual(found, ['GUI: готово', 'second', 'last']);
});

test('native completion closes only its child and leaves no signal handlers behind', async () => {
  const listeners = process.listenerCount('SIGINT');
  const result = await runProcess(options('console.log("complete"); setInterval(() => {}, 1000);'));
  assert.equal(result.reason, 'complete');
  assert.match(result.log, /complete/);
  assert.equal(process.listenerCount('SIGINT'), listeners);
});

test('exit 0 without completion and process crashes are not native success', async () => {
  const empty = await runProcess(options('process.exit(0);'));
  assert.equal(empty.reason, 'exit');
  assert.equal(empty.code, 0);
  const crash = await runProcess(options('process.stderr.write("crashed"); process.exit(7);'));
  assert.equal(crash.reason, 'exit');
  assert.equal(crash.code, 7);
  assert.match(crash.log, /crashed/);
});

test('watchdog terminates a stalled child and escalates if SIGTERM is ignored', async () => {
  const stalled = await runProcess({ ...options('setInterval(() => {}, 1000);'), timeoutMs: 150 });
  assert.equal(stalled.reason, 'timeout');
  const stubborn = await runProcess(options('process.on("SIGTERM", () => {}); console.log("complete"); setInterval(() => {}, 1000);'));
  assert.equal(stubborn.reason, 'complete');
  assert.equal(stubborn.signal, 'SIGKILL');
});

test('spawn and protocol errors are contained and reported instead of hanging', async () => {
  const missing = await runProcess({ ...options(''), binary: join(tmpdir(), 'shm-ui-test-nonexistent-executable') });
  assert.equal(missing.reason, 'spawn-error');
  assert.ok(missing.diagnostics.length > 0);
  const invalid = await runProcess({
    ...options('console.log("malformed"); setInterval(() => {}, 1000);'),
    onLine: () => { throw new Error('[protocol] bad payload'); },
  });
  assert.equal(invalid.reason, 'protocol-error');
  assert.match(invalid.diagnostics.join(' '), /\[protocol\]/);
  const native = await runProcess({ ...options('console.log("error"); setInterval(() => {}, 1000);'), onLine: () => 'native-error' });
  assert.equal(native.reason, 'native-error');
});

test('an exited parent with inherited output pipes cannot bypass the watchdog', async () => {
  // Regression: waiting for close alone hung until the grandchild released pipes.
  const script = `
    const {spawn} = require('node:child_process');
    spawn(process.execPath, ['-e', 'setTimeout(() => {}, 3000)'], {stdio: ['ignore', 1, 2]});
    process.exit(3);
  `;
  const start = performance.now();
  const result = await runProcess({ ...options(script), timeoutMs: 100, killGraceMs: 25 });
  assert.ok(performance.now() - start < 2000);
  assert.equal(result.code, 3);
  assert.ok(result.diagnostics.some((line) => line.includes('pipes')));
  assert.notEqual(result.reason, 'complete');
});

test('leader close cannot cancel cleanup of a SIGTERM-ignoring descendant with no pipes', async () => {
  const script = `
    const {spawn} = require('node:child_process');
    const child = spawn(process.execPath, ['-e',
      'process.on("SIGTERM", () => {}); process.send("ready"); setInterval(() => {}, 1000);'
    ], {stdio: ['ignore', 'ignore', 'ignore', 'ipc']});
    child.on('message', () => { console.log('descendant=' + child.pid); console.log('complete'); });
  `;
  const result = await runProcess(options(script));
  const pid = Number(/descendant=(\d+)/.exec(result.log)?.[1]);
  assert.ok(Number.isInteger(pid) && pid > 0);
  const alive = (): boolean => {
    try { process.kill(pid, 0); return true; }
    catch (cause: unknown) {
      if (cause instanceof Error && 'code' in cause && cause.code === 'ESRCH') return false;
      throw cause;
    }
  };
  try {
    for (let attempt = 0; attempt < 50 && alive(); attempt += 1) await pause(20);
    assert.equal(result.reason, 'complete');
    assert.equal(alive(), false);
  } finally {
    if (alive()) process.kill(pid, 'SIGKILL');
  }
});

test('a fatal journal line stops the game at once instead of waiting for the deadline', async () => {
  // Regression: a crashed game stayed alive until the watchdog and the cause stayed in process.log only.
  for (const [line, fatalClass] of [
    ['Factorio crashed. Generating symbolized stacktrace, please wait ...', 'game-crash'],
    ['   0.860 Error Util.cpp:81: Mods failed to load and loading minimal mode failed. The mod error can be found in the log file.', 'mod-load'],
    ['  18.301 Script @__shm-orbital-logistics__/src/gui/events/on_gui_click.lua:13: OL-GUI-ERROR on_gui_click: Unknown filter type: accumulator', 'mod-handler'],
  ] as const) {
    const start = performance.now();
    const result = await runProcess({
      ...options(`console.log("   0.000 Initializing Steam API."); console.log(${JSON.stringify(line)}); setInterval(() => {}, 1000);`),
      fatalGraceMs: 50,
    });
    assert.equal(result.reason, 'fatal-line', line);
    assert.ok(performance.now() - start < 2000, line);
    assert.deepEqual(result.fatalLines.map((fatal) => [fatal.class, fatal.line]), [[fatalClass, line]]);
    assert.equal(result.logTail.at(-1)?.text, line);
  }
  const late = await runProcess(options(`
    process.on('SIGTERM', () => {});
    require('node:fs').writeSync(1, 'complete\\n');
    setTimeout(() => { require('node:fs').writeSync(1, 'Error while running event shm-orbital-logistics::on_nth_tick(10)\\n'); process.exit(0); }, 50);
  `));
  assert.equal(late.reason, 'complete');
  assert.deepEqual(late.fatalLines.map((fatal) => fatal.class), ['mod-handler']);
});

test('after a fatal line the journal is still read for a moment, keeping the cause behind a crash headline', async () => {
  // Regression risk: a signal right at the `Factorio crashed` headline loses the subsystem error printed ~1.2 s later.
  const headline = 'Factorio crashed. Generating symbolized stacktrace, please wait ...';
  const cause = "   1.203 Error SDLWindow.cpp:191: SDL couldn't be initialized. SDL_Error: No available video device";
  const start = performance.now();
  const result = await runProcess({
    ...options(`console.log(${JSON.stringify(headline)}); setTimeout(() => { console.log(${JSON.stringify(cause)}); console.log(${JSON.stringify(headline)}); }, 1200); setInterval(() => {}, 1000);`),
    timeoutMs: 5000,
  });
  const spent = performance.now() - start;
  assert.equal(result.reason, 'fatal-line');
  assert.ok(spent >= 2000 && spent < 3500, String(spent));
  // A repeated line is reported once.
  assert.deepEqual(result.fatalLines.map((fatal) => fatal.line), [headline, cause]);
});

test('a fatal journal line names the stop even when the game quits by itself or the deadline fires first', async () => {
  const quit = await runProcess(options(`
    require('node:fs').writeSync(1, 'Error while running event shm-ui-test-engine::on_tick (ID 0)\\nError when running interface function x.y: registry assignment 1 To: expected vulcanus, got gleba\\n');
    process.exit(1);
  `));
  assert.equal(quit.reason, 'fatal-line');
  assert.equal(quit.code, 1);
  assert.equal(quit.logTail.at(-1)?.text, 'Error when running interface function x.y: registry assignment 1 To: expected vulcanus, got gleba');

  const racing = await runProcess({
    ...options("setTimeout(() => console.log('Factorio crashed. Generating symbolized stacktrace, please wait ...'), 100); setInterval(() => {}, 1000);"),
    timeoutMs: 200, killGraceMs: 50, fatalGraceMs: 1000,
  });
  assert.equal(racing.reason, 'fatal-line');
});

test('a run that never reaches its scenario stops by the no-event bound, not by the deadline', async () => {
  // Regression: a silent run was reported as `timeout; no events` only after the full deadline.
  const start = performance.now();
  const stuck = await runProcess({
    ...options('for (let i = 0; i < 40; i++) console.log("   0.341 Loading mod shm-orbital-logistics 0.1.1 (settings.lua)"); setInterval(() => {}, 1000);'),
    noEventMs: 200,
  });
  assert.equal(stuck.reason, 'no-events');
  assert.ok(performance.now() - start < 2000);
  assert.ok(stuck.elapsedMs >= 200);
  assert.equal(stuck.firstActivityMs, undefined);
  assert.equal(stuck.logTail.length, 30);
  assert.ok(stuck.lineCount > 30);

  const reached = await runProcess({
    ...options('console.log(\'SHM_UI_TEST {"type":"started"}\'); setTimeout(() => console.log("complete"), 900); setInterval(() => {}, 1000);'),
    noEventMs: 500,
    onLine: (line, progress) => {
      if (line.includes('SHM_UI_TEST ')) progress.activity();
      return line === 'complete' ? 'complete' : undefined;
    },
  });
  assert.equal(reached.reason, 'complete');
  assert.ok(reached.firstActivityMs !== undefined && reached.firstActivityMs < 500);

  // At or above the deadline the bound adds nothing: the deadline stays the only stop.
  const bounded = await runProcess({ ...options('setInterval(() => {}, 1000);'), timeoutMs: 150, killGraceMs: 50, noEventMs: 150 });
  assert.equal(bounded.reason, 'timeout');
  assert.equal(bounded.firstActivityMs, undefined);
});

test('a run that goes silent after its first event stops by the stall bound and names the silence', async () => {
  // Regression: a simulation that died between two steps waited for the whole deadline.
  const start = performance.now();
  const stalled = await runProcess({
    ...options('console.log(\'SHM_UI_TEST {"type":"started"}\'); setInterval(() => {}, 1000);'),
    noEventMs: 2000, stallMs: 300,
    onLine: (line, progress) => { if (line.includes('SHM_UI_TEST ')) progress.activity(); return undefined; },
  });
  assert.equal(stalled.reason, 'stalled');
  assert.ok(performance.now() - start < 2000);
  assert.ok(stalled.firstActivityMs !== undefined && stalled.lastActivityMs === stalled.firstActivityMs);

  // Steady activity keeps the run alive far beyond any single stall window.
  const ticking = await runProcess({
    ...options('let count = 0; const timer = setInterval(() => { console.log(`SHM_UI_TEST ${++count}`); if (count === 8) { clearInterval(timer); console.log("complete"); } }, 100);'),
    noEventMs: 2000, stallMs: 300,
    onLine: (line, progress) => {
      if (line.includes('SHM_UI_TEST ')) progress.activity();
      return line === 'complete' ? 'complete' : undefined;
    },
  });
  assert.equal(ticking.reason, 'complete');
  assert.ok(ticking.lastActivityMs !== undefined && ticking.firstActivityMs !== undefined);
  assert.ok((ticking.lastActivityMs ?? 0) - (ticking.firstActivityMs ?? 0) >= 700);

  // Before the first event the no-event bound stays the only watchdog.
  const silent = await runProcess({ ...options('setInterval(() => {}, 1000);'), noEventMs: 200, stallMs: 50 });
  assert.equal(silent.reason, 'no-events');
  assert.equal(silent.lastActivityMs, undefined);
});

test('a timeout keeps the elapsed time, the line tail and the first protocol activity for a diagnosis', async () => {
  // Regression: a timeout carried neither the time nor the last protocol activity nor the journal tail.
  const script = `
    console.log("   0.000 Initializing Steam API.");
    console.log('   0.020 Error SteamContextInterface.cpp:60: Steam API could not be initialized.');
    console.log('  16.840 Script @__shm-ui-test-engine__/scenario-driver.lua:31: SHM_UI_TEST {"protocol":1,"run_id":"run-test","tick":0,"type":"started","scenario":"orbital"}');
    setTimeout(() => console.log("  99.506 Script @__shm-ui-test-engine__/scenario.lua:23: OL-PROBE age=168 G1"), 100);
    setInterval(() => {}, 1000);
  `;
  const result = await runProcess({
    ...options(script), timeoutMs: 300, killGraceMs: 50,
    onLine: (line, progress) => { if (line.includes('SHM_UI_TEST ')) progress.activity(); return undefined; },
  });
  assert.equal(result.reason, 'timeout');
  assert.ok(result.elapsedMs >= 300 && result.elapsedMs < 1500);
  assert.deepEqual(result.fatalLines, []);
  assert.ok(result.firstActivityMs !== undefined && result.firstActivityMs < 300);
  assert.equal(result.lineCount, 4);
  assert.deepEqual(result.logTail.map((line) => line.text), [
    '   0.000 Initializing Steam API.',
    '   0.020 Error SteamContextInterface.cpp:60: Steam API could not be initialized.',
    '  16.840 Script @__shm-ui-test-engine__/scenario-driver.lua:31: SHM_UI_TEST {"protocol":1,"run_id":"run-test","tick":0,"type":"started","scenario":"orbital"}',
    '  99.506 Script @__shm-ui-test-engine__/scenario.lua:23: OL-PROBE age=168 G1',
  ]);
  const times = result.logTail.map((line) => line.elapsedMs);
  assert.ok(times.every((time) => time <= result.elapsedMs));
  assert.ok(times[0] !== undefined && times[2] !== undefined && times[0] <= times[2]);
});
