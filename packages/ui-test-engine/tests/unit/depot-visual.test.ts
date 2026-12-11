import assert from 'node:assert/strict';
import { test } from 'node:test';

import { checkDepotImages, depotTargets, type DepotTargets } from '../../src/depot-visual.ts';
import { parseOptions } from '../../src/options.ts';
import { markerPoints, profileFor } from '../../src/profiles.ts';
import { checkTrace, type NativeEvent } from '../../src/protocol.ts';
import type { Bounds, Raster } from '../../src/visual.ts';

const viewport = { width: 960, height: 540 };
const frame: Bounds = { x: 120, y: 50, width: 700, height: 400 };
const origin = { x: 200, y: 100 };
const reference: Bounds = { x: 10, y: 10, width: 100, height: 32 };
const targets: DepotTargets = {
  direction: { x: frame.x + 100, y: frame.y + 170 },
  proxy: { x: frame.x + 230, y: frame.y + 170 },
};

function paint(image: Raster, area: Bounds, color: readonly number[]): void {
  for (let y = area.y; y < area.y + area.height; y++) {
    for (let x = area.x; x < area.x + area.width; x++) image.data.set(color, (y * image.width + x) * 4);
  }
}

function title(image: Raster, point: { readonly x: number; readonly y: number }): void {
  for (let y = 0; y < 8; y++) for (let x = 0; x < 40; x++) {
    if (x % 6 < 4 && (y === 0 || y === 7 || x % 3 === 0)) {
      paint(image, { x: origin.x + point.x + x, y: origin.y + point.y + y, width: 1, height: 1 }, [255, 230, 190, 255]);
    }
  }
}

function fixture(direction = false, proxy = false): Raster {
  const image: Raster = { width: 1500, height: 900, data: new Uint8Array(1500 * 900 * 4) };
  for (let at = 3; at < image.data.length; at += 4) image.data[at] = 255;
  const [a, b] = markerPoints(viewport);
  paint(image, { x: origin.x + a.x, y: origin.y + a.y, width: 6, height: 1 }, [255, 0, 255, 255]);
  paint(image, { x: origin.x + b.x, y: origin.y + b.y, width: 6, height: 1 }, [0, 255, 255, 255]);
  paint(image, { ...frame, x: origin.x + frame.x, y: origin.y + frame.y }, [50, 50, 50, 255]);
  paint(image, { ...reference, x: origin.x + reference.x, y: origin.y + reference.y }, [50, 50, 50, 255]);
  title(image, { x: reference.x + 12, y: reference.y + 4 });
  title(image, { x: frame.x + 12, y: frame.y + 8 });
  for (const [name, center] of Object.entries(targets)) {
    const x = origin.x + center.x, y = origin.y + center.y;
    paint(image, { x: x - 58, y: y - 16, width: 116, height: 32 }, [150, 150, 150, 255]);
    if (name === 'direction') {
      paint(image, { x: x - 36, y: y - 6, width: 8, height: 12 }, [240, 240, 240, 255]);
      paint(image, { x: x + 28, y: y - 6, width: 8, height: 12 }, [240, 240, 240, 255]);
      for (let row = -6; row <= 6; row++) {
        paint(image, { x: x + (direction ? 8 - Math.abs(row) : -8 + Math.abs(row)), y: y + row, width: 2, height: 1 }, [0, 0, 0, 255]);
      }
    } else {
      for (let letter = 0; letter < 5; letter++) {
        paint(image, { x: x - 36 + letter * 7, y: y - 5, width: 3, height: 10 }, [0, 0, 0, 255]);
      }
      paint(image, { x: x + (proxy ? 25 : 15), y: y - 5, width: 3, height: 10 }, [0, 0, 0, 255]);
    }
  }
  return image;
}

function check(before = fixture(), after = fixture(true, true), points = targets) {
  return checkDepotImages(before, after, frame, frame, viewport, reference, points);
}

function passed(name: string, before: Raster, after: Raster): boolean | undefined {
  return check(before, after).checks.find((value) => value.name === name)?.passed;
}

test('depot oracle requires production title and separate visible changes in both native button regions', () => {
  const proof = check();
  assert.ok(proof.checks.every((value) => value.passed), JSON.stringify(proof.checks));
  assert.deepEqual(proof.before.origin, origin);
  assert.ok(proof.before.crop);
});

