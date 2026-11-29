/**
 * Production depot acceptance, owned by ui-test-engine process/protocol.
 * Ordinary map + real working mod + Space Age; no FactorioTest or dispatcher.
 * Run only after production runtime integration is ready.
 */
// The mod's package.json is intentionally not changed: this local .ts launcher
// is CommonJS, while reusable ESM tools are loaded with native dynamic import.
const assert: typeof import('node:assert/strict') = require('node:assert/strict');
const { execFileSync } = require('node:child_process') as typeof import('node:child_process');
const { cp, mkdir, mkdtemp, readFile, writeFile } = require('node:fs/promises') as typeof import('node:fs/promises');
const { basename, join, relative, resolve } = require('node:path') as typeof import('node:path');
const { PNG } = require('pngjs') as typeof import('pngjs');
type Check = import('../../../../packages/ui-test-engine/src/protocol.ts').Check;
type NativeEvent = import('../../../../packages/ui-test-engine/src/protocol.ts').NativeEvent;

const root = resolve(__dirname, '../../../..');
const sources = __dirname;
const suites = ['all', 'matrix', 'input', 'safety', 'native-minimum', 'assignments', 'perf'] as const;
type Suite = typeof suites[number];
interface Options {
  readonly suite: Suite;
  readonly negative: boolean;
  readonly timeoutMs: number;
  readonly help: boolean;
  readonly selfTest: boolean;
}

/** One profilers sample of a production handler: the per-tick dispatcher, the per-slice controller or a step of them. */
interface PerfSample { readonly kind: string; readonly window: string; readonly ms: number }
interface PerfStats { n: number; min: number; median: number; mean: number; max: number; above1ms: number; above4ms: number }
interface PerfWindow { readonly parts: Record<string, PerfStats>; readonly modPerTick: number }
const PERF_PATTERN = /OL_PERF ([\w-]+) (\w+) total=Duration: ([\d.]+)ms/;
const PERF_WINDOWS = ['saturated', 'idle'] as const;
const PERF_MEAN_BUDGET_MS = 1;
const PERF_SLICE_MEAN_BUDGET_MS = 2;
const PERF_SLICE_BUDGET_MS = 4;
const PERF_SLICE_SLOW_SHARE = 0.05;

const usage = `Usage: node mods/shm-orbital-logistics/tests/ui/depot-run.ts [options]
  --suite all|matrix|input|safety|native-minimum|assignments|perf  Scope (default: all)
  --negative                     Disable fixture donor supply; expectations stay positive
  --timeout <seconds>             Watchdog (30–900, default: 240)
  --self-test                    Test launcher contracts without discovering/running Factorio
  --help                         Show this help without discovering/running Factorio

matrix: four whole-block direction/proxy modes, scarce platform priority, actual up rockets
input:  continuous down no-backfill with working silos/robots/provider + native positive control
safety: partial/late refill, quality/multiplier, reserve/held cargo, warehouse exclusion,
        mixed managed/legacy blocks, shared group local active, off/on cleanup
native-minimum: observation only at tick 3000; native request50/minimum_delivery_count100,
                donor1000, no managed block, no silo, no guessed expected delivery amount
 assignments: assignment design of specs/orbital-assignment-logic.md on the production mod —
                reserve, transport and depot against the planet by vanilla, between platforms
                by mod pods (assignment-world.lua); twenty-one isolated cases, physical ledger
 perf:    tick budget of the production handlers on 300 platforms with assignments
                (perf-world.lua): saturated and idle dispatcher windows, OL_PERF profiler lines
                aggregated per window; mod ≤ 1 ms per game tick, slice ≤ 2 ms on average, ≤ 5% of slices over 4 ms
PNG decoding is an artifact gate, NOT a visual GUI acceptance oracle.`;

