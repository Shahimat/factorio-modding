import { writeFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';

import { noComplaints } from '../../../../packages/ui-test-engine/src/journal.ts';
import { runProcess } from '../../../../packages/ui-test-engine/src/process.ts';
import type { Check } from '../../../../packages/ui-test-engine/src/protocol.ts';

interface EditWindow {
  readonly warmup: number;
  readonly ticks: number;
}

interface TickStats {
  readonly ticks: number;
  readonly meanMs: number;
  readonly maxMs: number;
  readonly maxGameTick: number;
  readonly overFrameBudget: number;
}

export interface EditTicks extends TickStats {
  readonly editMs: number;
  readonly editGameTick: number;
  readonly settled: TickStats;
}

const FRAME_MS = 1000 / 60;

function tickStats(samples: readonly number[], firstTick: number): TickStats {
  const maxMs = Math.max(...samples);
  return {
    ticks: samples.length, meanMs: samples.reduce((sum, ms) => sum + ms, 0) / samples.length,
    maxMs, maxGameTick: firstTick + samples.indexOf(maxMs), overFrameBudget: samples.filter(ms => ms > FRAME_MS).length,
  };
}

export function editTicks(durationsNs: readonly number[], firstTick: number, editTick: number, window: EditWindow): EditTicks | undefined {
  const { warmup, ticks } = window;
  const end = warmup + ticks;
  const offset = editTick - firstTick;
  // The hub scans between the two windows and after the second window are outside both measurements.
  if (ticks <= 0 || durationsNs.length !== end + ticks + 2 || offset < warmup || offset >= end) return undefined;
  const samples = durationsNs.slice(warmup, end).map(ns => ns / 1e6);
  const settled = durationsNs.slice(end + 1, end + 1 + ticks).map(ns => ns / 1e6);
  const editMs = samples[offset - warmup];
  if (editMs === undefined) return undefined;
  return {
    ...tickStats(samples, firstTick + warmup), editMs, editGameTick: editTick,
    settled: tickStats(settled, firstTick + end + 1),
  };
}

export type EditReplay = 'edit' | 'split_edit' | 'split_manual_edit';

interface BenchmarkOptions extends EditWindow {
  readonly binary: string;
  readonly output: string;
  readonly name: EditReplay;
  readonly sourceSave?: string;
  readonly timeoutMs: number;
  readonly observe: (line: string) => void;
}

export async function benchmarkEdit(options: BenchmarkOptions): Promise<{ checks: Check[]; wholeUpdate?: EditTicks }> {
  const { binary, output, name, timeoutMs, warmup, ticks, observe } = options;
  const save = options.sourceSave ?? `saves/_autosave-orbital-${name === 'edit' ? 'edit' : 'split_edit'}.zip`;
  const log = `${name}-benchmark.log`;
  const durations: number[] = [];
  const failures: string[] = [];
  const rewrites = new Map<number, { hubs: number; slots: number }>();
  let first: number | undefined, edit: number | undefined;
  let verified = false, order = true;
  const result = await runProcess({
    binary, cwd: output, timeoutMs,
    args: ['--config', join(output, 'config.ini'), '--mod-directory', join(output, 'mods'),
      '--instrument-mod', 'shm-ui-test-engine', '--benchmark', resolve(output, save),
      '--benchmark-runs', '1', '--benchmark-ticks', String(warmup + 2 * ticks + 2), '--benchmark-verbose', 'wholeUpdate'],
    onLine(line) {
      observe(line);
      const start = /OL_PERF_BENCH (\w+) first=(\d+)$/.exec(line);
      if (start?.[1] === name) first = Number(start[2]);
      const changed = /OL_PERF group-edit (\w+) total=Duration: [\d.]+ms tick=(\d+)$/.exec(line);
      if (changed?.[1] === name) edit = Number(changed[2]);
      const writes = /OL_PERF_EDIT_WRITES (\w+) tick=(\d+) hubs=(\d+) slots=(\d+)$/.exec(line);
      if (writes?.[1] === name) rewrites.set(Number(writes[2]), { hubs: Number(writes[3]), slots: Number(writes[4]) });
      if (line.endsWith(`OL_PERF_BENCH ${name} verified`)) verified = true;
      const failure = line.indexOf(`OL_PERF_BENCH ${name} failed: `);
      if (failure >= 0) failures.push(line.slice(failure));
      const row = /^t(\d+),(\d+),?$/.exec(line);
      if (row) {
        order &&= Number(row[1]) === durations.length;
        durations.push(Number(row[2]));
      }
      return undefined;
    },
  });
  await writeFile(join(output, log), result.log);
  const wholeUpdate = order && first !== undefined && edit !== undefined ? editTicks(durations, first, edit, options) : undefined;
  const clean = result.reason === 'exit' && result.code === 0 && noComplaints(result);
  const peakWrites = wholeUpdate && rewrites.get(wholeUpdate.maxGameTick);
  const checks: Check[] = [{
    name: `perf ${name}: cold replay of ${save} changed the linked hubs and preserved the two unlinked controls`,
    passed: clean && verified,
    detail: [`${result.reason} (code ${result.code}); verified=${verified}`, ...failures, log].join('; '),
  }];
  checks.push({
    name: `perf ${name}: complete wholeUpdate series across the edit and its deferred work`,
    passed: wholeUpdate !== undefined,
    detail: wholeUpdate === undefined
      ? `${durations.length} ticks including warm-up and verification; first=${first}, edit=${edit}`
      : `${ticks} ticks: mean ${wholeUpdate.meanMs.toFixed(3)} ms, max ${wholeUpdate.maxMs.toFixed(3)} ms `
        + `on tick ${wholeUpdate.maxGameTick}, edit ${wholeUpdate.editMs.toFixed(3)} ms on tick ${wholeUpdate.editGameTick}; `
        + `${wholeUpdate.overFrameBudget} over ${FRAME_MS.toFixed(2)} ms; writes on ${rewrites.size} distinct ticks, `
        + `${peakWrites?.slots ?? 0} slots on ${peakWrites?.hubs ?? 0} hubs during the peak; subsequent ${ticks} ticks: `
        + `mean ${wholeUpdate.settled.meanMs.toFixed(3)}, max ${wholeUpdate.settled.maxMs.toFixed(3)} ms `
        + `on tick ${wholeUpdate.settled.maxGameTick}, ${wholeUpdate.settled.overFrameBudget} over ${FRAME_MS.toFixed(2)} ms`,
  });
  return wholeUpdate === undefined ? { checks } : { checks, wholeUpdate };
}
