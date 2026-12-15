/**
 * Ordinary-map probes: node mods/shm-orbital-logistics/tests/ui/grip-preview.mts [--release [--negative]]
 * Exit 0 means the controls worked at both scales. Capability results, including a lost
 * release, are in report.json; during-1.png and during-2.png precede the same mouse-up.
 * With --release, native pointer hits, both during PNGs and a single write on release are required.
 * Its negative control suppresses only the staged visual swap and must exit 1.
 */
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { copyFile, cp, mkdir, mkdtemp, writeFile } from 'node:fs/promises';
import { basename, join, resolve } from 'node:path';

import { PNG } from 'pngjs';

import { completedCleanly, noComplaints } from '../../../../packages/ui-test-engine/src/journal.ts';
import { BUILTINS, type Point } from '../../../../packages/ui-test-engine/src/profiles.ts';
import { runProcess } from '../../../../packages/ui-test-engine/src/process.ts';
import { runConfigIniText } from '../../../../packages/ui-test-engine/src/run-config.ts';
import { blockingClock, captureWindow, runSteps } from '../../../../packages/ui-test-engine/src/x-steps.ts';
import { findGameBinary, gameReadData } from '../../../../tools/lib/game-install.ts';
import { STEAM_APP_ID } from '../../../../tools/lib/ingame-config.ts';
import { withTestDisplay } from './save-load.mts';
import { driveRelease, prepareRelease } from './grip-preview-release.mts';
import { near, offset, titlePixels } from './grip-preview-visual.mts';

const MOD = 'shm-grip-preview-probe';
const PARENT = resolve(import.meta.dirname, '../../../../.work/ol-grip-preview');
const MODE_KEYS = {native: 'F6', button: 'F7', fixed: 'F8'} as const;

interface Sample {
  sequence: number; event_serial: number; tick: number; case_number: number; mode: string; scale: number;
  frame_id: number; frame: Point; modal: Point; home: Point; row_height: number;
  order: string; layout: string; writes: number; armed: boolean; pressed: boolean; ended: string;
  location_events: number; layout_reads: number; empty_hand: boolean; scrolled_fixture: boolean; tick_handler: boolean;
}

function record(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object';
}

function point(value: unknown): value is Point {
  return record(value) && typeof value['x'] === 'number' && typeof value['y'] === 'number';
}

function isSample(value: unknown): value is Sample {
  return record(value) && ['frame', 'modal', 'home'].every(key => point(value[key]))
    && ['sequence','event_serial','tick','case_number','scale','frame_id','row_height','writes','location_events','layout_reads']
      .every(key => typeof value[key] === 'number')
    && ['order','layout','ended','mode'].every(key => typeof value[key] === 'string')
    && ['armed','pressed','empty_hand','scrolled_fixture','tick_handler'].every(key => typeof value[key] === 'boolean');
}