test('each switch must visibly change; a disabled Proxy cannot borrow the direction transition', () => {
  assert.equal(passed('proxy button caption visibly changes', fixture(), fixture(true, false)), false);
  assert.equal(passed('direction button caption visibly changes', fixture(), fixture(false, true)), false);
  assert.equal(passed('direction button caption visibly changes', fixture(), fixture()), false);
  assert.equal(passed('proxy button caption visibly changes', fixture(), fixture()), false);
  const disabled = fixture(true, false);
  paint(disabled, {
    x: origin.x + targets.proxy.x - 50, y: origin.y + targets.proxy.y - 10, width: 100, height: 20,
  }, [50, 50, 50, 255]);
  assert.equal(passed('proxy button caption is visible in both PNGs', fixture(), disabled), false);
});

test('world animation, border highlights and grey background changes do not count as caption transitions', () => {
  const other = fixture();
  paint(other, { x: 0, y: 0, width: 150, height: 900 }, [200, 100, 30, 255]);
  for (const center of Object.values(targets)) {
    paint(other, { x: origin.x + center.x - 58, y: origin.y + center.y - 16, width: 116, height: 3 }, [255, 255, 255, 255]);
    const body = { x: origin.x + center.x - 50, y: origin.y + center.y - 10, width: 100, height: 20 };
    for (let y = body.y; y < body.y + body.height; y++) for (let x = body.x; x < body.x + body.width; x++) {
      const at = (y * other.width + x) * 4;
      if (other.data[at] === 150) other.data.set([180, 180, 180, 255], at);
    }
  }
  assert.equal(passed('direction button caption visibly changes', fixture(), other), false);
  assert.equal(passed('proxy button caption visibly changes', fixture(), other), false);
});

test('reference labels and changing rectangles cannot replace the production title on either PNG', () => {
  for (const missing of ['before', 'after'] as const) {
    const before = fixture(), after = fixture(true, true);
    paint(missing === 'before' ? before : after, {
      x: origin.x + frame.x, y: origin.y + frame.y, width: frame.width, height: 50,
    }, [50, 50, 50, 255]);
    assert.equal(passed('production title is rendered in both PNGs', before, after), false);
  }
  const flat = fixture(true, true);
  for (const center of Object.values(targets)) {
    paint(flat, { x: origin.x + center.x - 50, y: origin.y + center.y - 10, width: 100, height: 20 }, [255, 255, 255, 255]);
  }
  assert.equal(passed('direction button caption is visible in both PNGs', fixture(), flat), false);
  assert.equal(passed('proxy button caption is visible in both PNGs', fixture(), flat), false);
});

test('missing calibration, moved windows, clipping, foreign targets and overlapping ROIs fail', () => {
  const missing = fixture(true, true);
  const [start] = markerPoints(viewport);
  paint(missing, { x: origin.x + start.x, y: origin.y + start.y, width: 6, height: 1 }, [0, 0, 0, 255]);
  assert.ok(check(fixture(), missing).checks.some((value) => !value.passed));
  assert.ok(checkDepotImages(fixture(), fixture(true, true), frame, { ...frame, x: frame.x + 1 }, viewport, reference, targets)
    .checks.some((value) => !value.passed));
  assert.ok(checkDepotImages(fixture(), fixture(true, true), { ...frame, width: 2000 }, frame, viewport, reference, targets)
    .checks.some((value) => !value.passed));
  assert.equal(check(fixture(), fixture(true, true), { direction: { x: 50, y: 50 }, proxy: targets.proxy })
    .checks.find((value) => value.name === 'direction button caption is visible in both PNGs')?.passed, false);
  assert.equal(check(fixture(), fixture(true, true), { direction: targets.proxy, proxy: targets.proxy })
    .checks.find((value) => value.name === 'depot button ROIs are distinct')?.passed, false);
  const resized = { ...fixture(true, true), width: 900, height: 1500 };
  assert.equal(passed('image dimensions', fixture(), resized), false);
});

function located(step: string, x = 200, y = 200): NativeEvent {
  return { protocol: 1, run_id: 'run-test', tick: 20, type: 'located', step, position: { x, y } };
}

