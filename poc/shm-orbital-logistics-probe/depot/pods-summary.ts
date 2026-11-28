/**
 * Aggregates the sample lines of the pods probe (depot/pods.lua). Lua cannot
 * read profiler numbers, so the probe logs one `PODS_T` line per sample and
 * the launcher turns them into min/median/max tables (pods.json).
 */

export interface PerfSample {
  readonly kind: string;
  readonly variant: string;
  readonly budget: string;
  readonly fields: Readonly<Record<string, number>>;
}

export interface Stats {
  readonly n: number;
  readonly min: number;
  readonly median: number;
  readonly max: number;
  readonly mean: number;
  /** Shares of samples strictly above the limit, 0..1. */
  readonly above1ms: number;
  readonly above4ms: number;
}

export interface PerfGroup {
  readonly key: string;
  readonly kind: string;
  readonly variant: string;
  readonly budget: string;
  readonly subset: string;
  /** Milliseconds per timed part, in log order. */
  readonly ms: Readonly<Record<string, Stats>>;
  /** Sums, means and extremes of the integer counters of the same samples. */
  readonly counters: Readonly<Record<string, number>>;
}

export interface PerfSummary {
  readonly platforms: number;
  readonly donors: number;
  readonly recipients: number;
  readonly groups: readonly PerfGroup[];
}

const HEAD = /PODS_T (\S+) (\S+) (\S+) /;
const FIELD = /([a-z_0-9]+)=(?:Duration: (\d+(?:\.\d+)?)ms|(\d+(?:\.\d+)?))(?= |$)/;
/** Log order of the probe: the main figure of each kind comes first. */
const KINDS = ['read', 'capacity', 'scan_full', 'scan_portion', 'pod', 'pass'] as const;
const VARIANTS = ['full', 'portion', 'flight'] as const;
const SUBSETS = ['all', 'full', 'idle'] as const;
/** Fields that every kind measures in milliseconds. */
const MS_FIELDS: Readonly<Record<string, readonly string[]>> = {
  read: ['both', 'contents', 'targeted'],
  capacity: ['call'],
  scan_full: ['scan'],
  scan_portion: ['scan'],
  pod: ['total', 'create', 'transfer', 'dest'],
  pass: ['total', 'cap', 'count', 'create', 'transfer', 'dest', 'read', 'contents', 'targeted', 'one'],
};
const COUNTER_FIELDS: Readonly<Record<string, readonly string[]>> = {
  read: ['entries'],
  pod: ['moved', 'reads'],
  pass: ['pods', 'busy', 'visits', 'items', 'reads', 'entries', 'inflight'],
};

/** One `PODS_T <kind> <variant> <budget> key=value ...` line, or undefined. */
export function parsePerfSample(line: string): PerfSample | undefined {
  const head = HEAD.exec(line);
  if (head === null || head[1] === undefined || head[2] === undefined || head[3] === undefined) return undefined;
  const fields: Record<string, number> = {};
  const pattern = new RegExp(FIELD.source, 'g');
  pattern.lastIndex = head.index + head[0].length;
  let match: RegExpExecArray | null;
  while ((match = pattern.exec(line)) !== null) {
    if (match[1] !== undefined) fields[match[1]] = Number(match[2] ?? match[3]);
  }
  return { kind: head[1], variant: head[2], budget: head[3], fields };
}

export function stats(values: readonly number[]): Stats {
  const empty: Stats = { n: 0, min: 0, median: 0, max: 0, mean: 0, above1ms: 0, above4ms: 0 };
  if (values.length === 0) return empty;
  const sorted = [...values].sort((a, b) => a - b);
  const middle = Math.floor(sorted.length / 2);
  const lower = sorted[middle - 1] ?? 0;
  const upper = sorted[middle] ?? 0;
  const median = sorted.length % 2 === 1 ? upper : (lower + upper) / 2;
  const sum = sorted.reduce((total, value) => total + value, 0);
  const share = (limit: number): number => sorted.filter((value) => value > limit).length / sorted.length;
  return {
    n: sorted.length, min: sorted[0] ?? 0, median, max: sorted[sorted.length - 1] ?? 0,
    mean: sum / sorted.length, above1ms: share(1), above4ms: share(4),
  };
}

function subsetsOf(sample: PerfSample): string[] {
  if (sample.kind !== 'pass') return ['all'];
  const pods = sample.fields['pods'] ?? 0;
  const subsets = ['all'];
  // `full`: the pass spent its whole budget; `idle`: it launched nothing.
  if (pods > 0 && pods === Number(sample.budget)) subsets.push('full');
  if (pods === 0) subsets.push('idle');
  return subsets;
}

