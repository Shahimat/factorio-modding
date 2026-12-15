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
type EditReplay = import('./perf-benchmark.mts').EditReplay;

const root = resolve(__dirname, '../../../..');
const sources = __dirname;
const suites = ['assignments', 'perf', 'save-load', 'holder', 'assignment-holder', 'overview-close'] as const;
type Suite = typeof suites[number];
interface Options {
  readonly suite: Suite;
  readonly save?: string;
  readonly saveKind?: import('./save-load.mts').SaveKind;
  readonly assignmentCase?: 'shared-quotas';
  readonly negative: boolean;
  readonly timeoutMs: number;
  readonly help: boolean;
  readonly selfTest: boolean;
}

/** One profilers sample of a production handler: the per-tick dispatcher, the per-slice controller or a step of them. */
interface PerfSample { readonly kind: string; readonly window: string; readonly ms: number }
interface PerfStats { n: number; min: number; median: number; mean: number; max: number; above1ms: number; above4ms: number }
interface PerfWindow { readonly parts: Record<string, PerfStats>; readonly modPerTick: number }
interface PerfCounts {
  readonly first: number; readonly last: number; readonly stockReads: number; readonly incomingReads: number;
  readonly slotWrites: number; readonly pods: number; readonly plates: number; readonly copper: number; readonly served: number;
  readonly rotation?: { first: number; next: number; passes: number; visits: number; short: number;
    shortAtCap: number; plans: number; incomingMismatchPasses: number; stockMismatchPasses: number };
}
const PERF_PATTERN = /OL_PERF ([\w-]+) (\w+) total=Duration: ([\d.]+)ms/;
const PERF_COUNTS = /OL_PERF_COUNTS (\w+) first=(\d+) last=(\d+) stock=(\d+) incoming=(\d+) writes=(\d+) pods=(\d+) plates=(\d+) copper=(\d+) served=(\d+)(.*)$/;
const PERF_ROTATION = /^ cursor=(\d+):(\d+) passes=(\d+) visits=(\d+) short=(\d+) shortAtCap=(\d+) plans=(\d+) incomingMismatchPasses=(\d+) stockMismatchPasses=(\d+)$/;
const SPLIT_REPLAY_WINDOWS = ['split_edit', 'split_post_edit', 'split_manual_edit', 'split_manual_post_edit'] as const;
const PERF_WINDOWS = ['saturated', 'idle', 'split_saturated', 'split_idle', 'edit', 'post_edit', ...SPLIT_REPLAY_WINDOWS] as const;
const PERF_EDIT_WARMUP = 120;
const PERF_EDIT_TICKS = 600;
const PERF_MEAN_BUDGET_MS = 1;
const PERF_SLICE_MEAN_BUDGET_MS = 2;
const PERF_SLICE_BUDGET_MS = 4;
const PERF_SLICE_SLOW_SHARE = 0.05;
const ECHOED_JOURNAL = ['ASSIGNMENT_ACCEPTANCE ', 'ASSIGNMENT_PROBE ', 'OL_PERF upgrade', 'OL_PERF_COUNTS ', 'OL_PERF_SAVE '] as const;

