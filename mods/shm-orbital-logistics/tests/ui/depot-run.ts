/**
 * Production acceptance of assignments on an ordinary map, owned by the
 * ui-test-engine process/protocol: the real working mod + Space Age, no
 * FactorioTest. Schemes of versions 0.1–1.0.0 (tags, directed depots) have
 * no suites since their removal — history in git.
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
const suites = ['assignments', 'perf', 'save-load', 'holder', 'assignment-holder', 'overview-close'] as const;
type Suite = typeof suites[number];
interface Options {
  readonly suite: Suite;
  readonly save?: string;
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
const ECHOED_JOURNAL = ['ASSIGNMENT_ACCEPTANCE ', 'ASSIGNMENT_PROBE ', 'OL_PERF upgrade'] as const;

/** The limits in the help are the engine constants, not copies of them. */
async function usageText(): Promise<string> {
  const { NO_EVENT_TIMEOUT_MS, STALL_TIMEOUT_MS } = await import('../../../../packages/ui-test-engine/src/options.ts');
  const { FATAL_GRACE_MS } = await import('../../../../packages/ui-test-engine/src/process.ts');
  return `Usage: node mods/shm-orbital-logistics/tests/ui/depot-run.ts [options]
  --suite ${suites.join('|')}  Scope (default: assignments)
  --save <existing.zip>           For overview-close: cold-load a copy of a legacy save with a visible overview
                                  and check keyboard focus after loading and after native frames are rebuilt
  --negative                     Change the minimum instead of the name of an assignment and remove a marked section before the recovery (assignments) or change To, the number in the probe section signal-0 and the marker of one service section before saving (save-load); for the cleanup cases: a stray obsolete section beside the named ones, the injected hub failure kept armed, the setting left on, the depot's registry record forgotten, the reserve's hub filled and a section of a name that does not parse unlinked; the lost-group case runs with the recovery of lost groups switched off in the adapter; the manual and autosave saves lose the copy of the linked items before saving; the upgrade save keeps the cleanup flag, so the first tick runs no cleanup and the run count stays at zero
  --timeout <seconds>             Watchdog (30–900, default: 240). A run without a single protocol event
                                  stops after ${NO_EVENT_TIMEOUT_MS / 1000} s, one silent for ${STALL_TIMEOUT_MS / 1000} s after its first event, and a fatal
                                  journal line ${FATAL_GRACE_MS / 1000} s after it appears
  --self-test                    Test launcher contracts without discovering/running Factorio
  --help                         Show this help without discovering/running Factorio

 assignments: planet exchange by vanilla logistics and platform exchange by the mod's cargo pods.
              assignment-world.lua checks the production mod against .oc/data/specs/orbital-assignment-logic.yml,
              including the physical balance of iron on the ordinary map. Its section probes P3-P14 read
              the engine's logistic sections and print the values as ASSIGNMENT_PROBE journal lines;
              the marker cases check slot 1 of every service section, the slot write counter,
              repair, the seeded 1.0.3 state, unnamed sections with an unchanged force group list,
              recovery from markers after a lost registry and the request planet edited in the hub.
              The lost-group case deletes the vanilla groups of linked blocks by script and checks every
              way the mod notices it: the next controller circle, the close of the hub window, an edit of
              another assignment, a rename in the style of the vanilla window, a record without a copy
              and the migration; the blocks become built-in with the same items, minimums, positions and
              flags, no slot is written and the window shows no missing-group note.
              The cleanup cases dress the 1.0.3 state (named service sections, groups without sections,
              foreign members, obsolete roles, a service name that does not parse) and check the
              one-time cleanup through debug_migrate, the failure on one hub with its retry on the
              first tick, the switched-off setting and the cargo flow after the cleanup; their negative
              controls add a stray obsolete section, keep the injected hub failure armed, leave the
              setting on, forget the registry record of the depot, fill the hub of the reserve and
              unlink the section of a name that does not parse.
 perf:        perf-world.lua measures the production handlers on 300 platforms on one orbit.
               Saturated and idle windows: mean mod time ≤ 1 ms/tick, mean slice ≤ 2 ms,
               ≤ 5% of slices over 4 ms. Pod launches are counted over each window.
               At the end every platform gets a second assignment and is dressed into the old scheme:
               the one-time cleanup, the migration of an already cleaned map and the migration from
               the old scheme are logged as OL_PERF upgrade-cleanup, upgrade-rewrite and
               upgrade-migrate (window once). After that the first assignment of every platform is
               linked to one vanilla group, and the group check of a controller circle is timed for
               the same platforms without and with linked blocks (OL_PERF micro-recover-plain-* and
               micro-recover-linked-*).
 save-load:   Single-player Save game dialog and autosave; cold-load each ZIP and check registry, editor and
              service sections read by their markers, with no slot written after the cold load.
              A third autosave carries the 1.0.3 state (named service sections without markers, a section
              without a registry record, a foreign member, a lost nameless section and a renamed group):
              the first tick after the cold load runs the cleanup and rewrites the two service sections once.
              At tick 60 the reader also checks the number of cleanup runs since the load: one for
              upgrade, none for manual and autosave. Then it deletes the vanilla group linked to the
              switched-off block: the copy of its items survived the cold load, and by the next circle
              the block is built-in, still switched off, with the same item; the window shows it as
              unassigned.
              The writer keeps its hub window open for the xdotool snapshot hub-<kind>-window.png (Logistics tab
              scrolled to the last sections), then parks the cursor on its first assignment row so that the game
              saves the tooltip to script-output/ui-test/assignment-tooltip-<kind>.png; both are artifacts, not checks.
              Requires Linux, xdotool, ImageMagick import and Xvfb (or Xwayland in a Wayland session).
              Every xdotool step waits for its effect on the game window; a miss fails with the step name.
 holder:      Probe disabled requester-chest sections on a hidden surface, their life cycle and cold load.
              Read the use counts in the vanilla hub group picker on an isolated X display.
              --negative leaves the hidden sections unlinked; the same visual check must fail.
 assignment-holder: With Orbital Logistics loaded, read SOME_DEL in the native hub picker:
              0 → 1 → 2, cold-load its autosave in a second graphical process, then 2 → 1 → 0.
              --negative links the disabled block to A Empty instead. The expected counts stay the same.
 overview-close: Send Escape and E to the ordinary game window on a private X display. Check the overview,
              text input, nested dialogs, the neighbouring hub and the vanilla inventory and menu.
              --negative presses a modifier instead of the overview's first Escape.
PNG decoding alone is NOT a visual GUI acceptance oracle.`;
}