test('MapPosition targets are calibrated from two native probes, not guessed as GUI pixels', () => {
  for (const pixelsPerTile of [12, 16, 32]) for (const inset of [0, 8, 54]) {
    const proxyInset = Math.max(0, inset - 8);
    const toMap = (x: number, y: number) => ({
      x: (x - viewport.width / 2) / pixelsPerTile, y: (y - viewport.height / 2) / pixelsPerTile,
    });
    const event = (step: string, x: number, y: number) => {
      const map = toMap(x, y);
      return located(step, map.x, map.y);
    };
    const [a, b] = markerPoints(viewport);
    const events = [
      event('depot-calibration-a', a.x + 1, a.y + 1), event('depot-calibration-b', b.x + 1, b.y + 1),
      event('depot-direction-anchor', a.x + 58 - inset, a.y + 16),
      event('depot-proxy-anchor', a.x + 58 - proxyInset, a.y + 16),
      event('direction', targets.direction.x - inset, targets.direction.y),
      event('proxy', targets.proxy.x - proxyInset, targets.proxy.y),
    ];
    const actual = depotTargets(events, viewport);
    assert.ok(Math.abs(actual.direction.x - targets.direction.x) < 0.001);
    assert.ok(Math.abs(actual.direction.y - targets.direction.y) < 0.001);
    assert.ok(Math.abs(actual.proxy.x - targets.proxy.x) < 0.001);
    assert.ok(Math.abs(actual.proxy.y - targets.proxy.y) < 0.001);
    assert.ok(check(fixture(), fixture(true, true), actual).checks.every((value) => value.passed));
    assert.throws(() => depotTargets(events.slice(1), viewport), /\[image\]/);
    assert.throws(() => depotTargets([...events, events[5]!], viewport), /\[image\]/);
    assert.throws(() => depotTargets([...events.slice(0, 3), located('proxy', NaN)], viewport), /\[image\]/);
    assert.throws(() => depotTargets(events.filter((item) => item.type !== 'located' || item.step !== 'depot-direction-anchor'), viewport), /\[image\]/);
  }
  assert.throws(() => depotTargets([
    located('depot-calibration-a'), located('depot-calibration-b'), located('direction'), located('proxy'),
  ], viewport), /\[image\]/);
  assert.throws(() => depotTargets([
    located('depot-calibration-a', 0, 0), located('depot-calibration-b', 10, 1), located('direction'), located('proxy'),
  ], viewport), /\[image\]/);
});

test('orbital-v2 registers the real mod and existing protocol without weakening negative expectations', () => {
  const profile = profileFor('orbital-v2');
  assert.deepEqual(profile.mods, profileFor('orbital').mods);
  assert.deepEqual(profile.simulationMods, profileFor('orbital').simulationMods);
  assert.equal(profile.keepsContent, true);
  assert.equal(profileFor('orbital').keepsContent, undefined);
  assert.equal(parseOptions(['--scenario', 'orbital-v2', '--negative']).negative, true);
  const trace = (clicked: boolean): NativeEvent[] => profile.order.map((entry) => {
    const base = { protocol: 1 as const, run_id: 'run-test', tick: 20 };
    const [type, step] = entry.split(':');
    if (type === 'located') return { ...base, type, step: step!, position: { x: 200, y: 200 } };
    if (type === 'input') return { ...base, type, step: step!, action: 'mouse_click' };
    if (type === 'capture') return { ...base, type, role: step as 'before' | 'after' };
    if (type === 'capture-request') return { ...base, type, role: step as 'before' | 'after' };
    if (type === 'started') return { ...base, type, scenario: 'orbital-v2' };
    if (type === 'checkpoint' || type === 'result') return {
      ...base, type, frame,
      checks: [{ name: 'production supply native event', expected: true, actual: type === 'checkpoint' || clicked }],
    };
    assert.equal(type, 'complete');
    return { ...base, type: 'complete' };
  });
  assert.ok(checkTrace(trace(true), 'run-test', profile).every((value) => value.passed));
  assert.equal(checkTrace(trace(false), 'run-test', profile)
    .find((value) => value.name === 'production supply native event' && !value.passed)?.passed, false);
  assert.ok(checkTrace(trace(true).filter((event) => event.type !== 'located' || event.step !== 'supply'), 'run-test', profile)
    .some((value) => !value.passed));
});