function drive(output: string, runtime: string, env: NodeJS.ProcessEnv, scale: number) {
  const xdo = (...args: string[]) => execFileSync('xdotool', args, {env, encoding: 'utf8', timeout: 8000}).trim();
  const window = xdo('search', '--sync', '--onlyvisible', '--name', '^Factorio(: Space Age)? 2\\.1\\.25');
  assert.match(window, /^\d+$/);
  xdo('windowfocus', '--sync', window);
  assert.equal(xdo('getwindowfocus'), window);
  const clock = blockingClock();
  const file = join(runtime, 'script-output/grip-preview/sample.json');
  const eventFile = join(runtime, 'script-output/grip-preview/events.jsonl');
  function eventsAfter(start: Sample, end?: Sample) {
    return readFileSync(eventFile, 'utf8').trimEnd().split('\n').flatMap(line => {
      const e: unknown = JSON.parse(line);
      assert(record(e) && typeof e['serial'] === 'number' && typeof e['event'] === 'string' && point(e['frame']));
      if (e['serial'] <= start.event_serial || e['case_number'] !== start.case_number || (end && e['serial'] > end.event_serial)) return [];
      return [{event: e['event'], element: e['element'], tick: e['tick'], position: e['frame']}];
    });
  }
  let sequence = 0;
  let lastCase = 0;
  let held = false;
  const trace: {phase: string; held: boolean; lua: Sample}[] = [];

  function sample(phase: string, minTick = 0, afterCase = 0): Sample {
    let found: Sample | undefined;
    let lastKey = -Infinity;
    const failure = runSteps([{name: phase, expect: `new Lua observation at tick >= ${minTick}`, act() {}, verify() {
      if (existsSync(file)) {
        const value: unknown = JSON.parse(readFileSync(file, 'utf8'));
        if (isSample(value) && value.sequence > sequence && value.tick >= minTick && value.case_number > afterCase) {
          found = value;
          return true;
        }
      }
      if (clock.now() - lastKey > 350) { xdo('key', 'F9'); lastKey = clock.now(); }
      return false;
    }}], clock, 15_000);
    assert(!failure && found, failure?.detail ?? phase);
    sequence = found.sequence;
    trace.push({phase, held, lua: found});
    writeFileSync(join(output, 'trace.json'), JSON.stringify(trace, null, 2) + '\n');
    return found;
  }

  const move = (p: Point) => xdo('mousemove', '--window', window, String(p.x), String(p.y));
  function configure(mode: keyof typeof MODE_KEYS) {
    for (let attempt = 0; attempt < 3; attempt++) {
      xdo('key', MODE_KEYS[mode]);
      const configured = sample(`configure-${mode}`, 0, lastCase);
      assert.equal(configured.mode, mode);
      lastCase = configured.case_number;
      const settled = sample(`${mode}-settled`, configured.tick + 15);
      if (settled.scale !== scale || settled.scrolled_fixture !== (scale > 1)) continue;
      const image = captureWindow(window, env);
      try {
        const {A, B, modal} = titlePixels(image, settled);
        if (Math.abs((A.y - modal.y) / scale - 38) < 6
          && Math.abs((B.y - A.y) / scale - settled.row_height) < 8) return settled;
      } catch {
        // On startup the default scale can change before the newly visible spacer is scrolled out.
      }
      writeFileSync(join(output, 'setup-misaligned.png'), PNG.sync.write(image));
    }
    throw new Error(`Could not align three rows at GUI scale ${scale} in ${mode} mode`);
  }
  function down(p: Point) { move(p); xdo('mousedown', '1'); held = true; }
  function up(back?: Point) {
    if (back) xdo('mouseup', '1', 'mousemove', '--window', window, String(back.x), String(back.y));
    else xdo('mouseup', '1');
    held = false;
  }
  function shot(name: string, s: Sample) {
    const image = captureWindow(window, env);
    writeFileSync(join(output, `${name}.png`), PNG.sync.write(image));
    return titlePixels(image, s);
  }
  function dragOther(mode: keyof typeof MODE_KEYS, kind: 'outside' | 'outside-pause' | 'still' | 'valid') {
    const s = configure(mode);
    const pixels = titlePixels(captureWindow(window, env), s);
    const src = offset(pixels.B, -24, 6, scale);
    const target = offset(pixels.A, 18, 6, scale);
    down(src);
    const press = sample(`${mode}-${kind}-press`);
    assert(press.pressed, `Missed ${mode} grip`);
    if (kind !== 'still') move(kind.startsWith('outside') ? offset(s.modal, 500, 140, scale) : target);
    const beforeUp = sample(`${mode}-${kind}-held`, press.tick + 15);
    up(kind === 'outside' ? target : undefined);
    const released = sample(`${mode}-${kind}-after`, beforeUp.tick + 15);
    const idle = sample(`${mode}-${kind}-idle`, released.tick + 60);
    if (kind === 'outside-pause') {
      move(target);
      const returned = sample(`${mode}-${kind}-return`, idle.tick + 15);
      assert.equal(returned.writes, idle.writes, 'Delayed write after returning without a press');
    }
    return {during: beforeUp, after: released, idle, atRelease: eventsAfter(beforeUp, released)};
  }
  try {
    const setup = configure('native');
    const before = sample('before', setup.tick + 60);
    const base = shot('before', before);
    const from = offset(base.B, -24, 6, scale);
    down(from);
    const press = sample('press');
    assert(press.pressed, 'The native grip did not receive mouse-down');
    function stopAt(name: string, dx: number, dy: number, previous: Sample, pause: number) {
      move(offset(from, dx, dy, scale));
      const expectedFrame = offset(before.frame, dx, dy, scale);
      // No keys between the pointer movement and this read of the game's event journal.
      const passive = runSteps([{name, expect: 'unsolicited frame location', act() {}, verify() {
        return eventsAfter(previous).some(e => e.event === 'location' && e.element === 'probe_floating_B' && near(e.position, expectedFrame, 3));
      }}], clock, 2000);
      const enter = sample(`${name}-arrive`);
      const settled = sample(name, enter.tick + pause);
      const pixels = shot(name, settled);
      const bracket = sample(`${name}-after-png`, settled.tick + 1);
      assert(held && bracket.tick > settled.tick && settled.tick >= enter.tick + pause);
      return {settled, bracket, pauseTicks: bracket.tick - enter.tick, passiveEvent: !passive,
        pixels, expectedB: offset(base.B, dx, dy, scale)};
    }
    const first = stopAt('during-1', 65, -30, press, 20);
    const second = stopAt('during-2', 95, -before.row_height, first.bracket, 75);
    up();
    const after = sample('after', second.bracket.tick + 20);
    const afterPixels = shot('after', after);
    const idle = sample('after-idle', after.tick + 60);
    const outside = dragOther('native', 'outside');
    const outsidePause = dragOther('native', 'outside-pause');
    const still = dragOther('native', 'still');
    const fixed = dragOther('fixed', 'valid');
    const control = dragOther('button', 'valid');
    const controlOutside = dragOther('button', 'outside');
    const sameIdle = (a: Sample, b: Sample) => !b.tick_handler && a.writes === b.writes && a.layout_reads === b.layout_reads;
    const observations = [first.settled, second.settled];
    const expectedEnd = offset(before.frame, 95, -before.row_height, scale);
    const controls = {
      sourceReceivedSingleHold: observations.every(s => s.pressed && s.frame_id === before.frame_id)
        && eventsAfter(before, after).filter(e => e.event === 'press' && e.element === 'native_grip').length === 1,
      ticksAdvancedAtBothStops: first.pauseTicks >= 20 && second.pauseTicks >= 75,
      modalStationary: [first, second].every(s => near(s.pixels.modal, base.modal) && near(s.settled.modal, before.modal)),
      handUnchanged: trace.every(s => s.lua.empty_hand),
      finalPositionMatchesPhysicalDrag: near(after.frame, expectedEnd, 3) && near(afterPixels.B, second.expectedB, 3),
      engineReportedFinalPosition: eventsAfter(press, after).some(e => e.event === 'location' && e.element === 'probe_floating_B' && near(e.position, expectedEnd, 3)),
      originalButtonValid: control.during.writes === 0 && control.after.ended === 'drop-A' && control.idle.writes === 1,
      originalButtonOutside: controlOutside.after.ended === 'cancel' && controlOutside.idle.writes === 0,
      fixedTargetStayedInPlace: fixed.during.layout === 'ABC' && !near(fixed.during.frame, fixed.during.home),
    };
    const effects = {
      floatingCardTracksMouse: [first, second].every(s => near(s.pixels.B, s.expectedB, 3)),
      intermediateFrameLocations: observations.map(s => s.frame),
      intermediateLocationEvents: observations.map(s => s.location_events - before.location_events),
      locationBeforeAnyDiagnosticKey: [first.passiveEvent, second.passiveEvent],
      neighborYieldedDuringHold: second.settled.layout === 'BAC' && near(second.pixels.A, offset(base.A, 0, before.row_height, scale), 3),
      sharedOrderStableWhileHeld: observations.every(s => s.order === 'ABC' && s.writes === 0),
      normalDropExactlyOnce: after.order === 'BAC' && after.writes === 1 && idle.writes === 1 && !idle.armed,
      normalDropWithFixedTarget: fixed.idle.writes === 1 && fixed.after.ended === 'drop-A',
      outsideReturnDidNotWrite: outside.idle.order === 'ABC' && outside.idle.writes === 0,
      outsideCancelRecognizedOnRelease: outside.during.armed && outside.after.ended === 'cancel' && !outside.after.armed,
      stationaryReleaseRecognized: still.during.armed && !still.after.armed,
      idleWorkAbsent: sameIdle(setup, before) && sameIdle(after, idle) && sameIdle(outside.after, outside.idle),
    };
    const fourPoints = [before, first.settled, second.settled, after].map((s, i) => ({
      phase: ['before','during-1','during-2','after'][i], tick: s.tick, frame: s.frame, frameId: s.frame_id,
      locationEvents: s.location_events - before.location_events, layout: s.layout, shared: s.order, writes: s.writes,
    }));
    return {scale, controls, effects, fourPoints, heldPauseTicks: [first.pauseTicks, second.pauseTicks],
      events: {press: eventsAfter(before, press), stationaryReleaseOverList: eventsAfter(second.bracket, idle),
        releaseOverFixedTarget: fixed.atRelease,
        outsideWithImmediateReturn: outside.atRelease, outsideWithoutMotion: outsidePause.atRelease, clickWithoutMotion: still.atRelease,
        buttonControlDrop: control.atRelease, buttonControlCancel: controlOutside.atRelease},
      pixels: {before: base, during1: first.pixels, during2: second.pixels, after: afterPixels}};
  } finally { if (held) up(); }
}

