import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { stat, writeFile } from 'node:fs/promises';
import { basename, join } from 'node:path';

import { PNG } from 'pngjs';

import { RunJournal, completedCleanly, describeStop, noComplaints, stopDiagnosis } from '../../../../packages/ui-test-engine/src/journal.ts';
import { NO_EVENT_TIMEOUT_MS, STALL_TIMEOUT_MS } from '../../../../packages/ui-test-engine/src/options.ts';
import { runProcess, type LineProgress } from '../../../../packages/ui-test-engine/src/process.ts';
import type { Check } from '../../../../packages/ui-test-engine/src/protocol.ts';
import { blockingClock, captureWindow, runSteps } from '../../../../packages/ui-test-engine/src/x-steps.ts';
import { readerSucceeded, withTestDisplay, writerSucceeded } from './save-load.mts';

// The count column of the English 1280×720 hub picker at scale 1, read independently of Lua.
const DIGITS = [
  ['.####.', '#...##', '#....#', '#....#', '#....#', '#....#', '#....#', '#...##', '.###..'],
  ['..##..', '.###..', '...#..', '...#..', '...#..', '...#..', '...#..', '...#..', '...#..'],
  ['#####.', '....#.', '....#.', '....#.', '...##.', '..##..', '.##...', '.#....', '######'],
];
const COUNT_ROWS = [584, 612, 640, 668] as const;

function counts(frame: PNG): string {
  if (frame.width !== 1280 || frame.height !== 720) throw new Error('Expected the 1280×720 hub window');
  return COUNT_ROWS.map((top) => {
    // The column is right-aligned: the last glyph of e.g. 12 must not pass as 2.
    for (let y = top; y < top + 9; y++) {
      for (let x = 565; x < 580; x++) {
        if (frame.data.readUInt8(4 * (y * frame.width + x)) > 145) return '?';
      }
    }
    const digit = DIGITS.findIndex((glyph) => glyph.every((row, y) => {
      for (let x = 0; x < row.length; x++) {
        const red = frame.data.readUInt8(4 * ((top + y) * frame.width + 580 + x));
        if ((red > 145) !== (row[x] === '#')) return false;
      }
      return true;
    }));
    return digit < 0 ? '?' : digit;
  }).join('/');
}

function hubWindow(env: NodeJS.ProcessEnv, output: string, prefix = '') {
  const xdo = (...args: string[]): string => execFileSync('xdotool', args, { env, encoding: 'utf8', timeout: 5000 }).trim();
  const window = xdo('search', '--sync', '--onlyvisible', '--name', '^Factorio(: Space Age)? 2\\.1\\.');
  if (!/^\d+$/.test(window)) throw new Error('Expected one Factorio window on the test display');
  xdo('windowfocus', '--sync', window);
  if (xdo('getwindowfocus') !== window) throw new Error('The game window did not receive focus');
  const click = (x: number, y: number): void => { xdo('mousemove', '--window', window, String(x), String(y), 'click', '1'); };
  const park = (): void => { xdo('mousemove', '--window', window, '700', '20'); };
  const step = (name: string, expect: string, act: () => void, seen: (frame: PNG) => boolean): PNG => {
    let frame: PNG | undefined;
    const verify = (): boolean => {
      frame = captureWindow(window, env);
      return seen(frame);
    };
    const stepName = `${prefix}${name}`;
    const failure = runSteps([{ name: stepName, expect, act, verify }], blockingClock());
    if (frame && (!prefix || failure || name === 'groups')) writeFileSync(join(output, `${stepName}.png`), PNG.sync.write(frame));
    if (failure || !frame) throw new Error(`${stepName}: ${failure?.detail ?? 'no frame'}${frame ? `; ${stepName}.png` : ''}`);
    return frame;
  };
  const groups = (expect: string, seen: (frame: PNG) => boolean): PNG => {
    step('logistics', 'the trash button of the first hub section', () => click(348, 300), (frame) => {
      const offset = (453 * frame.width + 594) * 4;
      return frame.data.readUInt8(offset) > 225 && frame.data.readUInt8(offset + 1) < 120;
    });
    return step('groups', expect, () => { click(323, 460); park(); }, seen);
  };
  return { window, xdo, click, park, step, groups };
}

