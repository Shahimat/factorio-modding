import { execFileSync, spawnSync } from 'node:child_process';

import { PNG } from 'pngjs';

import type { Raster } from './visual.ts';

const FRAME_WIDTH = 1280;
const FRAME_HEIGHT = 720;
const SAVE_GAME_BUTTON = { x: 640, y: 393 };
const TYPED_TEXT_PIXELS = 150;

export const STEP_TIMEOUT_MS = 5000;
export const STEP_POLL_MS = 200;

export interface Step {
  readonly name: string;
  /** The effect the step must achieve, quoted by a failure. */
  readonly expect: string;
  readonly act: () => void;
  /** Reads the effect from the current state; polled until it holds or the step times out. */
  readonly verify: () => boolean;
}

export interface StepFailure {
  readonly step: string;
  readonly detail: string;
}

export interface StepClock {
  readonly now: () => number;
  readonly sleep: (ms: number) => void;
}

export interface XdTools {
  /** Runs xdotool on the test display and returns its trimmed output. */
  readonly xdo: (...args: string[]) => string;
  /** The current frame of the game window. */
  readonly frame: () => Raster;
}

/** Steps run in order; the first one that fails or does not show its effect in time ends the sequence by its name and cause. */
export function runSteps(steps: readonly Step[], clock: StepClock, timeoutMs = STEP_TIMEOUT_MS): StepFailure | undefined {
  for (const step of steps) {
    try {
      step.act();
    } catch (cause: unknown) {
      return { step: step.name, detail: `${step.name}: ${causeOf(cause)}` };
    }
    const deadline = clock.now() + timeoutMs;
    let detail = `${step.expect} — not seen within ${timeoutMs / 1000} s`;
    while (true) {
      try {
        if (step.verify()) break;
        detail = `${step.expect} — not seen within ${timeoutMs / 1000} s`;
      } catch (cause: unknown) {
        // A tool that fails to answer says nothing about the effect: keep polling, but keep its error for the case it never recovers.
        detail = `${step.expect} — could not be checked: ${causeOf(cause)}`;
      }
      if (clock.now() >= deadline) return { step: step.name, detail };
      clock.sleep(STEP_POLL_MS);
    }
  }
  return undefined;
}

function causeOf(cause: unknown): string {
  return cause instanceof Error ? cause.message : String(cause);
}

/** The failure text of a step; the frame is named only when one was really saved. */
export function stepFailureDetail(missed: StepFailure, frame: string | undefined): string {
  return frame === undefined ? missed.detail : `${missed.detail}; last frame: ${frame}`;
}

/** Blocks the calling thread; the stand drives xdotool synchronously from the game's log callback. */
export function blockingClock(): StepClock {
  const cell = new Int32Array(new SharedArrayBuffer(4));
  return { now: () => performance.now(), sleep: (ms) => { Atomics.wait(cell, 0, 0, ms); } };
}

/** ImageMagick `import` captures an X window: xdotool, Xvfb and the Node dependencies have no capture of their own. */
export function hasWindowCapture(): boolean {
  const probe = spawnSync('import', ['-version'], { stdio: 'ignore' });
  return probe.error === undefined && probe.status === 0;
}

export function captureWindow(window: string, env: NodeJS.ProcessEnv): PNG {
  return PNG.sync.read(execFileSync('import', ['-window', window, 'png:-'], { env, timeout: 10_000, maxBuffer: 64 * 1024 * 1024 }));
}

type ColorTest = (red: number, green: number, blue: number) => boolean;
const BUTTON_GREEN: ColorTest = (red, green, blue) => green >= 140 && red <= 150 && blue <= 130 && green >= red + 40 && green >= blue + 40;
const BUTTON_GRAY: ColorTest = (red, green, blue) => Math.max(red, green, blue) - Math.min(red, green, blue) <= 16 && red >= 100 && red <= 175;
const BUTTON_RED: ColorTest = (red, green, blue) => red >= 200 && green <= 140 && blue <= 140;
const FIELD_YELLOW: ColorTest = (red, green, blue) => red >= 225 && green >= 200 && blue >= 140 && blue <= 215 && red >= blue + 30;
const INK: ColorTest = (red, green, blue) => Math.max(red, green, blue) < 110;

