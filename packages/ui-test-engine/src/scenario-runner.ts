import type { CaptureRole } from './capture-state.ts';
import { RunJournal, processChecks, protocolLine } from './journal.ts';
import { runProcess, type ProcessResult } from './process.ts';
import type { Check, NativeEvent } from './protocol.ts';
import { openCaptureBridge } from './udp-bridge.ts';

export interface ScenarioGame {
  readonly binary: string;
  readonly cwd: string;
  /** Arguments of the staged profile; the bridge appends its own UDP flag. */
  readonly args: readonly string[];
}

export interface ScenarioLimits {
  readonly timeoutMs: number;
  readonly noEventMs: number;
  readonly stallMs: number;
}

export interface ScenarioRun {
  readonly process: ProcessResult;
  readonly events: readonly NativeEvent[];
  /** Process checks followed by the transport errors of the bridge. */
  readonly checks: readonly Check[];
  readonly journal: RunJournal;
}

/** One game process of a scenario profile: INNER requests every screenshot, OUTER serves it over the UDP bridge. */
export async function runScenarioGame(runId: string, roles: readonly CaptureRole[], limits: ScenarioLimits,
  stage: (nodePort: number) => Promise<ScenarioGame>, openBridge: typeof openCaptureBridge = openCaptureBridge): Promise<ScenarioRun> {
  const bridge = await openBridge(runId, roles);
  const journal = new RunJournal();
  const events: NativeEvent[] = [];
  try {
    const game = await stage(bridge.nodePort);
    const process = await runProcess({
      binary: game.binary, cwd: game.cwd, args: [...game.args, '--enable-lua-udp', String(bridge.gamePort)],
      timeoutMs: limits.timeoutMs, noEventMs: limits.noEventMs, stallMs: limits.stallMs,
      onLine: protocolLine(journal, runId, {label: 'native', observe: (event) => { events.push(event); bridge.observe(event); }}),
    });
    return {
      process, events, journal,
      checks: [
        ...processChecks(process, journal),
        ...[...bridge.errors].map((detail): Check => ({name: 'UDP transport', passed: false, detail})),
      ],
    };
  } finally {
    await bridge.close();
  }
}