/** The limits in the help are the engine constants, not copies of them. */
async function usageText(): Promise<string> {
  const { NO_EVENT_TIMEOUT_MS, STALL_TIMEOUT_MS } = await import('../../../../packages/ui-test-engine/src/options.ts');
  const { FATAL_GRACE_MS } = await import('../../../../packages/ui-test-engine/src/process.ts');
  return `Usage: node mods/shm-orbital-logistics/tests/ui/depot-run.ts [options]
  --suite ${suites.join('|')}  Scope (default: assignments)
  --save <existing.zip>           For overview-close: cold-load a copy of a legacy save with a visible overview
                                  and check keyboard focus after loading and after native frames are rebuilt
                                  For perf: replay an existing split quota ZIP twice (native slot and editor)
                                  without rebuilding the world or rerunning the saturated and idle windows
  --save-kind manual|autosave|upgrade   For save-load: run only this writer and cold reader (default: all three)
  --case shared-quotas             For assignments: only the shared quotas, conflicts, queue and proxy cases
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
              Compatible reserves sum 60+40+20; two deliveries with identical inputs before and after
              moving the rows check the hub minima, cargo in flight, qualities and physical balance.
              The negative changes 20 to 19, edits the native group while moving and lets otherwise
              incompatible manual picks use the same orbit; positive expectations remain unchanged.
 perf:        perf-world.lua measures the production handlers on 300 platforms on one orbit.
               One quota of 120 versus 60+40+20 on the same hubs: 150 transports, 75 reserves and 75 depots.
               Five full recipients are drained every 36 ticks for three rounds. Expected traffic for
               both layouts: 450 pods / 54000 plates, then zero pods while resting.
               Counts include stock and incoming reads at the mod boundary and real slot updates.
               In the steady windows the test reads the zero-based orbit cursor one tick after each
               slice. It compares visits with incoming reads and counts short passes with six donor plans.
               Each resting layout is saved. Consecutive --benchmark replays start with 130 plates
               per recipient and no pending delivery. One native edit raises 120 to 130 on 298 hubs
               (40 to 50 in the split group); two unlinked controls stay at 120 and exchange ten copper
               plates in one pod before the last physical quota rewrite in both replays. wholeUpdate measures
               600 complete game ticks after warm-up including
               the edit and deferred slices (mean, longest, edit tick and number above 16.67 ms).
               A separate window measures 600 settled ticks, after checking every hub at its new quota.
               The same split ZIP is also loaded with the production assignment editor issuing the change.
               Its synchronous board command, full edit tick and worst tick are reported separately.
               Saturated and idle windows: mean mod time ≤ 1 ms/tick, mean slice ≤ 2 ms,
               ≤ 5% of slices over 4 ms.
               At the end every platform gets a second assignment and is dressed into the old scheme:
               the one-time cleanup, the migration of an already cleaned map and the migration from
               the old scheme are logged as OL_PERF upgrade-cleanup, upgrade-rewrite and
               upgrade-migrate (window once). After that the first assignment of every platform is
               linked to one vanilla group, and the group check of a controller circle is timed for
               the same platforms without and with linked blocks (OL_PERF micro-recover-plain-* and
               micro-recover-linked-*).
 save-load:   Single-player Save game dialog and autosave; cold-load each ZIP and check registry, editor and
              service sections read by their markers, with no slot written after the cold load.
              The third autosave uses the pre-sum mod from git as its writer. Its additional hub has a
              former maximum of 60 and a suppressed duplicate; the reader restores 120 without editing,
              shipping exactly 95 above 25 already on board. The negative stores 19 instead of 20.
              This save also carries the 1.0.3 state (named service sections without markers, a section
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
  let saveKind: Options['saveKind'];
  let assignmentCase: Options['assignmentCase'];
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
      case '--case': {
        const value = args[++index];
        if (value !== 'shared-quotas') throw new Error('Invalid assignment case');
        assignmentCase = value;
        break;
      }
      case '--save-kind': {
        const value = args[++index];
        if (value !== 'manual' && value !== 'autosave' && value !== 'upgrade') throw new Error('Invalid save kind');
        saveKind = value;
        break;
      }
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
  if (save && suite !== 'overview-close' && suite !== 'perf') throw new Error('--save requires --suite overview-close or perf');
  if (saveKind && suite !== 'save-load') throw new Error('--save-kind requires --suite save-load');
  if (assignmentCase && suite !== 'assignments') throw new Error('--case requires --suite assignments');
  return { suite, negative, timeoutMs, help, selfTest, ...(save ? { save } : {}), ...(saveKind ? { saveKind } : {}),
    ...(assignmentCase ? { assignmentCase } : {}) };
}

function parsePerf(line: string): PerfSample | undefined {
  const match = PERF_PATTERN.exec(line);
  if (match === null) return undefined;
  const [, kind, window, ms] = match;
  if (kind === undefined || ms === undefined || window === undefined) return undefined;
  return { kind, window, ms: Number(ms) };
}

function parseCounts(line: string): { window: string; counts: PerfCounts } | undefined {
  const fields = PERF_COUNTS.exec(line);
  if (!fields?.[1]) return undefined;
  const suffix = fields[11] ?? '';
  const rotation = PERF_ROTATION.exec(suffix);
  if (suffix && !rotation) return undefined;
  return { window: fields[1], counts: {
    first: Number(fields[2]), last: Number(fields[3]), stockReads: Number(fields[4]), incomingReads: Number(fields[5]),
    slotWrites: Number(fields[6]), pods: Number(fields[7]), plates: Number(fields[8]), copper: Number(fields[9]), served: Number(fields[10]),
    ...(rotation ? { rotation: {
      first: Number(rotation[1]), next: Number(rotation[2]), passes: Number(rotation[3]), visits: Number(rotation[4]),
      short: Number(rotation[5]), shortAtCap: Number(rotation[6]), plans: Number(rotation[7]),
      incomingMismatchPasses: Number(rotation[8]), stockMismatchPasses: Number(rotation[9]),
    } } : {}),
  } };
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
function summarizePerf(samples: readonly PerfSample[], windows: readonly string[] = PERF_WINDOWS): Record<string, PerfWindow> {
  const summary: Record<string, PerfWindow> = {};
  for (const window of windows) {
    const parts: Record<string, PerfStats> = {};
    const kinds = [...new Set(samples.filter((sample) => sample.window === window).map((sample) => sample.kind))].sort();
    for (const kind of kinds) {
      parts[kind] = perfStats(samples.filter((sample) => sample.window === window && sample.kind === kind).map((sample) => sample.ms));
    }
    const tick = parts['tick'] ?? perfStats([]);
    const slice = parts['slice'] ?? perfStats([]);
    const edit = parts['group-edit'];
    const editPerTick = edit && tick.n ? edit.mean * edit.n / tick.n : 0;
    summary[window] = { parts, modPerTick: tick.mean + slice.mean / 10 + editPerTick };
  }
  return summary;
}

/** The holder probe observes the base game without the working mod. */
function scenarioMods(suite: Suite): string[] {
  return suite === 'holder' ? ['shm-ui-test-engine'] : ['shm-orbital-logistics', 'shm-ui-test-engine'];
}

/** Data-stage-safe too: native/data-final-fixes.lua still loads run-options. */
function worldOptions(runId: string, options: Options, replay?: EditReplay): string {
  if (!/^run-[A-Za-z0-9-]+$/.test(runId)) throw new Error('Invalid generated run identity');
  const mods = ['space-age', ...scenarioMods(options.suite)].map((name) => JSON.stringify(name)).join(', ');
  const perf = options.suite === 'perf' ? `perf_warmup=${PERF_EDIT_WARMUP}, perf_ticks=${PERF_EDIT_TICKS}, ` : '';
  const cases = options.assignmentCase ? 'shared_quota_cases=true, ' : '';
  const method = replay ? `perf_replay=${JSON.stringify(replay)}, ` : '';
  return `return {run_id=${JSON.stringify(runId)}, suite=${JSON.stringify(options.suite)}, restore=${options.suite === 'overview-close' && Boolean(options.save)}, negative=${options.negative}, ${perf}${method}${cases}display_scale=1, simulation_mods={${mods}}}\n`;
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
    assert.equal(parseOptions(['--suite', 'save-load', '--save-kind', 'upgrade']).saveKind, 'upgrade');
    assert.throws(() => parseOptions(['--save-kind', 'upgrade']));
    assert.throws(() => parseOptions(['--suite', 'save-load', '--save-kind', 'unknown']));
    const shared = parseOptions(['--suite', 'assignments', '--case', 'shared-quotas', '--negative']);
    assert.ok(worldOptions('run-assignments-test', shared).includes('shared_quota_cases=true'));
    assert.throws(() => parseOptions(['--suite', 'perf', '--case', 'shared-quotas']));
    assert.throws(() => parseOptions(['--case', 'unknown']));
    const replay = parseOptions(['--suite', 'perf', '--save', 'split.zip']);
    assert.ok(worldOptions('run-perf-test', replay, 'split_manual_edit').includes('perf_replay="split_manual_edit"'));
    assert.ok(worldOptions('run-perf-test', replay).includes('restore=false'));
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
  test('the paired windows count actual reads, physical writes, cargo and recipients', () => {
    assert.deepEqual(parseCounts('OL_PERF_COUNTS split_idle first=61 last=120 stock=150 incoming=150 writes=0 pods=0 plates=0 copper=0 served=0'),
      { window: 'split_idle', counts: { first: 61, last: 120, stockReads: 150, incomingReads: 150, slotWrites: 0, pods: 0, plates: 0, copper: 0, served: 0 } });
    assert.equal(parseCounts('OL_PERF_COUNTS idle first=61 last=120'), undefined);
    const measured = parseCounts('OL_PERF_COUNTS saturated first=2000 last=5599 stock=8821 incoming=8371 writes=0 pods=450 plates=54000 copper=0 served=150 '
      + 'cursor=50:21 passes=360 visits=8371 short=43 shortAtCap=43 plans=450 incomingMismatchPasses=0 stockMismatchPasses=0');
    assert.deepEqual(measured?.counts.rotation,
      { first: 50, next: 21, passes: 360, visits: 8371, short: 43, shortAtCap: 43, plans: 450, incomingMismatchPasses: 0, stockMismatchPasses: 0 });
  });
  test('the longest complete edit tick can come after the native event; fixture scans stay outside the measured window', async () => {
    const { editTicks } = await import('./perf-benchmark.mts');
    const ns = [200e6, 1e6, 2e6, 24e6, 100e6, 2e6, 3e6, 7e6, 100e6];
    const range = { warmup: 1, ticks: 3 };
    assert.deepEqual(editTicks(ns, 100, 102, range),
      { ticks: 3, meanMs: 9, maxMs: 24, maxGameTick: 103, editMs: 2, editGameTick: 102, overFrameBudget: 1,
        settled: { ticks: 3, meanMs: 4, maxMs: 7, maxGameTick: 107, overFrameBudget: 0 } });
    assert.equal(editTicks(ns.slice(1), 100, 102, range), undefined);
    assert.equal(editTicks(ns, 100, 104, range), undefined);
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
  const sourceSave = options.suite === 'perf' && options.save ? resolve(options.save) : undefined;
  const output = await mkdtemp(join(parent, `run-${sourceSave ? 'perf-replay' : options.save ? 'overview-restore' : options.suite}-`));
  const runId = basename(output);
  const mods = join(output, 'mods');
  const driver = join(mods, 'shm-ui-test-engine');
  await mkdir(mods);
  await cp(join(root, 'packages', 'ui-test-engine', 'runtime'), driver, { recursive: true });
  const orbital = join(mods, 'shm-orbital-logistics');
  if (options.suite !== 'holder') {
    const { copyLuaLibraries } = await import('../../../../tools/lib/lua-library.ts');
    await cp(join(root, 'mods', 'shm-orbital-logistics'), orbital, { recursive: true });
    await copyLuaLibraries(root, orbital, ['gui-engine']);
  }
  const world = options.suite === 'assignments' ? 'assignment' : options.suite;
  await cp(join(sources, `${world}-world.lua`), join(driver, 'control.lua'));
  if (options.suite === 'perf') await cp(join(sources, 'perf-instrument.lua'), join(driver, 'instrument-control.lua'));
  await writeFile(join(driver, 'scenarios', 'host', 'control.lua'), '');
  await writeFile(join(driver, 'run-options.lua'), worldOptions(runId, options));
  await writeFile(join(mods, 'mod-list.json'), `${JSON.stringify(await acceptanceMods(options.suite), null, 2)}\n`);
  await writeFile(join(output, 'steam_appid.txt'), `${STEAM_APP_ID}\n`);
  const config = join(output, 'config.ini');
  await writeFile(config, runConfigIniText(gameReadData(binary), output, 1));
  const scope = sourceSave ? 'Native and editor changes on one split quota save'
    : options.suite === 'holder' ? 'Vanilla logistic group probe' : 'Production assignment acceptance';
  console.log(`${scope}; ${options.suite}${options.negative ? ' (negative control)' : ''}; ${version.split('\n')[0]}`);
  console.log(`Artifacts: ${relative(root, output)}`);
  if (options.suite === 'holder') {
    const { runHolder } = await import('./holder.mts');
    return runHolder(binary, output, options.timeoutMs, options.negative, version);
  }
  if (options.suite === 'save-load' || options.suite === 'assignment-holder' || options.suite === 'overview-close') {
    if (options.suite === 'overview-close') {
      const { runOverviewClose } = await import('./overview-close.mts');
      return runOverviewClose(binary, output, options.timeoutMs, options.negative, version, options.save);
    }
    if (options.suite === 'assignment-holder') {
      const { runAssignmentHolder } = await import('./holder.mts');
      return runAssignmentHolder(binary, output, options.timeoutMs, options.negative, version);
    }
    const { runSaveLoad } = await import('./save-load.mts');
    return runSaveLoad(binary, output, options.timeoutMs, options.negative, version, options.saveKind);
  }
  const events: NativeEvent[] = [];
  const perf: PerfSample[] = [];
  const counts: Record<string, PerfCounts> = {};
  function observePerf(line: string): void {
    const sample = parsePerf(line);
    if (sample !== undefined) perf.push(sample);
    const counted = parseCounts(line);
    if (counted) counts[counted.window] = counted.counts;
    echoJournal(line);
  }
  const journal = new RunJournal();
  const feed = protocolLine(journal, runId, {
    label: 'native', phase: `the ${options.suite} suite`, observe: (event) => { events.push(event); },
  });
  const result = sourceSave ? undefined : await runProcess({
    binary,
    args: ['--config', config, '--mod-directory', mods, ...(options.suite === 'perf' ? ['--instrument-mod', 'shm-ui-test-engine'] : []),
      '--disable-audio', '--window-size', '1600x1000',
      '--load-scenario', 'shm-ui-test-engine/host'],
    cwd: output,
    timeoutMs: options.timeoutMs,
    noEventMs: NO_EVENT_TIMEOUT_MS,
    stallMs: STALL_TIMEOUT_MS,
    onLine(line, progress) {
      observePerf(line);
      if (options.suite === 'perf' && line.includes('OL_PERF_COUNTS ')) progress.activity();
      return feed(line, progress);
    },
  });
  if (result) await writeFile(join(output, 'process.log'), result.log);
  const oneTime = options.suite === 'perf' ? perf.filter((sample) => sample.window === 'once') : [];
  for (const sample of oneTime) console.log(`ONCE ${sample.kind}: ${sample.ms} ms`);
  const checks: Check[] = result ? [
    ...processChecks(result, journal),
    ...checkTrace(events, runId, {
      name: options.suite === 'assignments' ? 'orbital-assignments-production-world' : 'orbital-assignments-perf-world',
      order: ['started', 'capture:before', 'result', 'capture:after', 'complete'],
    }),
  ] : [];
  const wholeUpdate: Record<string, import('./perf-benchmark.mts').EditTicks> = {};
  if (options.suite === 'perf' && (sourceSave || (result && completedCleanly(result) && events.some(event => event.type === 'complete')))) {
    const { benchmarkEdit } = await import('./perf-benchmark.mts');
    const replays: readonly EditReplay[] = sourceSave ? ['split_edit', 'split_manual_edit'] : ['edit', 'split_edit', 'split_manual_edit'];
    const runOptionsPath = join(driver, 'run-options.lua');
    try {
      for (const name of replays) {
        await writeFile(runOptionsPath, worldOptions(runId, options, name));
        const measured = await benchmarkEdit({ binary, output, timeoutMs: options.timeoutMs, name,
          warmup: PERF_EDIT_WARMUP, ticks: PERF_EDIT_TICKS, observe: observePerf, ...(sourceSave ? { sourceSave } : {}) });
        checks.push(...measured.checks);
        if (measured.wholeUpdate) wholeUpdate[name] = measured.wholeUpdate;
      }
    } finally {
      await writeFile(runOptionsPath, worldOptions(runId, options));
    }
  }
  const windows = sourceSave ? SPLIT_REPLAY_WINDOWS : PERF_WINDOWS;
  const perfSummary = options.suite === 'perf' ? summarizePerf(perf, windows) : undefined;
  if (perfSummary !== undefined) {
    for (const window of windows) {
      const entry = perfSummary[window];
      assert.ok(entry !== undefined);
      const tick = entry.parts['tick'] ?? perfStats([]);
      const slice = entry.parts['slice'] ?? perfStats([]);
      const executions = counts[window];
      for (const [kind, stats] of Object.entries(entry.parts)) {
        console.log(`PERF ${window} ${kind}: n=${stats.n} median=${stats.median.toFixed(4)}ms mean=${stats.mean.toFixed(4)}ms max=${stats.max.toFixed(3)}ms `
          + `>1ms=${(stats.above1ms * 100).toFixed(1)}% >4ms=${(stats.above4ms * 100).toFixed(1)}%`);
      }
      checks.push({ name: `perf ${window}: handlers sampled throughout the measured window`,
        passed: executions !== undefined && tick.n === executions.last - executions.first + 1 && slice.n > 0 && 10 * slice.n === tick.n,
        detail: `tick ${tick.n}, slice ${slice.n}, interval ${executions?.first}..${executions?.last}` });
      const edit = entry.parts['group-edit'];
      if (window === 'edit' || window === 'split_edit' || window === 'split_manual_edit') {
        const method = window === 'split_manual_edit' ? 'production editor board command' : 'native logistic section change';
        checks.push({ name: `perf ${window}: measured the synchronous ${method} once`,
          passed: edit?.n === 1, detail: `${edit?.max ?? 'missing'} ms (also included in wholeUpdate)` });
        continue;
      }
      checks.push({ name: `perf ${window}: mod per game tick within ${PERF_MEAN_BUDGET_MS} ms on average`, passed: entry.modPerTick <= PERF_MEAN_BUDGET_MS,
        detail: `${entry.modPerTick.toFixed(4)} ms (tick mean ${tick.mean.toFixed(4)} + slice mean ${slice.mean.toFixed(4)} / 10)` });
      checks.push({ name: `perf ${window}: slice within ${PERF_SLICE_MEAN_BUDGET_MS} ms on average`, passed: slice.mean <= PERF_SLICE_MEAN_BUDGET_MS,
        detail: `mean ${slice.mean.toFixed(4)} ms, median ${slice.median.toFixed(4)} ms` });
      checks.push({ name: `perf ${window}: at most ${(PERF_SLICE_SLOW_SHARE * 100).toFixed(0)}% of slices over ${PERF_SLICE_BUDGET_MS} ms`,
        passed: slice.above4ms <= PERF_SLICE_SLOW_SHARE,
        detail: `${(slice.above4ms * 100).toFixed(1)}% over ${PERF_SLICE_BUDGET_MS} ms, ${(slice.above1ms * 100).toFixed(1)}% over 1 ms, max ${slice.max.toFixed(4)} ms` });
    }
    if (!sourceSave) {
      for (const [mode, expectedPods, plates, copper, served] of [
        ['saturated', 450, 54000, 0, 150], ['idle', 0, 0, 0, 0], ['edit', 1, 0, 10, 1], ['post_edit', 0, 0, 0, 0],
      ] as const) {
        const single = counts[mode], split = counts[`split_${mode}`];
        const matched = [single, split].every(run => run?.pods === expectedPods && run.plates === plates && run.copper === copper && run.served === served);
        const cost = (window: string) => perfSummary[window]?.modPerTick.toFixed(4);
        checks.push({ name: `perf ${mode}: same observed cargo workload for 120 and 60+40+20`,
          passed: matched, detail: `pods/iron/copper/recipients ${single?.pods}/${single?.plates}/${single?.copper}/${single?.served} vs `
            + `${split?.pods}/${split?.plates}/${split?.copper}/${split?.served}; stock/incoming reads ${single?.stockReads}/${single?.incomingReads} vs `
            + `${split?.stockReads}/${split?.incomingReads}; slot writes ${single?.slotWrites} vs ${split?.slotWrites}; `
            + (matched ? `mod ms/tick ${cost(mode)} vs ${cost(`split_${mode}`)}` : 'different or missing workload; timings not comparable') });
      }
    }
    for (const mode of ['edit', 'post_edit'] as const) {
      const native = counts[`split_${mode}`], editor = counts[`split_manual_${mode}`];
      const pods = mode === 'edit' ? 1 : 0;
      checks.push({ name: `perf ${mode}: same split ZIP, same physical cargo for native and editor paths`,
        passed: [native, editor].every(run => run?.pods === pods && run.plates === 0 && run.copper === 10 * pods && run.served === pods),
        detail: `native/editor pods ${native?.pods}/${editor?.pods}, copper ${native?.copper}/${editor?.copper}, `
          + `recipients ${native?.served}/${editor?.served}; stock/incoming reads ${native?.stockReads}/${native?.incomingReads} vs `
          + `${editor?.stockReads}/${editor?.incomingReads}; slot writes ${native?.slotWrites}/${editor?.slotWrites}` });
    }
  }
  for (const role of sourceSave ? [] : ['before', 'after']) {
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
    schema: 1, scope: sourceSave ? 'Native section change and production editor command on the same saved split layout' : options.suite === 'assignments'
      ? 'Assignment design acceptance: planet exchange by vanilla logistics, platform exchange by mod pods'
      : 'Equal quotas on 300 hubs: physical cargo, mod handlers and complete wholeUpdate ticks during a shared group edit',
    owner: 'ui-test-engine', context: 'ordinary-world-control', suite: options.suite, negative: options.negative,
    ...(options.assignmentCase ? { assignmentCase: options.assignmentCase } : {}),
    runId, version, platform: process.platform, arch: process.arch, passed, checks, events, perf: perfSummary,
    oneTime, ...(perfSummary ? { counts, wholeUpdate } : {}),
    ...(sourceSave ? { sourceSave } : {}),
    ...(result ? { process: { reason: result.reason, code: result.code, signal: result.signal } } : {}),
    ...(result && !completedCleanly(result) ? { diagnosis: stopDiagnosis(result, journal) } : {}),
    artifacts: { ...(sourceSave ? {} : { before: 'script-output/ui-test/before.png', after: 'script-output/ui-test/after.png', log: 'process.log' }),
      ...(perfSummary && !sourceSave ? { editLog: 'edit-benchmark.log' } : {}),
      ...(perfSummary ? { splitEditLog: 'split_edit-benchmark.log', splitEditorLog: 'split_manual_edit-benchmark.log' } : {}) },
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
