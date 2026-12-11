import assert from 'node:assert/strict';
import { test } from 'node:test';

import { PNG } from 'pngjs';

import {
  STEP_POLL_MS, STEP_TIMEOUT_MS, fileNameTyped, gameMenuVisible, runSteps, saveDialogVisible, saveGameSteps, stepFailureDetail,
  type Step, type StepClock, type XdTools,
} from '../../src/x-steps.ts';

type Rgb = readonly [number, number, number];
const GREEN: Rgb = [94, 183, 99];
const GRAY: Rgb = [143, 143, 143];
const RED: Rgb = [254, 90, 90];
const PALE: Rgb = [240, 219, 181];
const INK: Rgb = [20, 20, 20];
const WINDOW = '777';

type Paint = (fill: (x0: number, y0: number, x1: number, y1: number, rgb: Rgb) => void) => void;

/** A 1280×720 frame of a green-brown world, as the stand sees it before the menu opens. */
function frame(paint: Paint = () => {}): PNG {
  const image = new PNG({ width: 1280, height: 720 });
  for (let y = 0; y < image.height; y += 1) {
    for (let x = 0; x < image.width; x += 1) {
      const at = (y * image.width + x) * 4;
      image.data[at] = 60 + ((x * 7 + y * 3) % 40);
      image.data[at + 1] = 70 + ((x * 5 + y * 11) % 40);
      image.data[at + 2] = 25 + ((x * 13 + y) % 30);
      image.data[at + 3] = 255;
    }
  }
  const fill = (x0: number, y0: number, x1: number, y1: number, rgb: Rgb): void => {
    for (let y = y0; y <= y1; y += 1) {
      for (let x = x0; x <= x1; x += 1) {
        const at = (y * image.width + x) * 4;
        [image.data[at], image.data[at + 1], image.data[at + 2]] = rgb;
      }
    }
  };
  paint(fill);
  return image;
}

const menuFrame = (): PNG => frame((fill) => {
  fill(480, 220, 800, 268, GREEN);
  fill(480, 381, 800, 430, GRAY);
  fill(476, 500, 588, 532, RED);
});
const dialogFrame = (typed: boolean): PNG => frame((fill) => {
  fill(76, 68, 353, 93, PALE);
  fill(1157, 652, 1266, 682, GREEN);
  fill(80, 70, 80, 92, INK);
  if (typed) fill(82, 72, 166, 90, INK);
});

interface FakeClock extends StepClock {
  readonly slept: number[];
}

function fakeClock(): FakeClock {
  const state = { elapsed: 0, slept: [] as number[] };
  return {
    slept: state.slept,
    now: () => state.elapsed,
    sleep: (ms) => { state.slept.push(ms); state.elapsed += ms; },
  };
}

test('menu, dialog and typed-name frames are told apart by their anchors', () => {
  const world = frame();
  const menu = menuFrame();
  const dialog = dialogFrame(false);
  const typed = dialogFrame(true);
  assert.equal(gameMenuVisible(menu), true);
  assert.equal(gameMenuVisible(world), false);
  assert.equal(gameMenuVisible(dialog), false);
  assert.equal(saveDialogVisible(dialog), true);
  assert.equal(saveDialogVisible(typed), true);
  assert.equal(saveDialogVisible(world), false);
  assert.equal(saveDialogVisible(menu), false);
  assert.equal(fileNameTyped(typed), true);
  // Regression: typing that never reached the field left it empty apart from the caret.
  assert.equal(fileNameTyped(dialog), false);
  assert.equal(fileNameTyped(menu), false);
});

test('a frame of another size never passes and never throws', () => {
  const small = new PNG({ width: 64, height: 64 });
  assert.equal(gameMenuVisible(small), false);
  assert.equal(saveDialogVisible(small), false);
  assert.equal(fileNameTyped(small), false);
});