function probeWindow(env: NodeJS.ProcessEnv, output: string): Check {
  const { window, xdo, click, park, step, groups } = hubWindow(env, output);
  const observed = counts(groups('four legible vanilla group counters', (frame) => !counts(frame).includes('?')));
  const check = { name: 'Vanilla use counts: empty / holder only / hub only / hub and holder',
    passed: observed === '0/1/1/2', detail: `${observed} (expected 0/1/1/2); groups.png` };
  if (!check.passed) return check;

  step('deleted', 'the holder-only row disappears and the two following counts move up', () => { click(612, 616); park(); },
    (frame) => counts(frame) === '0/1/2/?');
  step('renamed', 'the picker closes after applying the name to the whole group', () => {
    click(413, 527);
    xdo('key', 'ctrl+a');
    xdo('type', 'E Renamed');
    xdo('mousemove', '--window', window, '608', '527', 'keydown', 'Control_L', 'click', '1', 'keyup', 'Control_L');
    park();
  }, (frame) => counts(frame) === '?/?/?/?');
  return check;
}

const ASSIGNMENT_STAGES = {
  write: [{ name: 'baseline', count: 0 }, { name: 'active', count: 1 }, { name: 'both', count: 2 }],
  load: [{ name: 'loaded', count: 2 }, { name: 'disabled', count: 1 }, { name: 'unlinked', count: 0 }],
} as const;
type AssignmentStage = (typeof ASSIGNMENT_STAGES)[keyof typeof ASSIGNMENT_STAGES][number];

/** Vertical ink masks of a group name, without the count column or trailing blank columns. */
function rowLabel(frame: PNG, digitTop: number): number[] {
  const columns: number[] = [];
  let end = 0;
  for (let x = 337; x < 520; x++) {
    let ink = 0;
    for (let y = digitTop - 3; y <= digitTop + 12; y++) {
      ink = ink * 2 + (frame.data.readUInt8(4 * (y * frame.width + x)) > 145 ? 1 : 0);
    }
    columns.push(ink);
    if (ink) end = columns.length;
  }
  return columns.slice(0, end);
}

function hubVisible(frame: PNG): boolean {
  if (frame.width !== 1280 || frame.height !== 720) return false;
  const title = 4 * (15 * frame.width + 211);
  const removePlatform = 4 * (49 * frame.width + 1040);
  return frame.data.readUInt8(title) > 230 && frame.data.readUInt8(title + 1) > 200
    && frame.data.readUInt8(removePlatform) > 225 && frame.data.readUInt8(removePlatform + 1) < 120;
}

function pickerVisible(frame: PNG): boolean {
  if (!hubVisible(frame)) return false;
  const nameField = 4 * (524 * frame.width + 490);
  const confirm = 4 * (518 * frame.width + 601);
  return frame.data.readUInt8(nameField) > 225 && frame.data.readUInt8(nameField + 1) > 200
    && frame.data.readUInt8(confirm) < 120 && frame.data.readUInt8(confirm + 1) > 150 && frame.data.readUInt8(confirm + 2) < 120;
}

function checkAssignmentPicker(picker: PNG, stage: AssignmentStage): Check {
  const observed = counts(picker);
  // Of the four fixture names only SOME_DEL is the full prefix of another, SOME_DEL control.
  const name = rowLabel(picker, COUNT_ROWS[2]), control = rowLabel(picker, COUNT_ROWS[3]);
  const named = name.length > 0 && name.length < control.length && name.every((column, i) => column === control[i]);
  const expected = `0/2/${stage.count}/1`;
  return { name: `${stage.name}: vanilla hub use count for SOME_DEL is ${stage.count}`,
    passed: named && observed === expected,
    detail: `A Empty/D Shared/SOME_DEL/SOME_DEL control: ${observed} (expected ${expected}); `
      + `SOME_DEL row identified=${named}; ${stage.name}-groups.png` };
}

