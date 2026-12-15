import assert from 'node:assert/strict';
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { writeFileSync } from 'node:fs';
import { copyFile, cp, mkdir, open, stat, writeFile } from 'node:fs/promises';
import { basename, join, resolve } from 'node:path';
import { createInterface } from 'node:readline';

import { PNG } from 'pngjs';

import { RunJournal, completedCleanly, describeStop, noComplaints, stopDiagnosis } from '../../../../packages/ui-test-engine/src/journal.ts';
import { NO_EVENT_TIMEOUT_MS, STALL_TIMEOUT_MS } from '../../../../packages/ui-test-engine/src/options.ts';
import { runProcess, type LineProgress, type ProcessResult } from '../../../../packages/ui-test-engine/src/process.ts';
import type { Check } from '../../../../packages/ui-test-engine/src/protocol.ts';
import { blockingClock, captureWindow, hasWindowCapture, runSteps, saveGameSteps, stepFailureDetail, type Step, type StepFailure, type XdTools } from '../../../../packages/ui-test-engine/src/x-steps.ts';
import { copyLuaLibraries } from '../../../../tools/lib/lua-library.ts';

export type SaveKind = 'manual' | 'autosave' | 'upgrade';

const SAVE_FILES: Record<SaveKind, string> = {
  manual: 'orbital-manual.zip', autosave: '_autosave-orbital.zip', upgrade: '_autosave-upgrade.zip',
};

const FACTORIO_WINDOW = '^Factorio(: Space Age)? 2\\.1\\.';
/** Points of the 1280×720 game window at GUI scale 1: the Logistics tab of the hub window and its section list. */
const HUB_LOGISTICS_TAB = { x: 348, y: 300 };
const HUB_SECTION_LIST = { x: 410, y: 470 };
const HUB_PARKED_CURSOR = { x: 700, y: 20 };
const HUB_LIST_WHEEL_NOTCHES = 10;
const HUB_TAB_RENDER_MS = 300;
/** The name button of the first assignment row of the mod window of the 1280×720 game window at GUI scale 1. */
const ASSIGNMENT_NAME_BUTTON = { x: 370, y: 208 };
const UPGRADE_WRITER_SHA = 'b75c5f6fe7c1e3d06a407a9c96467b8a8388a1d7';

async function stageUpgradeWriter(output: string, mods: string): Promise<string> {
  const tree = join(output, 'upgrade-writer');
  await mkdir(tree);
  const archive = execFileSync('git', ['archive', UPGRADE_WRITER_SHA, 'mods/shm-orbital-logistics', 'packages/gui-engine'], {
    cwd: resolve(import.meta.dirname, '../../../..'), maxBuffer: 32 * 1024 * 1024,
  });
  execFileSync('tar', ['-xf', '-', '-C', tree], { input: archive });
  const writerMods = join(tree, 'mods');
  await copyLuaLibraries(tree, join(writerMods, 'shm-orbital-logistics'), ['gui-engine']);
  // Keep the synthetic named sections on their fixture hub until Factorio commits the queued autosave.
  const fixture = join('shm-orbital-logistics', 'tests', 'ui', 'save-fixture.lua');
  await copyFile(join(mods, fixture), join(writerMods, fixture));
  await cp(join(mods, 'shm-ui-test-engine'), join(writerMods, 'shm-ui-test-engine'), { recursive: true });
  await copyFile(join(mods, 'mod-list.json'), join(writerMods, 'mod-list.json'));
  return writerMods;
}

/** The writer is accepted only for a protocol `complete` with nothing left to report: a fatal journal line fails it even after the verdict. */
export function writerSucceeded(writer: ProcessResult, ready: boolean, bytes: number): boolean {
  return ready && completedCleanly(writer) && noComplaints(writer) && bytes > 0;
}

/** The reader ends by itself with exit code 0 after its marker and nothing left to report. */
export function readerSucceeded(reader: ProcessResult, verified: boolean): boolean {
  return verified && reader.reason === 'exit' && reader.code === 0 && noComplaints(reader);
}

