import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { copyFile, mkdir, mkdtemp, readFile, readdir, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';

import { PNG } from 'pngjs';

import { completedCleanly, noComplaints } from '../../../../packages/ui-test-engine/src/journal.ts';
import { runProcess } from '../../../../packages/ui-test-engine/src/process.ts';
import { runConfigIniText } from '../../../../packages/ui-test-engine/src/run-config.ts';
import { blockingClock } from '../../../../packages/ui-test-engine/src/x-steps.ts';
import { findGameBinary, gameReadData } from '../../../../tools/lib/game-install.ts';
import { STEAM_APP_ID } from '../../../../tools/lib/ingame-config.ts';
import { withTestDisplay } from './save-load.mts';

const STEPS = [
  ['start', 242], ['A-rare', 282], ['B-normal', 242], ['A-normal', 242],
  ['B-rare', 282], ['A-renewed', 282], ['after-pod', 282],
] as const;
const IRON_STEPS = [['start', 242], ['iron-loaded', 242]] as const;
const MOD = 'shm-incoming-probe';
const INPUT = 'shm-incoming-probe-next';
const DIRECTORY = resolve(import.meta.dirname, '../../../../.work/ui-test-engine');

async function prepare(output: string, binary: string, iron: boolean): Promise<void> {
  const mods = join(output, 'mods'), fixture = join(mods, MOD);
  const host = join(fixture, 'scenarios', 'host');
  await mkdir(host, { recursive: true });
  const control = [
    'local world = require("world")',
    `script.on_event("${INPUT}", world.advance)`,
    'script.on_event(defines.events.on_tick, world.tick)',
    'script.on_event(defines.events.on_rocket_launch_ordered, world.ordered)',
    'script.on_event(defines.events.on_cargo_pod_finished_ascending, world.ascending)',
    'script.on_event(defines.events.on_cargo_pod_delivered_cargo, world.delivered)',
  ].join('\n') + '\n';
  await Promise.all([
    copyFile(join(import.meta.dirname, 'incoming-world.lua'), join(fixture, 'world.lua')),
    writeFile(join(fixture, 'incoming-options.lua'), `return {iron = ${iron}}\n`),
    writeFile(join(host, 'control.lua'), ''),
    writeFile(join(fixture, 'control.lua'), control),
    writeFile(join(fixture, 'data.lua'), `data:extend{{type="custom-input", name="${INPUT}", key_sequence="CONTROL + SHIFT + F10", consuming="none"}}\n`),
    writeFile(join(fixture, 'info.json'), JSON.stringify({ name: MOD, title: 'Incoming cargo probe', author: 'Fixture',
      version: '0.1.0', factorio_version: '2.1', dependencies: ['base', 'space-age'], space_travel_required: true })),
    writeFile(join(mods, 'mod-list.json'), JSON.stringify({
      mods: ['base', 'quality', 'elevated-rails', 'recycler', 'space-age', MOD].map(name => ({ name, enabled: true })),
    })),
    writeFile(join(output, 'steam_appid.txt'), `${STEAM_APP_ID}\n`),
    writeFile(join(output, 'config.ini'), runConfigIniText(gameReadData(binary), output, 1)),
    mkdir(join(output, 'home')),
  ]);
}

function hover(env: NodeJS.ProcessEnv, output: string, step: readonly [string, number]): void {
  const [name, x] = step;
  const xdo = (...args: string[]) => execFileSync('xdotool', args, { env, encoding: 'utf8', timeout: 8000 }).trim();
  const window = xdo('search', '--sync', '--onlyvisible', '--name', '^Factorio(: Space Age)? 2\\.1\\.25');
  assert.match(window, /^\d+$/);
  xdo('windowfocus', '--sync', window);
  assert.equal(xdo('getwindowfocus'), window);
  xdo('mousemove', '--window', window, '348', '300', 'click', '1');
  const clock = blockingClock();
  clock.sleep(250);
  xdo('mousemove', '--window', window, '714', '23');
  clock.sleep(120);
  xdo('mousemove', '--window', window, String(x), '500');
  clock.sleep(1050);
  execFileSync('import', ['-window', window, join(output, `window-${name}.png`)], { env, timeout: 12_000 });
  xdo('key', 'ctrl+shift+F10');
}

// Vertical ink masks of the vanilla "On" prefix and the digits used by the controls, in the English UI at scale 1.
const ON = [0, 254, 455, 385, 257, 385, 387, 254, 0, 0, 508, 12, 4, 4, 508, 496];
const DIGITS = [
  ['0', [254, 1, 257, 257, 129, 254]], ['1', [2, 1, 511]], ['2', [257, 385, 321, 305, 287, 256]],
  ['2', [257, 385, 321, 305, 283, 256]], ['3', [257, 273, 273, 273, 447, 96]],
  ['4', [112, 76, 67, 64, 504, 64]], ['5', [287, 257, 265, 265, 145, 96]],
  ['6', [254, 384, 265, 265, 273, 240]], ['7', [1, 1, 193, 49, 13, 3]], ['8', [238, 281, 273, 273, 281, 238]],
  ['9', [286, 273, 257, 273, 147, 124]],
] as const;

function nativeAmount(image: PNG, mouseX: number): string {
  assert.equal(image.width, 1280);
  assert.equal(image.height, 720);
  function mask(x: number, top: number): number {
    let bits = 0;
    for (let dy = 0; dy < 9; dy++) {
      const offset = 4 * (image.width * (top + dy) + x);
      if (image.data.readUInt8(offset) > 160 && image.data.readUInt8(offset + 1) > 145) bits |= 1 << dy;
    }
    return bits;
  }
  for (let y = 160; y < 430; y++) {
    if (!ON.every((bits, dx) => mask(mouseX + 28 + dx, y) === bits)) continue;
    let text = '', glyph: number[] = [];
    for (let x = mouseX + 101; x < mouseX + 170; x++) {
      const bits = mask(x, y);
      if (bits) glyph.push(bits);
      else if (glyph.length) {
        const digit = DIGITS.find(([, columns]) => columns.length === glyph.length
          && columns.every((value, i) => value === glyph[i]));
        text += digit?.[0] ?? '?';
        glyph = [];
      }
    }
    return text;
  }
  return 'no native On the way row';
}

function record(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function rare(row: Record<string, unknown>, key: string): number {
  const counts = row[key];
  assert(Array.isArray(counts) && typeof counts[1] === 'number', `Missing rare count: ${key}`);
  return counts[1];
}

function twoSilos(row: unknown, podInFlight: boolean): string {
  assert(record(row) && record(row['other']));
  const second = row['other'];
  assert(row['a'] === row['target'] && row['a'] === second['target']);
  const from = (silo: Record<string, unknown>): number => rare(silo, 'staging') + rare(silo, 'silo_in');
  const firstCount = from(row), secondCount = from(second), pod = rare(row, 'a_in');
  assert(firstCount > 0 && secondCount > 0, 'Both real silos must contribute to the same platform');
  assert.equal(pod, podInFlight ? 23 : 0);
  return String(firstCount + secondCount + pod);
}

async function verifyControls(output: string, iron: boolean): Promise<void> {
  const dir = join(output, 'script-output', 'incoming');
  const files = await readdir(dir);
  const controls = iron ? [
    ['building', 242, '0'], ['iron-loaded', 242, '104'], ['landed-A', 242, '0'],
  ] as const : [
    ['building', 242, '0'], ['robot-carrying', 242, '7'], ['partial-A', 242, '7'],
    ['A-rare', 282, '0'], ['B-normal', 242, '0'], ['A-normal', 242, '7'],
    ['landed-A', 242, '0'], ['partial-B', 282, '7'], ['two-settled', 282, 'sum'],
    ['both-and-pod-stable', 282, 'sum'], ['after-pod', 282, 'sum'],
  ] as const;
  const checks = [];
  for (const [phase, x, value] of controls) {
    const names = files.filter(name => name.endsWith(`-${phase}.png`));
    assert.equal(names.length, 1, `Missing/ambiguous ${phase} frame`);
    const file = names[0];
    assert(file);
    const snapshot: unknown = JSON.parse(await readFile(join(dir, file.replace(/\.png$/, '.json')), 'utf8'));
    const expected = value === 'sum' ? twoSilos(snapshot, phase === 'both-and-pod-stable') : value;
    const actual = nativeAmount(PNG.sync.read(await readFile(join(dir, file))), x);
    const passed = actual === expected;
    checks.push({ file, expected, actual, passed });
    console.log(`${passed ? 'PASS' : 'FAIL'} ${file}: On the way = ${actual}, expected ${expected}`);
  }
  const passed = checks.every(check => check.passed);
  await writeFile(join(output, 'report.json'), JSON.stringify({ suite: 'incoming', iron, passed, checks }, null, 2) + '\n');
  assert(passed, 'A vanilla tooltip differed; see report.json and the corresponding native frame');
}

const binary = process.env['FACTORIO_BIN'] || findGameBinary();
const iron = process.argv[2] === '--iron';
assert(process.argv.length === (iron ? 3 : 2), 'Usage: node incoming.mts [--iron]');
const steps = iron ? IRON_STEPS : STEPS;
await mkdir(DIRECTORY, { recursive: true });
const output = await mkdtemp(join(DIRECTORY, 'run-incoming-'));
console.log(`Artifacts: ${output}`);
await prepare(output, binary, iron);
await withTestDisplay(output, async display => {
  const home = join(output, 'home');
  const env = { ...display, HOME: home, XDG_DATA_HOME: join(home, 'data'), XDG_CONFIG_HOME: join(home, 'config'),
    XDG_CACHE_HOME: join(home, 'cache'), SteamAppId: STEAM_APP_ID, SteamGameId: STEAM_APP_ID };
  let step = 0;
  const result = await runProcess({
    binary, cwd: output, env, timeoutMs: 260_000, noEventMs: 90_000, stallMs: 65_000,
    args: ['--config', join(output, 'config.ini'), '--mod-directory', join(output, 'mods'),
      '--disable-audio', '--window-size', '1280x720', '--load-scenario', `${MOD}/host`],
    onLine(line, progress) {
      if (line.includes('INCOMING_')) progress.activity();
      const requested = /INCOMING_WAIT ([\w-]+)$/.exec(line);
      if (requested) {
        const next = steps[step++];
        assert(next && next[0] === requested[1], `Unexpected hover: ${requested[1]}`);
        hover(env, output, next);
      }
      return line.endsWith('INCOMING_COMPLETE') ? 'complete' : undefined;
    },
  });
  await writeFile(join(output, 'game.log'), result.log);
  assert.match(result.log, /Factorio 2\.1\.25 \(build /);
  assert(completedCleanly(result) && noComplaints(result), [result.reason, ...result.diagnostics, ...result.logTail.map(row => row.text)].join('\n'));
  assert.equal(step, steps.length);
});
await verifyControls(output, iron);