async function runScale(root: string, binary: string, scale: number) {
  const output = join(root, String(scale * 100)), runtime = join(output, 'runtime');
  const mods = join(runtime, 'mods'), fixture = join(mods, MOD), host = join(fixture, 'scenarios/host');
  await mkdir(host, {recursive: true});
  await cp(join(import.meta.dirname, 'grip-preview'), fixture, {recursive: true});
  const config = join(runtime, 'config.ini');
  await Promise.all([
    writeFile(join(host, 'control.lua'), ''),
    writeFile(join(fixture, 'info.json'), JSON.stringify({name: MOD, title: 'Drag preview probe', version: '0.1.0', author: 'Fixture', factorio_version: '2.1', dependencies: ['base'] })),
    writeFile(join(mods, 'mod-list.json'), JSON.stringify({mods: ['base', MOD, ...BUILTINS].map(name => ({name, enabled: name === 'base' || name === MOD}))})),
    writeFile(join(runtime, 'steam_appid.txt'), `${STEAM_APP_ID}\n`),
    writeFile(config, runConfigIniText(gameReadData(binary), runtime, scale) + '\n[graphics]\nv-sync=false\n'),
  ]);
  if (releaseOnly) await prepareRelease(fixture, host, negative);
  let report: ReturnType<typeof drive | typeof driveRelease> | undefined;
  await withTestDisplay(runtime, async env => {
    const result = await runProcess({binary, cwd: runtime, env, timeoutMs: 180_000, noEventMs: 90_000,
      args: ['--config', config, '--mod-directory', mods, '--disable-audio', '--window-size', '1280x720', '--load-scenario', `${MOD}/host`],
      onLine(line, progress) {
        if (!line.endsWith('GRIP_PREVIEW ready')) return;
        progress.activity();
        report = (releaseOnly ? driveRelease : drive)(output, runtime, env, scale);
        return 'complete';
      }});
    await writeFile(join(runtime, 'process.log'), result.log);
    const events = join(runtime, `script-output/grip-preview/${releaseOnly ? 'release-events' : 'events'}.jsonl`);
    if (existsSync(events)) await copyFile(events, join(output, 'events.jsonl'));
    assert(completedCleanly(result) && noComplaints(result), `${result.reason}: ${result.diagnostics.join('; ')} (see runtime/process.log)`);
  });
  assert(report, 'Missing native observations');
  return report;
}