/** A fixture marker is the protocol activity of this probe: it keeps the journal and cancels the no-event bound. */
function mark(journal: RunJournal, progress: LineProgress, label: string): void {
  journal.record({ label, elapsedMs: progress.elapsedMs });
  progress.activity();
}

/** Runs GUI input on a private X display, never on the user's active display. */
export async function withTestDisplay(output: string, run: (env: NodeJS.ProcessEnv) => Promise<void>): Promise<void> {
  if (process.platform !== 'linux') throw new Error('The native game window probe requires Linux/X11');
  execFileSync('xdotool', ['-v'], { stdio: 'ignore' });
  if (!hasWindowCapture()) throw new Error('Step verification needs ImageMagick `import` to capture the game window');
  const xvfb = !spawnSync('Xvfb', ['-help'], { stdio: 'ignore' }).error;
  if (!xvfb && !process.env['WAYLAND_DISPLAY']) throw new Error('Install Xvfb or run with Xwayland in a Wayland session');
  const log = await open(join(output, 'display.log'), 'wx');
  const display = spawn(xvfb ? 'Xvfb' : 'Xwayland', [
    '-displayfd', '1', '-noreset', '-nolisten', 'tcp',
    ...(xvfb ? ['-screen', '0', '1600x1000x24'] : ['-geometry', '1600x1000']),
  ], { stdio: ['ignore', 'pipe', log.fd] });
  const closed = once(display, 'close');
  assert(display.stdout, 'Expected the test X server to announce its display on stdout');
  const lines = createInterface({ input: display.stdout });
  const stop = (): void => { display.kill(); };
  process.once('exit', stop);
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
  try {
    const [number] = await Promise.race([
      once(lines, 'line', { signal: AbortSignal.timeout(10_000) }),
      closed.then(() => { throw new Error('Test X server exited before announcing its display; see display.log'); }),
    ]);
    if (typeof number !== 'string' || !/^\d+$/.test(number)) throw new Error('Invalid test X display');
    const env: NodeJS.ProcessEnv = { ...process.env, DISPLAY: `:${number}`, SDL_VIDEO_DRIVER: 'x11', SDL_VIDEODRIVER: 'x11' };
    delete env['WAYLAND_DISPLAY'];
    await run(env);
  } finally {
    lines.close();
    stop();
    process.removeListener('exit', stop);
    process.removeListener('SIGINT', stop);
    process.removeListener('SIGTERM', stop);
    try { await closed; } finally { await log.close(); }
  }
}

interface MissedStep {
  readonly failure: StepFailure;
  /** File name of the last frame captured during the failed step; undefined when the capture itself failed. */
  readonly frame: string | undefined;
}

/** Every xdotool step of the Save game menu is confirmed by its effect; a miss ends the sequence with its name, cause and the frame if one was captured. */
function saveFromMenu(env: NodeJS.ProcessEnv, output: string, journal: RunJournal, progress: LineProgress): MissedStep | undefined {
  const xdo = (...args: string[]) => execFileSync('xdotool', args, { env, encoding: 'utf8', timeout: 5000 }).trim();
  const window = xdo('search', '--sync', '--onlyvisible', '--name', FACTORIO_WINDOW);
  if (!/^\d+$/.test(window)) throw new Error('Expected exactly one Factorio window on the test display');
  let latest: PNG | undefined;
  const tools: XdTools = { xdo, frame: () => (latest = captureWindow(window, env))};
  const startedAt = performance.now() - progress.elapsedMs;
  const steps = saveGameSteps(tools, window, 'orbital-manual').map((step): Step => ({
    ...step,
    act: () => {
      latest = undefined;
      step.act();
    },
    verify: () => {
      const shown = step.verify();
      if (shown) {
        journal.record({ label: `xdotool ${step.name}`, elapsedMs: performance.now() - startedAt, step: step.name, input: true });
        progress.activity();
      }
      return shown;
    },
  }));
  const failure = runSteps(steps, blockingClock());
  if (failure === undefined) return undefined;
  if (latest === undefined) return { failure, frame: undefined };
  const frame = `manual-write-step-${failure.step}.png`;
  writeFileSync(join(output, frame), PNG.sync.write(latest));
  return { failure, frame };
}