/** Groups samples by kind/variant/budget/subset; the median of an even n is the mean of both middle values. */
export function summarizePerf(samples: readonly PerfSample[], platforms: number): PerfSummary {
  const donors = Math.floor(platforms / 2);
  const buckets = new Map<string, { kind: string; variant: string; budget: string; subset: string; samples: PerfSample[] }>();
  for (const sample of samples) {
    for (const subset of subsetsOf(sample)) {
      const key = `${sample.kind} ${sample.variant} ${sample.budget} ${subset}`;
      const bucket = buckets.get(key);
      if (bucket === undefined) {
        buckets.set(key, { kind: sample.kind, variant: sample.variant, budget: sample.budget, subset, samples: [sample] });
      } else {
        bucket.samples.push(sample);
      }
    }
  }
  const rank = (value: string, order: readonly string[]): number => {
    const at = order.indexOf(value);
    return at === -1 ? order.length : at;
  };
  const groups = [...buckets.values()].sort((a, b) =>
    rank(a.kind, KINDS) - rank(b.kind, KINDS) || rank(a.variant, VARIANTS) - rank(b.variant, VARIANTS)
    || Number(a.budget) - Number(b.budget) || rank(a.subset, SUBSETS) - rank(b.subset, SUBSETS));
  return {
    platforms, donors, recipients: donors,
    groups: groups.map((bucket): PerfGroup => {
      const ms: Record<string, Stats> = {};
      for (const field of MS_FIELDS[bucket.kind] ?? []) {
        if (bucket.kind === 'capacity') {
          // Every field of a capacity line is one call; they are pooled.
          ms[field] = stats(bucket.samples.flatMap((sample) => Object.keys(sample.fields).map((name) => sample.fields[name] ?? 0)));
        } else {
          ms[field] = stats(bucket.samples.map((sample) => sample.fields[field] ?? 0));
        }
      }
      const counters: Record<string, number> = {};
      for (const field of COUNTER_FIELDS[bucket.kind] ?? []) {
        const values = bucket.samples.map((sample) => sample.fields[field] ?? 0);
        const sum = values.reduce((total, value) => total + value, 0);
        counters[`${field}Sum`] = sum;
        counters[`${field}Mean`] = values.length === 0 ? 0 : sum / values.length;
        counters[`${field}Min`] = values.length === 0 ? 0 : Math.min(...values);
        counters[`${field}Max`] = values.length === 0 ? 0 : Math.max(...values);
      }
      // Milliseconds of each timed part per launched pod of the group.
      const pods = counters['podsSum'] ?? 0;
      for (const field of ['cap', 'count', 'create', 'transfer', 'dest', 'total']) {
        if (pods > 0) counters[`${field}PerPod`] = (ms[field]?.mean ?? 0) * bucket.samples.length / pods;
      }
      return {
        key: `${bucket.kind} ${bucket.variant} ${bucket.budget} ${bucket.subset}`,
        kind: bucket.kind, variant: bucket.variant, budget: bucket.budget, subset: bucket.subset, ms, counters,
      };
    }),
  };
}

/** Throughput figures of one pass group: pods per 60 game seconds of a window. */
export function throughput(group: PerfGroup, donors: number): Readonly<Record<string, number>> {
  if (group.kind !== 'pass') return {};
  const pods = group.counters['podsSum'] ?? 0;
  const busy = group.counters['busySum'] ?? 0;
  const items = group.counters['itemsSum'] ?? 0;
  return {
    podsPerSecond: pods / 60,
    podsPerSecondPerDonor: pods / 60 / donors,
    busyShare: pods + busy === 0 ? 0 : busy / (pods + busy),
    itemsPerPod: pods === 0 ? 0 : items / pods,
  };
}

function figure(value: Stats, share: boolean): string {
  const bounds = share ? ` >1ms=${(value.above1ms * 100).toFixed(1)}% >4ms=${(value.above4ms * 100).toFixed(1)}%` : '';
  return `${value.min.toFixed(3)}/${value.median.toFixed(3)}/${value.max.toFixed(3)}ms${bounds}`;
}

/** One console line per group: min/median/max of every timed part. */
export function formatPerfGroup(group: PerfGroup, donors: number): string {
  const parts = Object.entries(group.ms).map(([field, value]) =>
    `${field}=${figure(value, field === (MS_FIELDS[group.kind] ?? [])[0])}`);
  const counts = Object.entries(group.counters)
    .filter(([name]) => name.endsWith('Sum') || name === 'inflightMin' || name === 'inflightMax')
    .map(([name, value]) => `${name}=${Number.isInteger(value) ? value : value.toFixed(0)}`);
  const flow = Object.entries(throughput(group, donors)).map(([name, value]) => `${name}=${value.toFixed(3)}`);
  return `PERF ${group.key} n=${group.ms[Object.keys(group.ms)[0] ?? '']?.n ?? 0} ${parts.join(' ')} ${counts.join(' ')} ${flow.join(' ')}`;
}
