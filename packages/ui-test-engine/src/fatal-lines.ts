/** Who has to act on a fatal journal line; the line itself names the concrete failure. */
export const FATAL_CLASSES = ['game-crash', 'mod-load', 'mod-handler'] as const;
export type FatalClass = typeof FATAL_CLASSES[number];

export interface FatalLine {
  readonly class: FatalClass;
  readonly line: string;
  /** Milliseconds after the game process was spawned. */
  readonly elapsedMs: number;
}

// Benign `Error` lines of healthy runs (Steam API, player data, achievements)
// are not listed: a startup crash prints its untimestamped headline first, and
// the subsystem error only follows the stack trace about a second later.
const FATAL_PATTERNS: readonly (readonly [FatalClass, RegExp])[] = [
  ['game-crash', /Factorio crashed\b|Error CrashHandler\.cpp|SDL couldn't be initialized|\bFailed to (?:create|compile|link) shader\b/],
  ['mod-load', /Error ModManager\.cpp|Mods failed to load|Failed to load mods|errored when running a required file/],
  // A mod guard line is `<PREFIX>-<KIND>-ERROR`, e.g. OL-GUI-ERROR of Orbital
  // Logistics; the rest are the game's own reports of a raised handler.
  ['mod-handler', /\b[A-Z][A-Z0-9]*(?:-[A-Z0-9]+)+-ERROR\b|Error while running event |caused a non-recoverable error|SIM-TICK consumer \S+ failed:/],
];

/** The class of a line that fails the run regardless of the events around it. */
export function fatalClassOf(line: string): FatalClass | undefined {
  for (const [fatalClass, pattern] of FATAL_PATTERNS) {
    if (pattern.test(line)) return fatalClass;
  }
  return undefined;
}
