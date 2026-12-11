import { spawn } from 'node:child_process';
import { StringDecoder } from 'node:string_decoder';

import { fatalClassOf, type FatalLine } from './fatal-lines.ts';

export const STOP_REASONS = ['complete', 'native-error', 'fatal-line', 'protocol-error', 'no-events', 'stalled', 'timeout', 'interrupted', 'exit', 'spawn-error'] as const;
export type StopReason = typeof STOP_REASONS[number];
export const LOG_TAIL_LINES = 30;
/** The lines right after a fatal one carry its cause: stack trace, subsystem error, Lua message. */
export const FATAL_GRACE_MS = 2000;

export interface LogLine {
  readonly elapsedMs: number;
  readonly text: string;
}

export interface ProcessResult {
  readonly reason: StopReason;
  readonly code: number | null;
  readonly signal: NodeJS.Signals | null;
  readonly diagnostics: readonly string[];
  readonly log: string;
  /** Time from spawn to the stop decision, or to the natural end of the process. */
  readonly elapsedMs: number;
  /** When the run first reported protocol activity; undefined when it never did. */
  readonly firstActivityMs: number | undefined;
  /** When the run last reported protocol activity; undefined when it never did. */
  readonly lastActivityMs: number | undefined;
  /** Distinct fatal lines in order of their first appearance. */
  readonly fatalLines: readonly FatalLine[];
  /** The last lines of the journal; the complete text stays in `log`. */
  readonly logTail: readonly LogLine[];
  readonly lineCount: number;
}

/** Chunk boundaries (including UTF-8 characters) are not protocol boundaries. */
export class Lines {
  private decoder = new StringDecoder('utf8');
  private pending = '';
  private readonly consume: (line: string) => void;

  constructor(consume: (line: string) => void) { this.consume = consume; }

  push(chunk: Buffer): void {
    this.pending += this.decoder.write(chunk);
    this.drain();
  }

  finish(): void {
    this.pending += this.decoder.end();
    this.drain();
    if (this.pending !== '') this.consume(this.pending);
    this.pending = '';
  }

  private drain(): void {
    let at: number;
    while ((at = this.pending.indexOf('\n')) !== -1) {
      this.consume(this.pending.slice(0, at).replace(/\r$/, ''));
      this.pending = this.pending.slice(at + 1);
    }
  }
}

export interface LineProgress {
  /** Milliseconds since the game process was spawned. */
  readonly elapsedMs: number;
  /** Reports protocol activity: the run has reached its scenario. */
  readonly activity: () => void;
}

export interface ProcessOptions {
  readonly binary: string;
  readonly args: readonly string[];
  readonly cwd: string;
  readonly env?: NodeJS.ProcessEnv;
  readonly timeoutMs: number;
  readonly killGraceMs?: number;
  /** Stops with `no-events` when no protocol activity is reported within this time.
   * A value at or above `timeoutMs` leaves the deadline as the only bound. */
  readonly noEventMs?: number;
  /** Stops with `stalled` when protocol activity goes silent for this long after it began.
   * A value at or above `timeoutMs` leaves the deadline as the only bound. */
  readonly stallMs?: number;
  /** How long the journal is still read after a fatal line before the game is signalled. */
  readonly fatalGraceMs?: number;
  readonly onLine: (line: string, progress: LineProgress) => 'complete' | 'native-error' | undefined;
}

