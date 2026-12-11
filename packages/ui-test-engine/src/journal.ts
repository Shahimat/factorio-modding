import { fatalClassOf, type FatalLine } from './fatal-lines.ts';
import type { LogLine, ProcessOptions, ProcessResult, StopReason } from './process.ts';
import { parseEvent, type Check, type NativeEvent } from './protocol.ts';

/** Longer lines are cut in the console and in a diagnosis; `process.log` keeps them whole. */
const LINE_WIDTH = 500;

function seconds(elapsedMs: number): string {
  return (elapsedMs / 1000).toFixed(1);
}

function clip(text: string): string {
  return text.length <= LINE_WIDTH ? text : `${text.slice(0, LINE_WIDTH)}…`;
}

/** One protocol event as a human reads it; time and tick are added where it is printed. */
export function describeEvent(event: NativeEvent): string {
  const step = (event.type === 'located' || event.type === 'input') && event.step !== undefined ? ` step=${event.step}` : '';
  switch (event.type) {
    case 'started': {
      const manifest = event.tests === undefined ? '' : ` (${event.tests.length} ${event.tests.length === 1 ? 'test' : 'tests'})`;
      return `started ${event.scenario}${manifest}`;
    }
    case 'test-start': return `test-start #${event.id} ${event.name}`;
    case 'test-end': return `${event.passed ? 'PASS' : 'FAIL'} ${event.name} (${event.checks.length} assertions)${event.error === undefined ? '' : `: ${event.error}`}`;
    case 'capture-request': return `capture-request ${event.role}`;
    case 'located': return `located${step} (${event.position.x}, ${event.position.y})`;
    case 'input': return `input${step} ${event.action}`;
    case 'checkpoint': return `checkpoint (${event.checks.length} assertions)`;
    case 'result': {
      const failed = event.checks.filter((check) => !Object.is(check.actual, check.expected)).length;
      return `result (${event.checks.length} assertions, ${failed} failed)`;
    }
    case 'capture': return `capture ${event.role}`;
    case 'complete': return 'complete';
    case 'error': return `error ${event.source}: ${event.message.split('\n', 1)[0] ?? ''}`;
  }
}

export interface JournalEntry {
  /** `describeEvent` text or a marker named by the runner. */
  readonly label: string;
  readonly elapsedMs: number;
  /** Game tick of a protocol event. */
  readonly tick?: number;
  /** The scenario step the entry belongs to. */
  readonly step?: string;
  /** The step's input was already sent; absent while it was only located or has no step. */
  readonly input?: boolean;
}

export interface StepProgress {
  readonly step: string;
  readonly locatedMs: number | undefined;
  readonly inputMs: number | undefined;
}

/** Protocol activity of one game process: what happened, when, and which step was last. */
export class RunJournal {
  private readonly entries: JournalEntry[] = [];
  private readonly steps: StepProgress[] = [];

  record(entry: JournalEntry): void {
    this.entries.push(entry);
    if (entry.step === undefined) return;
    const last = this.steps.at(-1);
    const input = entry.input === true;
    if (last?.step === entry.step) {
      this.steps[this.steps.length - 1] = { ...last, inputMs: input ? entry.elapsedMs : last.inputMs };
      return;
    }
    this.steps.push({
      step: entry.step,
      locatedMs: input ? undefined : entry.elapsedMs,
      inputMs: input ? entry.elapsedMs : undefined,
    });
  }

  get events(): number { return this.entries.length; }
  get lastEvent(): JournalEntry | undefined { return this.entries.at(-1); }
  get lastStep(): StepProgress | undefined { return this.steps.at(-1); }
}

function entryOf(event: NativeEvent, elapsedMs: number): JournalEntry {
  const step = event.type === 'located' || event.type === 'input' ? event.step : undefined;
  return {
    label: describeEvent(event), elapsedMs, tick: event.tick,
    ...(step === undefined ? {} : { step }),
    ...(event.type === 'input' ? { input: true } : {}),
  };
}

export interface ProtocolFeed {
  /** Console prefix of protocol lines, e.g. `native` or the phase role. */
  readonly label: string;
  /** Names the place in the identity error of a foreign event. */
  readonly phase?: string;
  /** Runs for every accepted event after the journal, e.g. for a trace array or a UDP bridge. */
  readonly observe?: (event: NativeEvent) => void;
}

/** The `onLine` of a runner speaking the SHM_UI_TEST protocol: journal, console line and stop verdict. */
export function protocolLine(journal: RunJournal, runId: string, feed: ProtocolFeed): ProcessOptions['onLine'] {
  return (line, progress) => {
    const event = parseEvent(line);
    if (event === undefined) return undefined;
    if (event.run_id !== runId) throw new Error(`[protocol] wrong run identity${feed.phase === undefined ? '' : ` in ${feed.phase}`}`);
    const entry = entryOf(event, progress.elapsedMs);
    journal.record(entry);
    progress.activity();
    feed.observe?.(event);
    console.log(`[+${seconds(progress.elapsedMs)}s] ${feed.label}: ${clip(entry.label)} (tick ${event.tick})`);
    if (event.type === 'error') return 'native-error';
    return event.type === 'complete' ? 'complete' : undefined;
  };
}