/** The hub window of the writer on the test display: Logistics tab, section list scrolled to its last sections; the file name, or undefined. */
function captureHubWindow(env: NodeJS.ProcessEnv, output: string, kind: SaveKind): string | undefined {
  const clock = blockingClock();
  const xdo = (...args: string[]): string => execFileSync('xdotool', args, { env, encoding: 'utf8', timeout: 5000 }).trim();
  try {
    const window = xdo('search', '--sync', '--onlyvisible', '--name', FACTORIO_WINDOW);
    if (!/^\d+$/.test(window)) return undefined;
    xdo('windowfocus', '--sync', window);
    xdo('mousemove', '--window', window, String(HUB_LOGISTICS_TAB.x), String(HUB_LOGISTICS_TAB.y), 'click', '1');
    clock.sleep(HUB_TAB_RENDER_MS);
    xdo('mousemove', '--window', window, String(HUB_SECTION_LIST.x), String(HUB_SECTION_LIST.y),
      'click', '--repeat', String(HUB_LIST_WHEEL_NOTCHES), '5');
    xdo('mousemove', '--window', window, String(HUB_PARKED_CURSOR.x), String(HUB_PARKED_CURSOR.y));
    clock.sleep(HUB_TAB_RENDER_MS);
    const file = `hub-${kind}-window.png`;
    writeFileSync(join(output, file), PNG.sync.write(captureWindow(window, env)));
    return file;
  } catch {
    return undefined;
  }
}

/** Parks the cursor of the test display on the name button of the first assignment row, so that the game shows and saves its tooltip. */
function pointAtAssignment(env: NodeJS.ProcessEnv): boolean {
  const xdo = (...args: string[]): string => execFileSync('xdotool', args, { env, encoding: 'utf8', timeout: 5000 }).trim();
  try {
    const window = xdo('search', '--sync', '--onlyvisible', '--name', FACTORIO_WINDOW);
    if (!/^\d+$/.test(window)) return false;
    xdo('windowfocus', '--sync', window);
    xdo('mousemove', '--window', window, String(ASSIGNMENT_NAME_BUTTON.x), String(ASSIGNMENT_NAME_BUTTON.y));
    return true;
  } catch {
    return false;
  }
}