/** POSIX: owns its new process group, never an existing game or Steam client. */
export async function runProcess(options: ProcessOptions): Promise<ProcessResult> {
  const grouped = process.platform !== 'win32';
  const startedAt = performance.now();
  const child = spawn(options.binary, [...options.args], {
    cwd: options.cwd, env: options.env ?? process.env, stdio: ['ignore', 'pipe', 'pipe'], detached: grouped,
  });
  let reason: StopReason | undefined;
  let killer: ReturnType<typeof setTimeout> | undefined;
  let pipeDeadline: ReturnType<typeof setTimeout> | undefined;
  let hardDeadline: ReturnType<typeof setTimeout> | undefined;
  let noEventTimer: ReturnType<typeof setTimeout> | undefined;
  let stallTimer: ReturnType<typeof setTimeout> | undefined;
  let fatalTimer: ReturnType<typeof setTimeout> | undefined;
  let exited: { code: number | null; signal: NodeJS.Signals | null } | undefined;
  let finished = false;
  let resolveResult: (result: ProcessResult) => void = () => {};
  let log = '';
  let lineCount = 0;
  let stopAtMs: number | undefined;
  let firstActivityMs: number | undefined;
  let lastActivityMs: number | undefined;
  const diagnostics: string[] = [];
  const fatalLines: FatalLine[] = [];
  const logTail: LogLine[] = [];
  const grace = options.killGraceMs ?? 5000;
  const signal = (value: NodeJS.Signals): void => {
    try {
      if (grouped && child.pid !== undefined) process.kill(-child.pid, value);
      else child.kill(value);
    } catch (cause: unknown) {
      if (!(cause instanceof Error && 'code' in cause && cause.code === 'ESRCH')) {
        diagnostics.push(cause instanceof Error ? cause.message : String(cause));
      }
    }
  };
  const stop = (why: StopReason): void => {
    if (finished || reason !== undefined) return;
    // A journal cause outranks a watchdog or a plain exit: it names what happened.
    reason = fatalLines.length > 0 && (why === 'timeout' || why === 'no-events' || why === 'stalled' || why === 'exit') ? 'fatal-line' : why;
    stopAtMs = performance.now() - startedAt;
    signal('SIGTERM');
    killer = setTimeout(() => {
      signal('SIGKILL');
      child.stdout.destroy(); child.stderr.destroy();
      // A re-parented/escaped descendant may still own pipe descriptors. Never
      // rely solely on `close` after the watchdog has expired.
      hardDeadline = setTimeout(() => {
        diagnostics.push('[process] forced end of output wait');
        child.unref();
        finish(exited?.code ?? null, exited?.signal ?? null);
      }, 100);
    }, grace);
  };
  const activity = (): void => {
    const elapsedMs = performance.now() - startedAt;
    firstActivityMs ??= elapsedMs;
    lastActivityMs = elapsedMs;
    if (noEventTimer !== undefined) { clearTimeout(noEventTimer); noEventTimer = undefined; }
    const stallMs = options.stallMs;
    if (reason !== undefined || stallMs === undefined) return;
    if (stallTimer !== undefined) clearTimeout(stallTimer);
    stallTimer = setTimeout(() => stop('stalled'), stallMs);
  };
  const accept = (line: string): void => {
    const elapsedMs = performance.now() - startedAt;
    log += `${line}\n`;
    lineCount += 1;
    logTail.push({elapsedMs, text: line});
    if (logTail.length > LOG_TAIL_LINES) logTail.shift();
    const fatalClass = fatalClassOf(line);
    if (fatalClass !== undefined) {
      // Recorded even after `complete`: a fatal line during teardown still
      // fails the run, while `stop` keeps the protocol verdict that came first.
      if (!fatalLines.some((known) => known.class === fatalClass && known.line === line)) {
        fatalLines.push({class: fatalClass, line, elapsedMs});
      }
      if (fatalTimer === undefined && reason === undefined) {
        fatalTimer = setTimeout(() => stop('fatal-line'), options.fatalGraceMs ?? FATAL_GRACE_MS);
      }
    }
    try {
      const terminal = options.onLine(line, {elapsedMs, activity});
      if (terminal !== undefined) stop(terminal);
    } catch (cause: unknown) {
      diagnostics.push(cause instanceof Error ? cause.message : String(cause));
      stop('protocol-error');
    }
  };
  const stdout = new Lines(accept);
  const stderr = new Lines(accept);
  const finish = (code: number | null, exitSignal: NodeJS.Signals | null): void => {
    if (finished) return;
    stdout.finish(); stderr.finish();
    finished = true;
    resolveResult({
      reason: reason ?? (fatalLines.length > 0 ? 'fatal-line' : 'exit'), code, signal: exitSignal, diagnostics, log,
      elapsedMs: stopAtMs ?? performance.now() - startedAt, firstActivityMs, lastActivityMs, fatalLines, logTail, lineCount,
    });
  };
  child.stdout.on('data', (chunk: Buffer) => { stdout.push(chunk); });
  child.stderr.on('data', (chunk: Buffer) => { stderr.push(chunk); });
  const interrupt = (): void => stop('interrupted');
  process.once('SIGINT', interrupt);
  process.once('SIGTERM', interrupt);
  const deadline = setTimeout(() => stop('timeout'), options.timeoutMs);
  if (options.noEventMs !== undefined && options.noEventMs > 0 && options.noEventMs < options.timeoutMs) {
    noEventTimer = setTimeout(() => stop('no-events'), options.noEventMs);
  }
  try {
    return await new Promise<ProcessResult>((done) => {
      resolveResult = done;
      child.on('error', (cause: Error) => {
        reason = 'spawn-error';
        diagnostics.push(cause.message);
      });
      child.on('close', (code, exitSignal) => {
        // Closed leader pipes do not imply that descendants are gone: a child
        // with stdio=ignore can ignore SIGTERM. The leader has exited, so no
        // useful group work remains; finish cleanup before cancelling timers.
        if (grouped) signal('SIGKILL');
        finish(code, exitSignal);
      });
      child.on('exit', (code, signal) => {
        exited = { code, signal };
        // A subprocess can exit while a descendant keeps stdout/stderr alive.
        pipeDeadline = setTimeout(() => {
          diagnostics.push('[process] output pipes still open after exit');
          stop('exit');
        }, grace);
      });
    });
  } finally {
    clearTimeout(deadline);
    if (killer !== undefined) clearTimeout(killer);
    if (pipeDeadline !== undefined) clearTimeout(pipeDeadline);
    if (hardDeadline !== undefined) clearTimeout(hardDeadline);
    if (noEventTimer !== undefined) clearTimeout(noEventTimer);
    if (stallTimer !== undefined) clearTimeout(stallTimer);
    if (fatalTimer !== undefined) clearTimeout(fatalTimer);
    process.removeListener('SIGINT', interrupt);
    process.removeListener('SIGTERM', interrupt);
  }
}