function parseOptions(args: readonly string[]): Options {
  let suite: Suite = 'all';
  let negative = false;
  let timeoutMs = 240_000;
  let help = false;
  let selfTest = false;
  const seen = new Set<string>();
  for (let index = 0; index < args.length; index++) {
    const option = args[index];
    if (option === undefined || seen.has(option)) throw new Error('Duplicate or missing option');
    seen.add(option);
    switch (option) {
      case '--suite': {
        const value = args[++index];
        if (!suites.some((candidate) => candidate === value)) throw new Error('Invalid depot suite');
        suite = value as Suite;
        break;
      }
      case '--negative': negative = true; break;
      case '--timeout': {
        const text = args[++index];
        const seconds = Number(text);
        if (text === undefined || !/^\d+$/.test(text) || !Number.isInteger(seconds) || seconds < 30 || seconds > 900) {
          throw new Error('Timeout must be an integer from 30 to 900 seconds');
        }
        timeoutMs = seconds * 1000;
        break;
      }
      case '--self-test': selfTest = true; break;
      case '--help': help = true; break;
      default: throw new Error(`Unknown option: ${option}`);
    }
  }
  if (suite === 'native-minimum' && negative) throw new Error('Observation-only native-minimum has no negative amount oracle');
  if (suite === 'perf' && negative) throw new Error('The perf probe has no negative oracle');
  return { suite, negative, timeoutMs, help, selfTest };
}

function parsePerf(line: string): PerfSample | undefined {
  const match = PERF_PATTERN.exec(line);
  if (match === null) return undefined;
  const [, kind, window, ms] = match;
  if (kind === undefined || ms === undefined || window === undefined) return undefined;
  return { kind, window, ms: Number(ms) };
}

/** min/median/max, the mean and the shares above 1 ms and 4 ms of one series. */
function perfStats(values: readonly number[]): PerfStats {
  const sorted = [...values].sort((a, b) => a - b);
  const n = sorted.length;
  const at = (index: number): number => sorted[Math.min(Math.max(index, 0), n - 1)] ?? 0;
  const mean = n === 0 ? 0 : sorted.reduce((sum, value) => sum + value, 0) / n;
  return {
    n, min: n === 0 ? 0 : at(0), median: n === 0 ? 0 : (at(Math.floor((n - 1) / 2)) + at(Math.floor(n / 2))) / 2,
    mean, max: n === 0 ? 0 : at(n - 1),
    above1ms: n === 0 ? 0 : sorted.filter((value) => value > 1).length / n,
    above4ms: n === 0 ? 0 : sorted.filter((value) => value > 4).length / n,
  };
}

/** Stats of every sampled kind per window, and the mod's mean cost per game tick (the slice runs every tenth tick). */
function summarizePerf(samples: readonly PerfSample[]): Record<string, PerfWindow> {
  const summary: Record<string, PerfWindow> = {};
  for (const window of PERF_WINDOWS) {
    const parts: Record<string, PerfStats> = {};
    const kinds = [...new Set(samples.filter((sample) => sample.window === window).map((sample) => sample.kind))].sort();
    for (const kind of kinds) {
      parts[kind] = perfStats(samples.filter((sample) => sample.window === window && sample.kind === kind).map((sample) => sample.ms));
    }
    const tick = parts['tick'] ?? perfStats([]);
    const slice = parts['slice'] ?? perfStats([]);
    summary[window] = { parts, modPerTick: tick.mean + slice.mean / 10 };
  }
  return summary;
}

/** Data-stage-safe too: native/data-final-fixes.lua still loads run-options. */
function worldOptions(runId: string, options: Options): string {
  if (!/^run-[A-Za-z0-9-]+$/.test(runId)) throw new Error('Invalid generated run identity');
  return `return {run_id=${JSON.stringify(runId)}, suite=${JSON.stringify(options.suite)}, negative=${options.negative}, display_scale=1, simulation_mods={"space-age", "shm-orbital-logistics", "shm-ui-test-engine"}}\n`;
}

async function acceptanceMods(): Promise<{ mods: { name: string; enabled: boolean }[] }> {
  const { BUILTINS } = await import('../../../../packages/ui-test-engine/src/profiles.ts');
  return { mods: ['base', ...BUILTINS, 'shm-orbital-logistics', 'shm-ui-test-engine']
    .map((name) => ({ name, enabled: true })) };
}