export async function runSaveLoad(binary: string, output: string, timeoutMs: number, negative: boolean, version: string, only?: SaveKind): Promise<number> {
  const runId = basename(output);
  const mods = join(output, 'mods');
  const args = ['--config', join(output, 'config.ini'), '--mod-directory', mods];
  const checks: Check[] = [];
  const kinds: readonly SaveKind[] = only ? [only] : ['manual', 'autosave', 'upgrade'];
  const hubWindows: Partial<Record<SaveKind, string>> = {};
  await copyFile(join(import.meta.dirname, 'request-minimum.lua'), join(mods, 'shm-ui-test-engine', 'request-minimum.lua'));

  async function roundTrip(kind: SaveKind, env: NodeJS.ProcessEnv): Promise<void> {
    const scenario = join(mods, 'shm-ui-test-engine', 'scenarios', kind);
    await mkdir(scenario, { recursive: true });
    await writeFile(join(scenario, 'control.lua'), '');
    const writerMods = kind === 'upgrade' ? await stageUpgradeWriter(output, mods) : mods;
    const marker = `ORBITAL_SAVE ${runId} ${kind}`;
    const filename = SAVE_FILES[kind];
    const archive = join(output, 'saves', filename);
    let ready = false;
    let missed: MissedStep | undefined;
    const journal = new RunJournal();
    const writer = await runProcess({
      binary, cwd: output, env, timeoutMs, noEventMs: NO_EVENT_TIMEOUT_MS, stallMs: STALL_TIMEOUT_MS,
      args: ['--config', join(output, 'config.ini'), '--mod-directory', writerMods,
        '--disable-audio', '--window-size', '1280x720', '--load-scenario', `shm-ui-test-engine/${kind}`],
      onLine(line, progress) {
        if (line.endsWith(`${marker} hub window shown`)) {
          const file = captureHubWindow(env, output, kind);
          if (file !== undefined) hubWindows[kind] = file;
          console.log(`Hub window of the ${kind} writer on the test display: ${file ?? 'not captured'}`);
        }
        if (line.endsWith(`${marker} tooltip shown`)) {
          console.log(`Cursor of the ${kind} writer parked on its first assignment row: ${pointAtAssignment(env)}`);
        }
        if (line.endsWith(`${marker} ready`)) {
          if (ready) throw new Error('Fixture was seeded twice');
          ready = true;
          mark(journal, progress, 'ready');
          if (kind === 'manual') missed = saveFromMenu(env, output, journal, progress);
        }
        if (missed !== undefined) return 'native-error';
        if (ready && line.endsWith('Saving finished')) {
          mark(journal, progress, 'saving finished');
          return 'complete';
        }
        return undefined;
      },
    });
    await writeFile(join(output, `${kind}-write.log`), writer.log);
    if (writer.reason === 'interrupted') throw new Error(`Interrupted while writing ${filename}`);
    const file = await stat(archive).catch(() => undefined);
    const bytes = file?.isFile() === true ? file.size : 0;
    if (missed !== undefined) {
      checks.push({ name: `${kind}: xdotool step "${missed.failure.step}"`, passed: false,
        detail: stepFailureDetail(missed.failure, missed.frame) });
    }
    const written = writerSucceeded(writer, ready, bytes);
    checks.push({ name: `${kind}: configured editor and wrote ${filename}`, passed: written,
      detail: written ? `complete; ${bytes} bytes; ${kind}-write.log`
        : describeStop(stopDiagnosis(writer, journal), [`${bytes} bytes`, ...writer.diagnostics, `${kind}-write.log`]) });
    if (!written) return;

    let verified = false;
    const loadJournal = new RunJournal();
    const reader = await runProcess({
      binary, cwd: output, timeoutMs, noEventMs: NO_EVENT_TIMEOUT_MS, stallMs: STALL_TIMEOUT_MS,
      args: [...args, '--test-save', archive, '--test-arg', kind],
      onLine(line, progress) {
        if (line.includes(marker)) mark(loadJournal, progress, line.slice(line.indexOf(marker)));
        if (line.endsWith(`${marker} verified`)) verified = true;
        return undefined;
      },
    });
    await writeFile(join(output, `${kind}-load.log`), reader.log);
    if (reader.reason === 'interrupted') throw new Error(`Interrupted while loading ${filename}`);
    const passed = readerSucceeded(reader, verified);
    // The game names a raised handler on the next line after the fatal one.
    const failure = reader.log.match(/Error while running event[^\n]*\n([^\n]+)/)?.[1];
    checks.push({ name: `${kind}: cold-loaded registry, hub filters and editor; the block of a group deleted after the load`, passed,
      detail: passed ? `exit (code 0); ${kind}-load.log`
        : describeStop(stopDiagnosis(reader, loadJournal),
          [failure, ...reader.diagnostics, `${kind}-load.log`].filter((fact): fact is string => fact !== undefined)) });
  }

  try {
    await withTestDisplay(output, async (env) => {
      for (const kind of kinds) await roundTrip(kind, env);
    });
  } catch (error) {
    checks.push({ name: 'save-load fixture', passed: false, detail: String(error) });
  }
  const passed = checks.length === 2 * kinds.length && checks.every((check) => check.passed);
  await writeFile(join(output, 'report.json'), JSON.stringify({
    schema: 1, runId, scenario: 'orbital-assignment-save-load', suite: 'save-load', owner: 'ui-test-engine',
    context: 'ordinary-world-control', version, kinds, ...(kinds.includes('upgrade') ? { upgradeWriterRevision: UPGRADE_WRITER_SHA } : {}),
    negative, passed, checks,
    ...(Object.keys(hubWindows).length === 0 ? {} : { hubWindows }),
  }, null, 2) + '\n');
  for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
  return passed ? 0 : 1;
}