export interface StopDiagnosis {
  readonly reason: StopReason;
  readonly code: number | null;
  readonly signal: NodeJS.Signals | null;
  readonly elapsedMs: number;
  readonly events: number;
  readonly firstEventMs: number | undefined;
  readonly lastActivityMs: number | undefined;
  readonly lastEvent: JournalEntry | undefined;
  readonly lastStep: StepProgress | undefined;
  readonly fatalLines: readonly FatalLine[];
  readonly logTail: readonly LogLine[];
  readonly lineCount: number;
}

export function stopDiagnosis(result: ProcessResult, journal: RunJournal = new RunJournal()): StopDiagnosis {
  return {
    reason: result.reason, code: result.code, signal: result.signal, elapsedMs: result.elapsedMs,
    events: journal.events, firstEventMs: result.firstActivityMs, lastActivityMs: result.lastActivityMs,
    lastEvent: journal.lastEvent, lastStep: journal.lastStep,
    fatalLines: result.fatalLines, logTail: result.logTail, lineCount: result.lineCount,
  };
}

function stepText(step: StepProgress): string {
  const parts = [
    step.locatedMs === undefined ? undefined : `located +${seconds(step.locatedMs)}s`,
    step.inputMs === undefined ? 'input not sent' : `${step.locatedMs === undefined ? 'done' : 'input'} +${seconds(step.inputMs)}s`,
  ];
  return `${step.step} (${parts.filter((part) => part !== undefined).join(', ')})`;
}

/** Why and where the process stopped; `facts` extend the outcome line, e.g. the artifact name. */
export function describeStop(diagnosis: StopDiagnosis, facts: readonly string[] = []): string {
  const last = diagnosis.lastEvent;
  const silent = diagnosis.reason === 'stalled' && diagnosis.lastActivityMs !== undefined
    ? `, silent for ${seconds(diagnosis.elapsedMs - diagnosis.lastActivityMs)} s` : '';
  const activity = diagnosis.events === 0
    ? 'protocol events: 0 — the scenario was never reached'
    : `protocol events: ${diagnosis.events} (first at +${seconds(diagnosis.firstEventMs ?? 0)}s, last at +${seconds(diagnosis.lastActivityMs ?? 0)}s${silent})`;
  const step = diagnosis.lastStep;
  const lines = [
    `${diagnosis.reason}; code=${diagnosis.code}; signal=${diagnosis.signal}${facts.map((fact) => `; ${fact}`).join('')}`,
    `elapsed ${seconds(diagnosis.elapsedMs)} s; ${activity}; last step: ${step === undefined ? 'none' : stepText(step)}; `
      + `last event: ${last === undefined ? 'none' : `${clip(last.label)} (+${seconds(last.elapsedMs)}s${last.tick === undefined ? '' : `, tick ${last.tick}`})`}`,
  ];
  if (diagnosis.fatalLines.length > 0) {
    lines.push('fatal journal lines:');
    for (const fatal of diagnosis.fatalLines) lines.push(`  [${fatal.class}] +${seconds(fatal.elapsedMs)}s ${clip(fatal.line)}`);
  }
  if (diagnosis.logTail.length > 0) {
    lines.push(`log tail (last ${diagnosis.logTail.length} of ${diagnosis.lineCount} lines; a fatal line ends with ← its class):`);
    for (const line of diagnosis.logTail) {
      const fatalClass = fatalClassOf(line.text);
      lines.push(`  +${seconds(line.elapsedMs)}s ${clip(line.text)}${fatalClass === undefined ? '' : ` ← ${fatalClass}`}`);
    }
  }
  return lines.join('\n');
}

/** The process ended by its own protocol verdict. */
export function completedCleanly(result: ProcessResult): boolean {
  return result.reason === 'complete' && (result.code === 0 || result.signal === 'SIGTERM');
}

/** Nothing is left to report after the verdict: a fatal journal line fails a run even after `complete`, as does a process diagnostic. */
export function noComplaints(result: ProcessResult): boolean {
  return result.fatalLines.length === 0 && result.diagnostics.length === 0;
}

/** Process checks of every launcher: an abnormal stop carries its whole diagnosis in the detail. */
export function processChecks(result: ProcessResult, journal?: RunJournal): Check[] {
  const passed = completedCleanly(result) && result.fatalLines.length === 0;
  const fatalChecks = [...new Set(result.fatalLines.map((line) => line.class))].map((fatalClass): Check => ({
    name: `fatal journal line [${fatalClass}]`, passed: false,
    detail: result.fatalLines.filter((line) => line.class === fatalClass).map((line) => clip(line.line)).join('\n'),
  }));
  return [
    {
      name: 'process completed', passed,
      detail: passed ? `${result.reason}; code=${result.code}; signal=${result.signal}` : describeStop(stopDiagnosis(result, journal)),
    },
    ...fatalChecks,
    ...result.diagnostics.map((detail): Check => ({ name: 'process diagnostic', passed: false, detail })),
  ];
}