async function selfTest(): Promise<void> {
  const { test } = await import('node:test');
  test('defaults and explicit suite remain ordinary-world acceptance', () => {
    assert.deepEqual(parseOptions([]), {
      suite: 'all', negative: false, timeoutMs: 240_000, help: false, selfTest: false,
    });
    assert.equal(parseOptions(['--suite', 'input', '--negative', '--timeout', '60']).timeoutMs, 60_000);
    for (const suite of suites) assert.equal(parseOptions(['--suite', suite]).suite, suite);
  });
  test('invalid options, incomplete values, repeats and Lua injection fail closed', () => {
    for (const args of [['--suite'], ['--suite', 'native'], ['--suite', 'all"}'], ['--wat'],
      ['--timeout'], ['--timeout', '29'], ['--timeout', '901'], ['--timeout', 'NaN'],
      ['--timeout', '1e2'], ['--timeout', '60.5'], ['--negative', '--negative'],
      ['--suite', 'native-minimum', '--negative'], ['--suite', 'perf', '--negative']]) {
      assert.throws(() => parseOptions(args));
    }
    assert.throws(() => worldOptions('run-bad"\n', parseOptions([])));
  });
  test('mod registry contains the real mod and all required builtins, never FactorioTest', async () => {
    const { BUILTINS } = await import('../../../../packages/ui-test-engine/src/profiles.ts');
    const names = (await acceptanceMods()).mods.filter((mod) => mod.enabled).map((mod) => mod.name);
    for (const name of ['base', ...BUILTINS, 'shm-orbital-logistics', 'shm-ui-test-engine']) {
      assert.ok(names.includes(name));
    }
    assert.equal(new Set(names).size, names.length);
    assert.ok(!names.includes('factorio-test'));
  });
  test('options supply the data-stage simulation_mods field even on the ordinary map', () => {
    const lua = worldOptions('run-depot-test', parseOptions(['--suite', 'safety']));
    assert.ok(lua.includes('suite="safety"'));
    assert.ok(lua.includes('simulation_mods={"space-age", "shm-orbital-logistics", "shm-ui-test-engine"}'));
    assert.ok(!lua.includes('require('));
  });
  test('world fixture observes production, never creates cargo pods or imports controller handlers', async () => {
    const world = await readFile(join(sources, 'depot-world.lua'), 'utf8');
    assert.ok(world.includes('remote.call("shm-orbital-logistics", "pass")'));
    assert.doesNotMatch(world, /\.create_cargo_pod\s*\(/);
    assert.doesNotMatch(world, /\.cargo_pod_destination\s*=/);
    assert.doesNotMatch(world, /require\(["'](?:runtime\.|.*poc\/|.*probe-)/);
    assert.doesNotMatch(world, /script\.raise_event\s*\(/);
  });
  test('a perf sample line is one profiler measurement of one handler', () => {
    assert.deepEqual(parsePerf('  18.984 Script @__shm-orbital-logistics__/tests/ui/adapter.lua:40: OL_PERF slice saturated total=Duration: 0.071811ms'),
      { kind: 'slice', window: 'saturated', ms: 0.071811 });
    assert.equal(parsePerf('  18.984 Script @x: SHM_UI_TEST {"type":"complete"}'), undefined);
  });
  test('perf stats report min, median, max, mean and the shares above 1 ms and 4 ms', () => {
    const stats = perfStats([3, 1, 2]);
    assert.equal(stats.n, 3);
    assert.deepEqual([stats.min, stats.median, stats.max, stats.above1ms, stats.above4ms], [1, 2, 3, 2 / 3, 0]);
    assert.equal(perfStats([4, 2]).median, 3);
    assert.deepEqual(perfStats([]), { n: 0, min: 0, median: 0, mean: 0, max: 0, above1ms: 0, above4ms: 0 });
    const summary = summarizePerf([
      { kind: 'tick', window: 'saturated', ms: 0.02 }, { kind: 'tick', window: 'saturated', ms: 0.04 },
      { kind: 'slice', window: 'saturated', ms: 0.3 }, { kind: 'slice', window: 'settle', ms: 9 },
    ]);
    assert.equal(summary['saturated']?.modPerTick, 0.03 + 0.3 / 10);
    assert.equal(summary['saturated']?.parts['slice']?.n, 1);
    assert.equal(summary['idle']?.parts['tick'], undefined);
    assert.deepEqual(Object.keys(summary['saturated']?.parts ?? {}).sort(), ['slice', 'tick']);
  });
}

async function runAcceptance(options: Options): Promise<number> {
  const { findGameBinary, gameReadData } = await import('../../../../tools/lib/game-install.ts');
  const { STEAM_APP_ID } = await import('../../../../tools/lib/ingame-config.ts');
  const { runProcess } = await import('../../../../packages/ui-test-engine/src/process.ts');
  const { checkTrace, parseEvent } = await import('../../../../packages/ui-test-engine/src/protocol.ts');
  const binary = findGameBinary();
  const version = execFileSync(binary, ['--version'], { encoding: 'utf8', timeout: 10_000 }).trim();
  if (!/Version: 2\.1\./.test(version)) throw new Error('Depot acceptance requires Factorio 2.1');
  const parent = join(root, '.work', 'ui-test-engine');
  await mkdir(parent, { recursive: true });
  const output = await mkdtemp(join(parent, options.suite === 'assignments' ? 'run-assignments-'
    : options.suite === 'perf' ? 'run-perf-' : 'run-depot-production-'));
  const runId = basename(output);
  const mods = join(output, 'mods');
  const driver = join(mods, 'shm-ui-test-engine');
  await mkdir(mods);
  await cp(join(root, 'packages', 'ui-test-engine', 'runtime'), driver, { recursive: true });
  await cp(join(root, 'mods', 'shm-orbital-logistics'), join(mods, 'shm-orbital-logistics'), { recursive: true });
  await cp(join(sources, options.suite === 'assignments' ? 'assignment-world.lua'
    : options.suite === 'perf' ? 'perf-world.lua' : 'depot-world.lua'), join(driver, 'control.lua'));
  await writeFile(join(driver, 'scenarios', 'host', 'control.lua'), '-- Ordinary map; production acceptance driver owns test lifecycle.\n');
  await writeFile(join(driver, 'run-options.lua'), worldOptions(runId, options));
  await writeFile(join(mods, 'mod-list.json'), `${JSON.stringify(await acceptanceMods(), null, 2)}\n`);
  await writeFile(join(output, 'steam_appid.txt'), `${STEAM_APP_ID}\n`);
  const config = join(output, 'config.ini');
  await writeFile(config, `[path]\nread-data=${gameReadData(binary)}\nwrite-data=${output}\n
[general]\nlocale=en\n
[other]\ncheck-updates=false\nenable-blueprint-storage-cloud-sync=false\n
[interface]\nui-scale-mode=manual-pixels\ncustom-ui-scale=1\n`);
  console.log(`Production depot acceptance; ${options.suite}${options.negative ? ' (negative control)' : ''}; ${version.split('\n')[0]}`);
  console.log(`Artifacts: ${relative(root, output)}`);
  const events: NativeEvent[] = [];
  const observations: unknown[] = [];
  const perf: PerfSample[] = [];
  const result = await runProcess({
    binary,
    args: ['--config', config, '--mod-directory', mods, '--disable-audio', '--window-size', '1600x1000',
      '--load-scenario', 'shm-ui-test-engine/host'],
    cwd: output,
    timeoutMs: options.timeoutMs,
    onLine(line) {
      const sample = parsePerf(line);
      if (sample !== undefined) perf.push(sample);
      if (line.includes('DEPOT_ACCEPTANCE ') || line.includes('ASSIGNMENT_ACCEPTANCE ')) console.log(line.slice(line.indexOf('_ACCEPTANCE ') - 6));
      const observationMarker = 'DEPOT_NATIVE_OBSERVATION ';
      const observationAt = line.indexOf(observationMarker);
      if (observationAt !== -1) {
        const value: unknown = JSON.parse(line.slice(observationAt + observationMarker.length));
        if (typeof value !== 'object' || value === null || !('run_id' in value) || value.run_id !== runId) {
          throw new Error('Foreign native minimum-delivery observation');
        }
        observations.push(value);
        console.log(line.slice(observationAt));
      }
      const event = parseEvent(line);
      if (event === undefined) return undefined;
      if (event.run_id !== runId) throw new Error('Foreign depot acceptance run');
      events.push(event);
      console.log(`native: ${event.type}`);
      if (event.type === 'error') return 'native-error';
      return event.type === 'complete' ? 'complete' : undefined;
    },
  });
  await writeFile(join(output, 'process.log'), result.log);
  const checks: Check[] = [
    { name: 'process completed', passed: result.reason === 'complete' && (result.code === 0 || result.signal === 'SIGTERM'),
      detail: `${result.reason}; code=${result.code}; signal=${result.signal}` },
    ...result.diagnostics.map((detail) => ({ name: 'process diagnostic', passed: false, detail })),
    ...checkTrace(events, runId, {
      name: options.suite === 'assignments' ? 'orbital-assignments-production-world'
        : options.suite === 'perf' ? 'orbital-assignments-perf-world' : 'orbital-depot-production-world',
      order: ['started', 'capture:before', 'result', 'capture:after', 'complete'],
    }),
  ];
  const perfSummary = options.suite === 'perf' ? summarizePerf(perf) : undefined;
  if (perfSummary !== undefined) {
    for (const window of PERF_WINDOWS) {
      const entry = perfSummary[window];
      assert.ok(entry !== undefined);
      const tick = entry.parts['tick'] ?? perfStats([]);
      const slice = entry.parts['slice'] ?? perfStats([]);
      for (const [kind, stats] of Object.entries(entry.parts)) {
        console.log(`PERF ${window} ${kind}: n=${stats.n} median=${stats.median.toFixed(4)}ms mean=${stats.mean.toFixed(4)}ms max=${stats.max.toFixed(3)}ms `
          + `>1ms=${(stats.above1ms * 100).toFixed(1)}% >4ms=${(stats.above4ms * 100).toFixed(1)}%`);
      }
      checks.push({ name: `perf ${window}: handlers sampled`, passed: tick.n > 0 && slice.n > 0,
        detail: `tick ${tick.n}, slice ${slice.n}` });
      checks.push({ name: `perf ${window}: mod per game tick within ${PERF_MEAN_BUDGET_MS} ms on average`, passed: entry.modPerTick <= PERF_MEAN_BUDGET_MS,
        detail: `${entry.modPerTick.toFixed(4)} ms (tick mean ${tick.mean.toFixed(4)} + slice mean ${slice.mean.toFixed(4)} / 10)` });
      checks.push({ name: `perf ${window}: slice within ${PERF_SLICE_MEAN_BUDGET_MS} ms on average`, passed: slice.mean <= PERF_SLICE_MEAN_BUDGET_MS,
        detail: `mean ${slice.mean.toFixed(4)} ms, median ${slice.median.toFixed(4)} ms` });
      checks.push({ name: `perf ${window}: at most ${(PERF_SLICE_SLOW_SHARE * 100).toFixed(0)}% of slices over ${PERF_SLICE_BUDGET_MS} ms`,
        passed: slice.above4ms <= PERF_SLICE_SLOW_SHARE,
        detail: `${(slice.above4ms * 100).toFixed(1)}% over ${PERF_SLICE_BUDGET_MS} ms, ${(slice.above1ms * 100).toFixed(1)}% over 1 ms, max ${slice.max.toFixed(4)} ms` });
    }
  }
  if (options.suite === 'all' || options.suite === 'safety' || options.suite === 'native-minimum') {
    checks.push({ name: 'native minimum-delivery observation recorded', passed: observations.length === 1,
      detail: `${observations.length} observation(s); no expected delivery amount` });
  }
  for (const role of ['before', 'after']) {
    try {
      const image = PNG.sync.read(await readFile(join(output, 'script-output', 'ui-test', `${role}.png`)));
      checks.push({ name: `${role} screenshot decoded`, passed: image.width > 0 && image.height > 0,
        detail: `${image.width}x${image.height}; artifact only, not a visual GUI oracle` });
    } catch (error) {
      checks.push({ name: `${role} screenshot decoded`, passed: false, detail: String(error) });
    }
  }
  const passed = checks.every((check) => check.passed);
  await writeFile(join(output, 'report.json'), `${JSON.stringify({
    schema: 1, scope: options.suite === 'assignments'
      ? 'Assignment design acceptance: planet exchange by vanilla logistics, platform exchange by mod pods'
      : options.suite === 'perf'
      ? 'Perf probe of the production handlers on platforms with assignments; profiler text of the mod per tick and per slice'
      : options.suite === 'native-minimum'
      ? 'Native minimum-delivery observation only; delivery amount is not an acceptance oracle'
      : 'Production depot hybrid acceptance; native cargo pods and native rocket input',
    owner: 'ui-test-engine', context: 'ordinary-world-control', suite: options.suite, negative: options.negative,
    runId, version, platform: process.platform, arch: process.arch, passed, checks, events, observations, perf: perfSummary,
    process: { reason: result.reason, code: result.code, signal: result.signal },
    artifacts: { before: 'script-output/ui-test/before.png', after: 'script-output/ui-test/after.png', log: 'process.log' },
  }, null, 2)}\n`);
  for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
  console.log(`${passed ? 'PASS' : 'FAIL'} — ${relative(root, join(output, 'report.json'))}`);
  return passed ? 0 : 1;
}

async function main(): Promise<void> {
  const options = parseOptions(process.argv.slice(2));
  if (options.help) console.log(usage);
  else if (options.selfTest) await selfTest();
  else process.exitCode = await runAcceptance(options);
}

if (require.main === module) void main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
});
