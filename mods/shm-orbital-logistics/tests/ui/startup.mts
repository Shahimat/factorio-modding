import assert from 'node:assert/strict';
import { copyFile, cp, mkdir, mkdtemp, stat, writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';

import { completedCleanly, noComplaints } from '../../../../packages/ui-test-engine/src/journal.ts';
import { runProcess } from '../../../../packages/ui-test-engine/src/process.ts';
import { BUILTINS } from '../../../../packages/ui-test-engine/src/profiles.ts';
import { runConfigIniText } from '../../../../packages/ui-test-engine/src/run-config.ts';
import { findGameBinary, gameReadData } from '../../../../tools/lib/game-install.ts';
import { STEAM_APP_ID } from '../../../../tools/lib/ingame-config.ts';
import { copyLuaLibraries } from '../../../../tools/lib/lua-library.ts';
import { withTestDisplay } from './save-load.mts';

const ROOT = resolve(import.meta.dirname, '../../../..');
const ORBITAL = 'shm-orbital-logistics';
const DRIVER = 'shm-ui-test-engine';
const TICKS = 3660;
const TICK_BUDGET_MS = 1000 / 60;
const card = process.argv[2] === '--card';
const [input, source, extra] = process.argv.slice(card ? 3 : 2);
const seed = input === '--seed';
assert(input && !extra && !(card && seed) && !(source === '--without-mod' && (seed || card)),
  'Usage: node startup.mts --seed [repository-root] | SAVE.zip [repository-root | --without-mod] | --card SAVE.zip [repository-root]');
const binary = findGameBinary();
const parent = join(ROOT, '.work/ui-test-engine');
await mkdir(parent, { recursive: true });
const out = await mkdtemp(join(parent, 'run-startup-'));
const mods = join(out, 'mods');
const driver = join(mods, DRIVER);
const config = join(out, 'config.ini');
console.log(`Artifacts: ${out}`);
await mkdir(join(driver, 'scenarios/host'), { recursive: true });
await copyFile(join(ROOT, 'packages/ui-test-engine/runtime/info.json'), join(driver, 'info.json'));
await writeFile(join(driver, 'scenarios/host/control.lua'), '');
await copyFile(join(import.meta.dirname, 'startup-world.lua'), join(driver, 'control.lua'));
if (seed) await copyFile(join(import.meta.dirname, '../e2e/support/planet_stock.lua'), join(driver, 'planet_stock.lua'));
await writeFile(join(driver, 'run-options.lua'), `return { seed = ${seed}, card = ${card}, ticks = ${TICKS} }\n`);
const names: string[] = ['base', ...BUILTINS, DRIVER];
if (source !== '--without-mod') {
  const tree = source ? resolve(source) : ROOT;
  const orbital = join(mods, ORBITAL);
  names.push(ORBITAL);
  await cp(join(tree, 'mods', ORBITAL), orbital, { recursive: true });
  await copyLuaLibraries(tree, orbital, ['gui-engine']);
}
await writeFile(join(mods, 'mod-list.json'), JSON.stringify({ mods: names.map(name => ({ name, enabled: true })) }));
await writeFile(join(out, 'steam_appid.txt'), `${STEAM_APP_ID}\n`);
await writeFile(config, runConfigIniText(gameReadData(binary), out, 1));
const args = ['--config', config, '--mod-directory', mods];
const home = join(out, 'home');
await mkdir(home);
const paths = { HOME: home, XDG_CONFIG_HOME: home, XDG_DATA_HOME: home, XDG_CACHE_HOME: home };

if (seed || card) {
  await withTestDisplay(out, async display => {
    let ready = false;
    const result = await runProcess({
      binary, cwd: out, env: { ...display, ...paths },
      args: [...args, '--disable-audio', ...(seed ? ['--load-scenario', `${DRIVER}/host`] : ['--load-game', resolve(input)])],
      timeoutMs: 180_000, noEventMs: 180_000, stallMs: 180_000,
      onLine(line) {
        if (card) {
          if (line.includes('OL_STARTUP card ')) console.log(line);
          return line.endsWith('OL_STARTUP card complete') ? 'complete' : undefined;
        }
        if (line.includes('OL_STARTUP seed ready')) ready = true;
        return ready && line.includes('Saving finished') ? 'complete' : undefined;
      },
    });
    await writeFile(join(out, seed ? 'seed.log' : 'card.log'), result.log);
    assert(completedCleanly(result) && noComplaints(result), `${result.reason}: ${result.log.slice(-2500)}`);
    if (card) return;
    const save = join(out, 'saves/_autosave-orbital-startup.zip');
    assert((await stat(save)).size > 0);
    console.log(`Save: ${save}`);
  });
} else {
  function summarize(ticks: readonly number[]) {
    const sorted = [...ticks].sort((a, b) => a - b);
    const p99Ms = sorted[Math.ceil(sorted.length * 0.99) - 1];
    const maxMs = sorted.at(-1);
    assert(p99Ms !== undefined && maxMs !== undefined, 'Empty benchmark window');
    return { n: ticks.length, p99Ms, maxMs, aboveBudget: ticks.filter(ms => ms > TICK_BUDGET_MS).length };
  }
  const runs = [];
  for (let run = 1; run <= 3; run++) {
    const ticks: number[] = [];
    const result = await runProcess({
      binary, env: { ...process.env, ...paths }, cwd: out,
      args: [...args, '--benchmark', resolve(input), '--benchmark-ticks', String(TICKS), '--benchmark-verbose', 'wholeUpdate'],
      timeoutMs: 120_000, noEventMs: 120_000, stallMs: 120_000,
      onLine(line) {
        const tick = /^t\d+,(\d+)/.exec(line);
        if (tick?.[1]) ticks.push(Number(tick[1]) / 1e6);
        return undefined;
      },
    });
    await writeFile(join(out, `run-${run}.log`), result.log);
    assert(result.reason === 'exit' && result.code === 0 && noComplaints(result), result.log.slice(-2500));
    assert.equal(ticks.length, TICKS, 'Expected one wholeUpdate duration in nanoseconds per tick');
    const loading = /^\s*([\d.]+) Loading map /m.exec(result.log)?.[1];
    const first = /^\s*([\d.]+) Script .*OL_STARTUP first tick=/m.exec(result.log)?.[1];
    assert(loading && first, 'Missing the map load or the first simulation tick');
    const orderChecks = result.log.match(/OL_STARTUP active order tick=/g)?.length ?? 0;
    assert(orderChecks === 0 || orderChecks === 2, 'The fixture lost its automatic order during the benchmark');
    const summary = { run, orderChecks, loadToFirstTickMs: Math.round(1000 * (Number(first) - Number(loading))),
      startup: summarize(ticks.slice(0, 60)), nextMinute: summarize(ticks.slice(60)) };
    runs.push(summary);
    console.log(summary);
  }
  const withinBudget = runs.filter(run => run.startup.aboveBudget === 0 && run.nextMinute.p99Ms <= TICK_BUDGET_MS).length >= 2;
  await writeFile(join(out, 'report.json'), JSON.stringify({ save: resolve(input), source: source ?? ROOT, runs, withinBudget }, null, 2) + '\n');
  if (!source && runs.every(run => run.orderChecks === 2)) {
    assert(withinBudget, 'Repeated startup or p99 ticks exceeded the 60 UPS budget on the controlled fixture');
  }
}
