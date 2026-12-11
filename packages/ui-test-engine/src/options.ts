import { isDisplayScale, isScenarioName, type DisplayScale, type ScenarioName } from './profiles.ts';

/** Healthy runs report their first protocol event within 8–45 s; the threshold keeps a ≥ 2× margin for slower machines. */
export const NO_EVENT_TIMEOUT_MS = 90_000;
/** The longest silence inside a healthy run is 22 s; the slowest simulation the deadlines accept stays under 15 s. */
export const STALL_TIMEOUT_MS = 60_000;

export interface Options {
  readonly scenario: ScenarioName;
  readonly negative: boolean;
  readonly displayScale: DisplayScale;
  readonly timeoutMs: number;
  readonly noEventTimeoutMs: number;
  readonly stallTimeoutMs: number;
  readonly help: boolean;
}

export const USAGE = 'npm run test:ui:poc -- [--scenario counter|gui-engine|orbital|orbital-v2] [--display-scale 1|1.25|1.5|2] [--negative] [--timeout <seconds>] [--no-event-timeout <seconds>] [--stall-timeout <seconds>]';

function seconds(flag: string, value: string | undefined): number {
  if (value === undefined || !/^\d+$/.test(value) || Number(value) < 1 || Number(value) > 600) {
    throw new Error(`[arguments] ${flag} requires 1–600 seconds`);
  }
  return Number(value) * 1000;
}

export function parseOptions(args: readonly string[]): Options {
  let negative = false;
  let displayScale: DisplayScale = 1;
  let scenario: ScenarioName = 'counter';
  let timeoutMs = 90_000;
  let noEventTimeoutMs = NO_EVENT_TIMEOUT_MS;
  let stallTimeoutMs = STALL_TIMEOUT_MS;
  let help = false;
  const seen = new Set<string>();
  for (let i = 0; i < args.length; i += 1) {
    const arg = args[i] ?? '';
    if (seen.has(arg)) throw new Error(`[arguments] repeated ${arg}`);
    seen.add(arg);
    if (arg === '--negative') negative = true;
    else if (arg === '--help') help = true;
    else if (arg === '--scenario') {
      const value = args[++i] ?? '';
      if (!isScenarioName(value)) throw new Error('[arguments] unknown scenario');
      scenario = value;
    }
    else if (arg === '--display-scale') {
      const value = Number(args[++i]);
      if (!isDisplayScale(value)) throw new Error('[arguments] --display-scale requires 1, 1.25, 1.5 or 2');
      displayScale = value;
    }
    else if (arg === '--timeout') timeoutMs = seconds(arg, args[++i]);
    else if (arg === '--no-event-timeout') noEventTimeoutMs = seconds(arg, args[++i]);
    else if (arg === '--stall-timeout') stallTimeoutMs = seconds(arg, args[++i]);
    else throw new Error(`[arguments] unknown ${arg}; ${USAGE}`);
  }
  return { scenario, negative, displayScale, timeoutMs, noEventTimeoutMs, stallTimeoutMs, help };
}

export function gameVersion(text: string): string {
  const version = /^Version: (2\.1\.\d+)\b/m.exec(text)?.[1];
  if (version === undefined) throw new Error('[version] Factorio 2.1 is required');
  return version;
}