function readAssignmentWindow(env: NodeJS.ProcessEnv, output: string, stage: AssignmentStage, checks: Check[]): void {
  const view = hubWindow(env, output, `${stage.name}-`);
  view.step('hub', 'the vanilla space platform hub title and delete-platform button', () => {}, hubVisible);
  const picker = view.groups('the name field and confirmation button of the vanilla group picker', pickerVisible);
  checks.push(checkAssignmentPicker(picker, stage));
  view.step('close-picker', 'the group picker closes over the same hub', () => { view.click(615, 489); view.park(); },
    (frame) => hubVisible(frame) && !pickerVisible(frame));
  // The actual on_gui_closed for this hub acknowledges the frame and advances the fixture.
  view.click(1058, 19);
}

export async function runAssignmentHolder(binary: string, output: string, timeoutMs: number, negative: boolean, version: string): Promise<number> {
  const runId = basename(output);
  const marker = `ASSIGNMENT_HOLDER ${runId} `;
  const archive = join(output, 'saves', '_autosave-assignment-holder.zip');
  const args = ['--config', join(output, 'config.ini'), '--mod-directory', join(output, 'mods'), '--disable-audio', '--window-size', '1280x720'];
  const checks: Check[] = [];

  async function runPhase(side: keyof typeof ASSIGNMENT_STAGES, env: NodeJS.ProcessEnv): Promise<boolean> {
    const stages = ASSIGNMENT_STAGES[side];
    const journal = new RunJournal();
    let index = 0, coldRead = false, terminal = false;
    let open: AssignmentStage | undefined;
    const result = await runProcess({
      binary, cwd: output, env, timeoutMs, noEventMs: NO_EVENT_TIMEOUT_MS, stallMs: STALL_TIMEOUT_MS,
      args: [...args, ...(side === 'write' ? ['--load-scenario', 'shm-ui-test-engine/host'] : ['--load-game', archive])],
      onLine(line, progress) {
        const at = line.indexOf(marker);
        if (at < 0) return side === 'write' && terminal && line.endsWith('Saving finished') ? 'complete' : undefined;
        const label = line.slice(at + marker.length);
        journal.record({ label, elapsedMs: progress.elapsedMs });
        progress.activity();
        console.log(`${side}: ${label}`);
        const cold = /^first tick members (\d+)$/.exec(label);
        if (cold) {
          if (side !== 'load' || coldRead || index !== 0 || open) throw new Error(`Unexpected cold read: ${label}`);
          coldRead = true;
          checks.push({ name: 'First reader tick: SOME_DEL has two members before opening the hub or editing an assignment',
            passed: cold[1] === '2', detail: `${label} (expected 2); assignment-holder-load.log` });
        } else if (label.startsWith('window ')) {
          const stage = stages[index];
          if (!stage || label !== `window ${stage.name}` || open || (side === 'load' && !coldRead)) {
            throw new Error(`Out-of-order hub window: ${label}`);
          }
          open = stage;
          readAssignmentWindow(env, output, stage, checks);
          journal.record({ label: `waiting for the native close of the ${stage.name} hub`, elapsedMs: progress.elapsedMs,
            step: `close hub: ${stage.name}`, input: true });
        } else if (label.startsWith('closed ')) {
          if (!open || label !== `closed ${open.name}`) throw new Error(`Unexpected hub close: ${label}`);
          open = undefined;
          index++;
        } else if (label === (side === 'write' ? 'saving' : 'verified')) {
          if (index !== stages.length || open) throw new Error(`Incomplete picker sequence before ${label}`);
          terminal = true;
          if (side === 'load') return 'complete';
        }
        return undefined;
      },
    });
    const log = `assignment-holder-${side}.log`;
    await writeFile(join(output, log), result.log);
    const file = await stat(archive).catch(() => undefined);
    const bytes = file?.isFile() ? file.size : 0;
    const passed = side === 'write' ? writerSucceeded(result, terminal, bytes) : terminal && completedCleanly(result) && noComplaints(result);
    checks.push({
      name: side === 'write' ? 'Original hub, filters and request-free holders; autosave written'
        : 'Same hub, vanilla members and filters after cold load and unlink; holders make no requests',
      passed,
      detail: passed ? `${bytes} bytes; ${log}` : describeStop(stopDiagnosis(result, journal), [...result.diagnostics, log]),
    });
    return passed;
  }

  let loaded = false;
  try {
    await withTestDisplay(output, async (env) => {
      if (await runPhase('write', env)) loaded = await runPhase('load', env);
    });
  } catch (error) {
    checks.push({ name: 'Production assignment holder scenario', passed: false, detail: String(error) });
  }
  const passed = loaded && checks.every((check) => check.passed);
  await writeFile(join(output, 'report.json'), JSON.stringify({
    schema: 1, runId, suite: 'assignment-holder', owner: 'ui-test-engine', context: 'ordinary-world-control', version, negative, passed, checks,
  }, null, 2) + '\n');
  for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
  return passed ? 0 : 1;
}