function sized(image: Raster): boolean {
  return image.width === FRAME_WIDTH && image.height === FRAME_HEIGHT;
}

/** Every pixel of a small square around the point passes the test: the GUI scale 1 layout keeps anchors off the glyph edges. */
function patchIs(image: Raster, x: number, y: number, test: ColorTest): boolean {
  for (let row = y - 3; row <= y + 3; row += 1) {
    for (let column = x - 3; column <= x + 3; column += 1) {
      const at = (row * image.width + column) * 4;
      if (!test(image.data[at] ?? 0, image.data[at + 1] ?? 0, image.data[at + 2] ?? 0)) return false;
    }
  }
  return true;
}

function inkPixels(image: Raster, bounds: { x: number; y: number; width: number; height: number }): number {
  let count = 0;
  for (let row = bounds.y; row < bounds.y + bounds.height; row += 1) {
    for (let column = bounds.x; column < bounds.x + bounds.width; column += 1) {
      const at = (row * image.width + column) * 4;
      if (INK(image.data[at] ?? 0, image.data[at + 1] ?? 0, image.data[at + 2] ?? 0)) count += 1;
    }
  }
  return count;
}

/** The Factorio 2.1 Game menu: green Resume, gray Save game, red Exit. */
export function gameMenuVisible(image: Raster): boolean {
  return sized(image) && patchIs(image, 510, 244, BUTTON_GREEN) && patchIs(image, 510, 405, BUTTON_GRAY) && patchIs(image, 490, 516, BUTTON_RED);
}

/** The Save game dialog: the pale «Save as» field and the green Save button. */
export function saveDialogVisible(image: Raster): boolean {
  return sized(image) && patchIs(image, 300, 80, FIELD_YELLOW) && patchIs(image, 1172, 667, BUTTON_GREEN);
}

/** The «Save as» field holds typed text; an empty field shows only the caret. */
export function fileNameTyped(image: Raster): boolean {
  return sized(image) && patchIs(image, 300, 80, FIELD_YELLOW) && inkPixels(image, { x: 80, y: 70, width: 256, height: 23 }) >= TYPED_TEXT_PIXELS;
}

/** The manual Save game path at 1280×720 and GUI scale 1; each step is confirmed by the frame or by xdotool itself. */
export function saveGameSteps(tools: XdTools, window: string, filename: string): readonly Step[] {
  const shown = (test: (image: Raster) => boolean) => (): boolean => test(tools.frame());
  return [
    {
      name: 'capture-frame', expect: 'the game window is captured at 1280×720',
      act: () => {}, verify: shown(sized),
    },
    {
      name: 'focus-window', expect: 'the game window holds the input focus',
      act: () => { tools.xdo('windowfocus', '--sync', window); }, verify: () => tools.xdo('getwindowfocus') === window,
    },
    {
      name: 'open-menu', expect: 'the Game menu is shown after Escape',
      act: () => { tools.xdo('key', 'Escape'); }, verify: shown(gameMenuVisible),
    },
    {
      name: 'open-save-dialog', expect: 'the Save game dialog is shown after the Save game click',
      act: () => { tools.xdo('mousemove', '--window', window, String(SAVE_GAME_BUTTON.x), String(SAVE_GAME_BUTTON.y), 'click', '1'); },
      verify: shown(saveDialogVisible),
    },
    {
      name: 'type-filename', expect: `the file name "${filename}" is typed into the Save as field`,
      act: () => { tools.xdo('key', 'ctrl+a'); tools.xdo('type', filename); }, verify: shown(fileNameTyped),
    },
    {
      name: 'confirm-save', expect: 'the Save game dialog closes after Return',
      act: () => { tools.xdo('key', 'Return'); }, verify: shown((image) => sized(image) && !saveDialogVisible(image)),
    },
  ];
}