const binary = findGameBinary();
const version = execFileSync(binary, ['--version'], {encoding: 'utf8'}).split('\n')[0];
assert.match(version ?? '', /^Version: 2\.1\.25 /);
const releaseOnly = process.argv[2] === '--release';
const negative = releaseOnly && process.argv[3] === '--negative';
assert(process.argv.length === (negative ? 4 : releaseOnly ? 3 : 2), 'Usage: node mods/shm-orbital-logistics/tests/ui/grip-preview.mts [--release [--negative]]');
await mkdir(PARENT, {recursive: true});
const output = await mkdtemp(join(PARENT, negative ? 'negative-' : releaseOnly ? 'release-' : 'run-'));
console.log(`Artifacts: ${output}`);
const results = [];
for (const scale of [1, 1.5]) {
  const report = await runScale(output, binary, scale);
  results.push(report);
  await writeFile(join(output, 'report.json'), JSON.stringify({runId: basename(output), version, negative, results}, null, 2) + '\n');
  console.log(`${scale * 100}%: ${'winner' in report.effects ? `release=${report.effects.winner}` : JSON.stringify(report.effects)}`);
  const failed = Object.entries(report.controls).filter(([,passed]) => !passed).map(([name]) => name);
  if (failed.length) { console.error(`${scale * 100}% failed: ${failed.join(', ')}`); process.exitCode = 1; }
}