function parseOptions(args: readonly string[]): Options {
  let suite: Suite = 'assignments';
  let save: string | undefined;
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
      case '--save': {
        save = args[++index];
        if (!save || save.startsWith('--') || !save.endsWith('.zip')) throw new Error('--save requires a save ZIP');
        break;
      }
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
  if (suite === 'perf' && negative) throw new Error('The perf probe has no negative oracle');
  if (save && suite !== 'overview-close') throw new Error('--save requires --suite overview-close');
  return { suite, negative, timeoutMs, help, selfTest, ...(save ? { save } : {}) };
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

/** Repeats the totals of a case and the read values of a section probe from their journal prefix. */
function echoJournal(line: string, write: (text: string) => void = console.log): void {
  for (const prefix of ECHOED_JOURNAL) {
    const at = line.indexOf(prefix);
    if (at !== -1) write(line.slice(at));
  }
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

/** The holder probe observes the base game without the working mod. */
function scenarioMods(suite: Suite): string[] {
  return suite === 'holder' ? ['shm-ui-test-engine'] : ['shm-orbital-logistics', 'shm-ui-test-engine'];
}

/** Data-stage-safe too: native/data-final-fixes.lua still loads run-options. */
function worldOptions(runId: string, options: Options): string {
  if (!/^run-[A-Za-z0-9-]+$/.test(runId)) throw new Error('Invalid generated run identity');
  const mods = ['space-age', ...scenarioMods(options.suite)].map((name) => JSON.stringify(name)).join(', ');
  return `return {run_id=${JSON.stringify(runId)}, suite=${JSON.stringify(options.suite)}, restore=${Boolean(options.save)}, negative=${options.negative}, display_scale=1, simulation_mods={${mods}}}\n`;
}

async function acceptanceMods(suite: Suite): Promise<{ mods: { name: string; enabled: boolean }[] }> {
  const { BUILTINS } = await import('../../../../packages/ui-test-engine/src/profiles.ts');
  return { mods: ['base', ...BUILTINS, ...scenarioMods(suite)]
    .map((name) => ({ name, enabled: true })) };
}

async function selfTest(): Promise<void> {
  const { test } = await import('node:test');
  test('defaults and explicit suite remain ordinary-world acceptance', () => {
    assert.deepEqual(parseOptions([]), {
      suite: 'assignments', negative: false, timeoutMs: 240_000, help: false, selfTest: false,
    });
    assert.equal(parseOptions(['--suite', 'perf', '--timeout', '60']).timeoutMs, 60_000);
    for (const suite of suites) assert.equal(parseOptions(['--suite', suite]).suite, suite);
    const restore = parseOptions(['--suite', 'overview-close', '--save', 'legacy.zip']);
    assert.equal(restore.save, 'legacy.zip');
    assert.ok(worldOptions('run-restore-test', restore).includes('restore=true'));
  });
  test('invalid options, incomplete values, repeats and Lua injection fail closed', () => {
    for (const args of [['--suite'], ['--suite', 'native'], ['--suite', 'safety'], ['--suite', 'all"}'], ['--wat'],
      ['--timeout'], ['--timeout', '29'], ['--timeout', '901'], ['--timeout', 'NaN'],
      ['--timeout', '1e2'], ['--timeout', '60.5'], ['--negative', '--negative'],
      ['--suite', 'perf', '--negative'], ['--save'], ['--save', 'legacy.zip'], ['--suite', 'overview-close', '--save', '--negative']]) {
      assert.throws(() => parseOptions(args));
    }
    assert.throws(() => worldOptions('run-bad"\n', parseOptions([])));
  });
  test('mod registry contains the real mod and all required builtins, never FactorioTest', async () => {
    const { BUILTINS } = await import('../../../../packages/ui-test-engine/src/profiles.ts');
    const names = (await acceptanceMods('assignments')).mods.filter((mod) => mod.enabled).map((mod) => mod.name);
    for (const name of ['base', ...BUILTINS, 'shm-orbital-logistics', 'shm-ui-test-engine']) {
      assert.ok(names.includes(name));
    }
    assert.equal(new Set(names).size, names.length);
    assert.ok(!names.includes('factorio-test'));
  });
  test('the native holder counter is measured without Orbital Logistics loaded', async () => {
    const mods = await acceptanceMods('holder');
    assert.ok(!mods.mods.some((mod) => mod.name === 'shm-orbital-logistics'));
    assert.ok(worldOptions('run-holder-test', parseOptions(['--suite', 'holder']))
      .includes('simulation_mods={"space-age", "shm-ui-test-engine"}'));
  });
  test('the assignment-holder picker uses the production mod in both controls', async () => {
    const mods = await acceptanceMods('assignment-holder');
    assert.ok(mods.mods.some((mod) => mod.enabled && mod.name === 'shm-orbital-logistics'));
    for (const extra of [[], ['--negative']]) {
      const options = parseOptions(['--suite', 'assignment-holder', ...extra]);
      assert.equal(options.negative, extra.length !== 0);
      assert.ok(worldOptions('run-assignment-holder-test', options)
        .includes('simulation_mods={"space-age", "shm-orbital-logistics", "shm-ui-test-engine"}'));
    }
  });
  test('options supply the data-stage simulation_mods field even on the ordinary map', () => {
    const lua = worldOptions('run-assignment-test', parseOptions(['--suite', 'assignments']));
    assert.ok(lua.includes('suite="assignments"'));
    assert.ok(lua.includes('simulation_mods={"space-age", "shm-orbital-logistics", "shm-ui-test-engine"}'));
    assert.ok(!lua.includes('require('));
  });
  test('the world fixture observes production, never creates cargo pods or imports controller handlers', async () => {
    for (const world of ['assignment-world.lua', 'perf-world.lua', 'assignment-holder-world.lua']) {
      const text = await readFile(join(sources, world), 'utf8');
      assert.ok(text.includes('shm-orbital-ui-tests'), `${world} goes through the dev adapter of the mod`);
      assert.doesNotMatch(text, /\.create_cargo_pod\s*\(/);
      assert.doesNotMatch(text, /\.cargo_pod_destination\s*=/);
      assert.doesNotMatch(text, /require\(["'](?:runtime\.|.*poc\/|.*probe-)/);
      assert.doesNotMatch(text, /script\.raise_event\s*\(/);
    }
  });
  test('a perf sample line is one profiler measurement of one handler', () => {
    assert.deepEqual(parsePerf('  18.984 Script @__shm-orbital-logistics__/tests/ui/adapter.lua:40: OL_PERF slice saturated total=Duration: 0.071811ms'),
      { kind: 'slice', window: 'saturated', ms: 0.071811 });
    assert.equal(parsePerf('  18.984 Script @x: SHM_UI_TEST {"type":"complete"}'), undefined);
  });
  test('the console repeats case totals and section probes from their journal prefix and nothing else', () => {
    const echoed: string[] = [];
    const echo = (text: string): void => { echoed.push(text); };
    echoJournal('  41.000 Script @__shm-ui-test-engine__/control.lua:778: ASSIGNMENT_ACCEPTANCE reserve from planets {"routes":{},"launches":1,"drained":0}', echo);
    echoJournal('  41.000 Script @__shm-ui-test-engine__/control.lua:558: ASSIGNMENT_SECTIONS reserve over any planet iron-plate:0:-', echo);
    echoJournal('  19.100 Script @__shm-ui-test-engine__/control.lua:912: ASSIGNMENT_PROBE P4 written=ok before=group="x"', echo);
    echoJournal('  18.984 Script @x: SHM_UI_TEST {"type":"complete"}', echo);
    assert.deepEqual(echoed, [
      'ASSIGNMENT_ACCEPTANCE reserve from planets {"routes":{},"launches":1,"drained":0}',
      'ASSIGNMENT_PROBE P4 written=ok before=group="x"',
    ]);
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
  test('the one-time cost of the cleanup is one profiler sample with its own window', () => {
    assert.deepEqual(parsePerf('  41.000 Script @__shm-ui-test-engine__/control.lua:9: OL_PERF upgrade-cleanup once total=Duration: 12.5ms'),
      { kind: 'upgrade-cleanup', window: 'once', ms: 12.5 });
    const echoed: string[] = [];
    echoJournal('  41.000 Script @__shm-ui-test-engine__/control.lua:9: OL_PERF upgrade-migrate once total=Duration: 30.25ms', (text) => { echoed.push(text); });
    echoJournal('  18.984 Script @x: OL_PERF slice saturated total=Duration: 0.07ms', (text) => { echoed.push(text); });
    assert.deepEqual(echoed, ['OL_PERF upgrade-migrate once total=Duration: 30.25ms']);
  });
  test('the help names the engine limits without copying them', async () => {
    const { NO_EVENT_TIMEOUT_MS, STALL_TIMEOUT_MS } = await import('../../../../packages/ui-test-engine/src/options.ts');
    const { FATAL_GRACE_MS } = await import('../../../../packages/ui-test-engine/src/process.ts');
    const text = await usageText();
    assert.ok(text.includes(`stops after ${NO_EVENT_TIMEOUT_MS / 1000} s, one silent for ${STALL_TIMEOUT_MS / 1000} s`));
    assert.ok(text.includes(`journal line ${FATAL_GRACE_MS / 1000} s after it appears`));
  });
  test('the save-load writer and reader fail on a fatal journal line or a process diagnostic after their verdict', async () => {
    const { writerSucceeded, readerSucceeded } = await import('./save-load.mts');
    type ProcessResult = import('../../../../packages/ui-test-engine/src/process.ts').ProcessResult;
    const clean = (patch: Partial<ProcessResult> = {}): ProcessResult => ({
      reason: 'complete', code: 0, signal: null, diagnostics: [], log: '', elapsedMs: 1,
      firstActivityMs: 0, lastActivityMs: 0, fatalLines: [], logTail: [], lineCount: 0, ...patch,
    });
    const fatal = [{ class: 'mod-handler', line: 'OL-TICK-ERROR probe: fatal line after the verdict', elapsedMs: 1 }] as const;
    assert.equal(writerSucceeded(clean(), true, 10), true);
    // Regression: the writer used to accept a fatal journal line printed after `complete`.
    assert.equal(writerSucceeded(clean({ fatalLines: fatal }), true, 10), false);
    assert.equal(writerSucceeded(clean({ diagnostics: ['[process] output pipes still open after exit'] }), true, 10), false);
    assert.equal(writerSucceeded(clean(), false, 10), false);
    assert.equal(writerSucceeded(clean(), true, 0), false);
    for (const reason of ['native-error', 'timeout', 'exit', 'stalled', 'no-events'] as const) {
      assert.equal(writerSucceeded(clean({ reason }), true, 10), false, reason);
    }
    assert.equal(readerSucceeded(clean({ reason: 'exit' }), true), true);
    assert.equal(readerSucceeded(clean({ reason: 'exit', fatalLines: fatal }), true), false);
    assert.equal(readerSucceeded(clean({ reason: 'exit', code: 1 }), true), false);
    assert.equal(readerSucceeded(clean({ reason: 'exit' }), false), false);
    assert.equal(readerSucceeded(clean({ reason: 'exit', diagnostics: ['x'] }), true), false);
  });
}

async function runAcceptance(options: Options): Promise<number> {
  const { findGameBinary, gameReadData } = await import('../../../../tools/lib/game-install.ts');
  const { STEAM_APP_ID } = await import('../../../../tools/lib/ingame-config.ts');
  const { runProcess } = await import('../../../../packages/ui-test-engine/src/process.ts');
  const { checkTrace } = await import('../../../../packages/ui-test-engine/src/protocol.ts');
  const { runConfigIniText } = await import('../../../../packages/ui-test-engine/src/run-config.ts');
  const { NO_EVENT_TIMEOUT_MS, STALL_TIMEOUT_MS } = await import('../../../../packages/ui-test-engine/src/options.ts');
  const { RunJournal, completedCleanly, processChecks, protocolLine, stopDiagnosis } = await import('../../../../packages/ui-test-engine/src/journal.ts');
  const binary = findGameBinary();
  const version = execFileSync(binary, ['--version'], { encoding: 'utf8', timeout: 10_000 }).trim();
  if (!/Version: 2\.1\./.test(version)) throw new Error('Depot acceptance requires Factorio 2.1');
  const parent = join(root, '.work', 'ui-test-engine');
  await mkdir(parent, { recursive: true });
  const output = await mkdtemp(join(parent, `run-${options.save ? 'overview-restore' : options.suite}-`));
  const runId = basename(output);
  const mods = join(output, 'mods');
  const driver = join(mods, 'shm-ui-test-engine');
  await mkdir(mods);
  await cp(join(root, 'packages', 'ui-test-engine', 'runtime'), driver, { recursive: true });
  const orbital = join(mods, 'shm-orbital-logistics');
  if (options.suite !== 'holder') await cp(join(root, 'mods', 'shm-orbital-logistics'), orbital, { recursive: true });
  const world = options.suite === 'assignments' ? 'assignment' : options.suite;
  await cp(join(sources, `${world}-world.lua`), join(driver, 'control.lua'));
  await writeFile(join(driver, 'scenarios', 'host', 'control.lua'), '');
  await writeFile(join(driver, 'run-options.lua'), worldOptions(runId, options));
  await writeFile(join(mods, 'mod-list.json'), `${JSON.stringify(await acceptanceMods(options.suite), null, 2)}\n`);
  await writeFile(join(output, 'steam_appid.txt'), `${STEAM_APP_ID}\n`);
  const config = join(output, 'config.ini');
  await writeFile(config, runConfigIniText(gameReadData(binary), output, 1));
  const scope = options.suite === 'holder' ? 'Vanilla logistic group probe' : 'Production assignment acceptance';
  console.log(`${scope}; ${options.suite}${options.negative ? ' (negative control)' : ''}; ${version.split('\n')[0]}`);
  console.log(`Artifacts: ${relative(root, output)}`);
  if (options.suite === 'holder') {
    const { runHolder } = await import('./holder.mts');
    return runHolder(binary, output, options.timeoutMs, options.negative, version);
  }
  if (options.suite === 'save-load' || options.suite === 'assignment-holder' || options.suite === 'overview-close') {
    const { copyLuaLibraries } = await import('../../../../tools/lib/lua-library.ts');
    await copyLuaLibraries(root, orbital, ['gui-engine']);
    if (options.suite === 'overview-close') {
      const { runOverviewClose } = await import('./overview-close.mts');
      return runOverviewClose(binary, output, options.timeoutMs, options.negative, version, options.save);
    }
    if (options.suite === 'assignment-holder') {
      const { runAssignmentHolder } = await import('./holder.mts');
      return runAssignmentHolder(binary, output, options.timeoutMs, options.negative, version);
    }
    const { runSaveLoad } = await import('./save-load.mts');
    return runSaveLoad(binary, output, options.timeoutMs, options.negative, version);
  }
  const events: NativeEvent[] = [];
  const perf: PerfSample[] = [];
  const journal = new RunJournal();
  const feed = protocolLine(journal, runId, {
    label: 'native', phase: `the ${options.suite} suite`, observe: (event) => { events.push(event); },
  });
  const result = await runProcess({
    binary,
    args: ['--config', config, '--mod-directory', mods, '--disable-audio', '--window-size', '1600x1000',
      '--load-scenario', 'shm-ui-test-engine/host'],
    cwd: output,
    timeoutMs: options.timeoutMs,
    noEventMs: NO_EVENT_TIMEOUT_MS,
    stallMs: STALL_TIMEOUT_MS,
    onLine(line, progress) {
      const sample = parsePerf(line);
      if (sample !== undefined) perf.push(sample);
      echoJournal(line);
      return feed(line, progress);
    },
  });
  await writeFile(join(output, 'process.log'), result.log);
  const oneTime = options.suite === 'perf' ? perf.filter((sample) => sample.window === 'once') : [];
  for (const sample of oneTime) console.log(`ONCE ${sample.kind}: ${sample.ms} ms`);
  const checks: Check[] = [
    ...processChecks(result, journal),
    ...checkTrace(events, runId, {
      name: options.suite === 'assignments' ? 'orbital-assignments-production-world' : 'orbital-assignments-perf-world',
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
      : 'Perf probe of the production handlers on platforms with assignments; profiler text of the mod per tick and per slice',
    owner: 'ui-test-engine', context: 'ordinary-world-control', suite: options.suite, negative: options.negative,
    runId, version, platform: process.platform, arch: process.arch, passed, checks, events, perf: perfSummary,
    oneTime,
    process: { reason: result.reason, code: result.code, signal: result.signal },
    ...(completedCleanly(result) ? {} : { diagnosis: stopDiagnosis(result, journal) }),
    artifacts: { before: 'script-output/ui-test/before.png', after: 'script-output/ui-test/after.png', log: 'process.log' },
  }, null, 2)}\n`);
  for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
  console.log(`${passed ? 'PASS' : 'FAIL'} — ${relative(root, join(output, 'report.json'))}`);
  return passed ? 0 : 1;
}

async function main(): Promise<void> {
  const options = parseOptions(process.argv.slice(2));
  if (options.help) console.log(await usageText());
  else if (options.selfTest) await selfTest();
  else process.exitCode = await runAcceptance(options);
}

if (require.main === module) void main().catch((error: unknown) => {
  console.error(error instanceof Error ? error.message : String(error));
  process.exitCode = 1;
});
