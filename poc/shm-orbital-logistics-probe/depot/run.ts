/**
 * Isolated depot capability probes using ui-test-engine process/protocol.
 * Not a general world API or a production GUI acceptance profile.
 */
import { execFileSync } from 'node:child_process';
import { cp, mkdir, mkdtemp, readFile, writeFile } from 'node:fs/promises';
import { basename, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { PNG } from 'pngjs';

import { findGameBinary, gameReadData } from '../../../tools/lib/game-install.ts';
import { STEAM_APP_ID } from '../../../tools/lib/ingame-config.ts';
import { runProcess } from '../../../packages/ui-test-engine/src/process.ts';
import { BUILTINS } from '../../../packages/ui-test-engine/src/profiles.ts';
import { checkTrace, parseEvent, type Check, type NativeEvent } from '../../../packages/ui-test-engine/src/protocol.ts';
import { formatPerfGroup, parsePerfSample, summarizePerf, throughput, type PerfSample } from './pods-summary.ts';

const root = fileURLToPath(new URL('../../../', import.meta.url));
const sources = fileURLToPath(new URL('.', import.meta.url));
const SCENARIOS = ['baseline', 'native', 'outputs', 'managed', 'pods', 'hatches', 'static', 'intake'] as const;
type Scenario = typeof SCENARIOS[number];
const PODS_MAX_PLATFORMS = 1000;
const USAGE = 'Usage: node poc/shm-orbital-logistics-probe/depot/run.ts [baseline|native|outputs|managed|pods [platforms]|hatches|static|intake]';
const args = process.argv.slice(2);
const scenarioName = args[0] ?? 'managed';
if (!(SCENARIOS as readonly string[]).includes(scenarioName)) throw new Error(USAGE);
const scenario = scenarioName as Scenario;
// The pods probe takes one optional platform count; other probes take nothing.
let platforms = 300;
if (scenario === 'pods') {
  const value = args[1];
  if (value !== undefined) {
    if (!/^\d+$/.test(value) || Number(value) < 2 || Number(value) > PODS_MAX_PLATFORMS) throw new Error(USAGE);
    platforms = Number(value);
  }
} else if (args.length > 1) throw new Error(USAGE);
const binary = findGameBinary();
const version = execFileSync(binary, ['--version'], { encoding: 'utf8', timeout: 10_000 }).trim();
if (!/Version: 2\.1\./.test(version)) throw new Error('These probes require Factorio 2.1');
const identity = {
  name: `orbital-depot-${scenario === 'baseline' ? 'feasibility' : scenario}-world`,
  order: ['started', 'capture:before', 'result', 'capture:after', 'complete'],
};
const parent = join(root, '.work', 'ui-test-engine');
await mkdir(parent, { recursive: true });
const output = await mkdtemp(join(parent, scenario === 'pods' ? `run-depot-pods-${platforms}-` : 'run-depot-probe-'));
const runId = basename(output);
const mods = join(output, 'mods');
const driver = join(mods, 'shm-ui-test-engine');
await mkdir(mods);
await cp(join(root, 'packages', 'ui-test-engine', 'runtime'), driver, { recursive: true });
await cp(join(sources, `${scenario}.lua`), join(driver, 'scenario.lua'));
await cp(join(sources, 'fixture.lua'), join(driver, 'probe-fixture.lua'));
await cp(join(sources, 'world.lua'), join(driver, 'control.lua'));
await writeFile(join(driver, 'scenarios', 'host', 'control.lua'), '-- Ordinary-world capability probe; driver owns lifecycle.\n');
await writeFile(join(driver, 'run-options.lua'), scenario === 'pods'
  ? `return {run_id=${JSON.stringify(runId)}, platforms=${platforms}}\n`
  : `return {run_id=${JSON.stringify(runId)}}\n`);
await writeFile(join(mods, 'mod-list.json'), JSON.stringify({
  mods: ['base', ...BUILTINS, 'shm-ui-test-engine'].map((name) => ({ name, enabled: true })),
}, null, 2));
await writeFile(join(output, 'steam_appid.txt'), `${STEAM_APP_ID}\n`);
const config = join(output, 'config.ini');
await writeFile(config, `[path]\nread-data=${gameReadData(binary)}\nwrite-data=${output}\n
[general]\nlocale=en\n
[other]\ncheck-updates=false\nenable-blueprint-storage-cloud-sync=false\n
[interface]\nui-scale-mode=manual-pixels\ncustom-ui-scale=1\n`);
console.log(`Depot ${scenario} capability probe; ${version.split('\n')[0]}`);
console.log(`Artifacts: ${relative(root, output)}`);
const events: NativeEvent[] = [];
const samples: PerfSample[] = [];
const facts: unknown[] = [];
const windows: unknown[] = [];
const result = await runProcess({
  binary,
  args: ['--config', config, '--mod-directory', mods, '--disable-audio', '--window-size', '1600x1000', '--load-scenario', 'shm-ui-test-engine/host'],
  cwd: output, timeoutMs: scenario === 'pods' ? 900_000 : 150_000,
  onLine(line) {
    if (line.includes('DEPOT_OBSERVATION ')) console.log(line.slice(line.indexOf('DEPOT_OBSERVATION ')));
    // Pods probe: samples are aggregated after the run; only facts and errors are echoed.
    const sample = parsePerfSample(line);
    const record = sample === undefined ? parsePerfRecord(line) : undefined;
    if (sample !== undefined) samples.push(sample);
    else if (record !== undefined) {
      (record.marker === 'PODS_WINDOW ' ? windows : facts).push(record.value);
      console.log(`${record.marker}${JSON.stringify(record.value)}`);
    } else if (line.includes('PODS_')) console.log(line.slice(line.indexOf('PODS_')));
    const event = parseEvent(line);
    if (event === undefined) return;
    if (event.run_id !== runId) throw new Error('Foreign probe run');
    events.push(event);
    console.log(`native: ${event.type}`);
    if (event.type === 'error') return 'native-error';
    if (event.type === 'complete') return 'complete';
    return;
  },
});
await writeFile(join(output, 'process.log'), result.log);
const checks: Check[] = [
  { name: 'process completed', passed: result.reason === 'complete' && (result.code === 0 || result.signal === 'SIGTERM'), detail: result.reason },
  ...result.diagnostics.map((detail) => ({ name: 'process diagnostic', passed: false, detail })),
  ...checkTrace(events, runId, identity),
];
for (const role of ['before', 'after']) {
  try {
    const image = PNG.sync.read(await readFile(join(output, 'script-output', 'ui-test', `${role}.png`)));
    checks.push({ name: `${role} screenshot decoded`, passed: image.width > 0 && image.height > 0,
      detail: `${image.width}x${image.height}; not a mod-GUI acceptance oracle` });
  } catch (error) {
    checks.push({ name: `${role} screenshot decoded`, passed: false, detail: String(error) });
  }
}
const passed = checks.every((check) => check.passed);
if (scenario === 'pods') {
  const summary = summarizePerf(samples, platforms);
  await writeFile(join(output, 'pods.json'), `${JSON.stringify({
    scope: 'Engine primitives of script-created cargo pods; min/median/max in ms per sample line of process.log',
    runId, facts, windows, ...summary,
    throughput: Object.fromEntries(summary.groups.map((group) => [group.key, throughput(group, summary.donors)])),
  }, null, 2)}\n`);
  for (const group of summary.groups) console.log(formatPerfGroup(group, summary.donors));
  console.log(`PERF ${samples.length} samples — ${relative(root, join(output, 'pods.json'))}`);
}
await writeFile(join(output, 'report.json'), JSON.stringify({
  scope: 'Depot feasibility only; production settings, transport and GUI unchanged',
  context: 'ordinary-world-control', scenario, runId, version, passed, checks, events, process: result.reason,
}, null, 2));
for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
console.log(`${passed ? 'PASS' : 'FAIL'} — ${relative(root, join(output, 'report.json'))}`);
process.exitCode = passed ? 0 : 1;

/** A `PODS_FACTS`/`PODS_WINDOW` JSON line of the pods probe; malformed JSON is left to the echo. */
function parsePerfRecord(line: string): { marker: string; value: unknown } | undefined {
  for (const marker of ['PODS_FACTS ', 'PODS_WINDOW ']) {
    const at = line.indexOf(marker);
    if (at === -1) continue;
    try {
      return { marker, value: JSON.parse(line.slice(at + marker.length)) as unknown };
    } catch {
      return undefined;
    }
  }
  return undefined;
}