test('steps run in order, an effect that shows up late is waited for and the clock bounds the wait', () => {
  const clock = fakeClock();
  const order: string[] = [];
  let polls = 0;
  const steps: readonly Step[] = [
    { name: 'slow', expect: 'slow effect', act: () => { order.push('act slow'); }, verify: () => { polls += 1; return polls >= 3; } },
    { name: 'quick', expect: 'quick effect', act: () => { order.push('act quick'); }, verify: () => true },
  ];
  assert.equal(runSteps(steps, clock), undefined);
  assert.deepEqual(order, ['act slow', 'act quick']);
  assert.deepEqual(clock.slept, [STEP_POLL_MS, STEP_POLL_MS]);
});

test('a step without effect fails by name within the step timeout and later steps never run', () => {
  // Regression: a missed menu click was followed by 200 s of blind clicks.
  const clock = fakeClock();
  const acted: string[] = [];
  const steps: readonly Step[] = [
    { name: 'focus', expect: 'the window is focused', act: () => { acted.push('focus'); }, verify: () => true },
    { name: 'open-menu', expect: 'the Game menu is shown after Escape', act: () => { acted.push('open-menu'); }, verify: () => false },
    { name: 'never', expect: 'nothing', act: () => { acted.push('never'); }, verify: () => true },
  ];
  const missed = runSteps(steps, clock);
  assert.deepEqual(missed, { step: 'open-menu', detail: 'the Game menu is shown after Escape — not seen within 5 s' });
  assert.deepEqual(acted, ['focus', 'open-menu']);
  assert.ok(clock.slept.length === STEP_TIMEOUT_MS / STEP_POLL_MS, `polled ${clock.slept.length} times`);
});

test('a verification that fails to answer is polled again, and a check that never answers names its error', () => {
  const clock = fakeClock();
  let answers = 0;
  const steps: readonly Step[] = [
    { name: 'flaky', expect: 'an answer', act: () => {}, verify: () => { answers += 1; if (answers === 1) throw new Error('capture unavailable'); return true; } },
  ];
  assert.equal(runSteps(steps, clock), undefined);
  assert.equal(answers, 2);
  // Regression: a failing capture tool was reported as an effect merely "not seen".
  assert.deepEqual(runSteps([{ name: 'flaky', expect: 'an answer', act: () => {}, verify: () => { throw new Error('capture unavailable'); } }], clock),
    { step: 'flaky', detail: 'an answer — could not be checked: capture unavailable' });
});

test('a tool that fails during the action or the check is named by step and error text', () => {
  // Regression: an xdotool timeout left the run as a protocol error without the step name.
  const clock = fakeClock();
  const acted: string[] = [];
  const steps: readonly Step[] = [
    { name: 'focus-window', expect: 'focused', act: () => { acted.push('focus-window'); }, verify: () => true },
    { name: 'open-menu', expect: 'the Game menu is shown after Escape', act: () => { throw new Error('Command failed: xdotool key Escape\nspawnSync xdotool ETIMEDOUT'); }, verify: () => true },
    { name: 'never', expect: 'nothing', act: () => { acted.push('never'); }, verify: () => true },
  ];
  assert.deepEqual(runSteps(steps, clock), {
    step: 'open-menu', detail: 'open-menu: Command failed: xdotool key Escape\nspawnSync xdotool ETIMEDOUT',
  });
  assert.deepEqual(acted, ['focus-window']);
  assert.deepEqual(clock.slept, []);
});

test('a frame that cannot be captured fails the first step and no click is sent', () => {
  const clock = fakeClock();
  const calls: string[] = [];
  const tools: XdTools = {
    xdo: (...args: string[]) => { calls.push(args.join(' ')); return WINDOW; },
    frame: () => { throw new Error('import: unable to read X window image'); },
  };
  const missed = runSteps(saveGameSteps(tools, WINDOW, 'orbital-manual'), clock);
  assert.equal(missed?.step, 'capture-frame');
  assert.match(missed?.detail ?? '', /^the game window is captured at 1280×720 — could not be checked: import: unable to read X window image$/);
  assert.deepEqual(calls, []);
});