export async function runHolder(binary: string, output: string, timeoutMs: number, negative: boolean, version: string): Promise<number> {
  const runId = basename(output);
  const marker = `HOLDER ${runId} `;
  const archive = join(output, 'saves', '_autosave-holder.zip');
  const processOptions = { binary, cwd: output, timeoutMs, noEventMs: NO_EVENT_TIMEOUT_MS, stallMs: STALL_TIMEOUT_MS };
  const args = ['--config', join(output, 'config.ini'), '--mod-directory', join(output, 'mods')];
  const checks: Check[] = [];
  function observe(journal: RunJournal, line: string, progress: LineProgress): void {
    const at = line.indexOf(marker);
    if (at < 0) return;
    journal.record({ label: line.slice(at + marker.length), elapsedMs: progress.elapsedMs });
    progress.activity();
    console.log(line.slice(at));
  }
  try {
    await withTestDisplay(output, async (env) => {
      let visual: Check | undefined;
      let saving = false;
      const journal = new RunJournal();
      const writer = await runProcess({
        ...processOptions, env,
        args: [...args, '--disable-audio', '--window-size', '1280x720', '--load-scenario', 'shm-ui-test-engine/host'],
        onLine(line, progress) {
          observe(journal, line, progress);
          if (line.endsWith(`${marker}window ready`)) {
            visual = probeWindow(env, output);
            checks.push(visual);
            if (!visual.passed) return 'native-error';
          }
          if (line.endsWith(`${marker}saving`)) saving = true;
          return saving && line.endsWith('Saving finished') ? 'complete' : undefined;
        },
      });
      await writeFile(join(output, 'holder-write.log'), writer.log);
      if (visual?.passed === false && writer.reason === 'native-error' && noComplaints(writer)) return;
      const file = await stat(archive).catch(() => undefined);
      const bytes = file?.isFile() ? file.size : 0;
      const written = writerSucceeded(writer, visual?.passed === true && saving, bytes);
      checks.push({ name: 'Requester life cycle, native delete and rename, save written', passed: written,
        detail: written ? `${bytes} bytes; holder-write.log` : describeStop(stopDiagnosis(writer, journal), writer.diagnostics) });
      if (!written) return;

      let verified = false;
      const loadJournal = new RunJournal();
      const reader = await runProcess({
        ...processOptions, args: [...args, '--test-save', archive, '--test-arg', 'holder'],
        onLine(line, progress) {
          observe(loadJournal, line, progress);
          if (line.endsWith(`${marker}cold verified`)) verified = true;
          return undefined;
        },
      });
      await writeFile(join(output, 'holder-load.log'), reader.log);
      const loaded = readerSucceeded(reader, verified);
      checks.push({ name: 'First tick in a new process: same holder, sections, flags, filters and use counts',
        passed: loaded, detail: loaded ? 'holder-load.log' : describeStop(stopDiagnosis(reader, loadJournal), reader.diagnostics) });
    });
  } catch (error) {
    checks.push({ name: 'Holder scenario', passed: false, detail: String(error) });
  }
  const passed = checks.length === 3 && checks.every((check) => check.passed);
  await writeFile(join(output, 'report.json'), JSON.stringify({
    schema: 1, runId, suite: 'holder', owner: 'ui-test-engine', context: 'ordinary-world-control', version, negative, passed, checks,
  }, null, 2) + '\n');
  for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
  return passed ? 0 : 1;
}