test('the failure text names a frame only when one was really saved', () => {
  const missed = { step: 'capture-frame', detail: 'the game window is captured at 1280×720 — not seen within 5 s' };
  // Regression: the check named an evidence file that was never written.
  assert.equal(stepFailureDetail(missed, undefined), missed.detail);
  assert.equal(stepFailureDetail(missed, 'manual-write-step-capture-frame.png'), `${missed.detail}; last frame: manual-write-step-capture-frame.png`);
});

type Screen = 'world' | 'menu' | 'dialog' | 'typed';

interface FakeGameOptions {
  /** xdotool calls the game does not answer. */
  readonly ignored?: readonly string[];
  /** Another window keeps the focus: xdotool reports it instead of the game window. */
  readonly foreignFocus?: boolean;
  readonly size?: { readonly width: number; readonly height: number };
}

/** xdotool and the frame of a game that answers every command, except the ignored ones. */
function fakeGame(options: FakeGameOptions = {}) {
  const ignored = options.ignored ?? [];
  const size = options.size ?? { width: 1280, height: 720 };
  let screen: Screen = 'world';
  let focused = false;
  const calls: string[] = [];
  const frames: Record<Screen, () => PNG> = { world: frame, menu: menuFrame, dialog: () => dialogFrame(false), typed: () => dialogFrame(true) };
  const tools: XdTools = {
    xdo: (...args: string[]) => {
      const call = args.join(' ');
      calls.push(call);
      if (ignored.includes(call)) return '';
      if (call === `windowfocus --sync ${WINDOW}`) focused = true;
      else if (call === 'getwindowfocus') return focused && !options.foreignFocus ? WINDOW : '999';
      else if (call === 'key Escape') screen = 'menu';
      else if (call.startsWith('mousemove')) screen = 'dialog';
      else if (call === 'type orbital-manual') screen = 'typed';
      else if (call === 'key Return') screen = 'menu';
      return '';
    },
    frame: () => (size.width === 1280 && size.height === 720 ? frames[screen]() : new PNG(size)),
  };
  return { tools, calls };
}

test('the Save game path passes when every xdotool step shows its effect', () => {
  const game = fakeGame();
  assert.equal(runSteps(saveGameSteps(game.tools, WINDOW, 'orbital-manual'), fakeClock()), undefined);
  assert.deepEqual(game.calls, [
    'windowfocus --sync 777', 'getwindowfocus',
    'key Escape',
    'mousemove --window 777 640 393 click 1',
    'key ctrl+a', 'type orbital-manual',
    'key Return',
  ]);
});

test('an unfocused window, a dropped Escape, a missed click, lost typing and a stuck dialog each fail by their own step', () => {
  const cases: readonly (readonly [FakeGameOptions, string])[] = [
    [{ foreignFocus: true }, 'focus-window'],
    [{ ignored: ['windowfocus --sync 777'] }, 'focus-window'],
    [{ ignored: ['key Escape'] }, 'open-menu'],
    [{ ignored: ['mousemove --window 777 640 393 click 1'] }, 'open-save-dialog'],
    [{ ignored: ['type orbital-manual'] }, 'type-filename'],
    [{ ignored: ['key Return'] }, 'confirm-save'],
    [{ size: { width: 640, height: 360 } }, 'capture-frame'],
  ];
  for (const [options, step] of cases) {
    const missed = runSteps(saveGameSteps(fakeGame(options).tools, WINDOW, 'orbital-manual'), fakeClock());
    assert.equal(missed?.step, step, JSON.stringify(options));
    assert.match(missed?.detail ?? '', /not seen within 5 s$/);
  }
  assert.equal(STEP_TIMEOUT_MS < 10_000, true);
});
