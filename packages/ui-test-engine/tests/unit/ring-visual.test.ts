import assert from 'node:assert/strict';
import { test } from 'node:test';

import { checkRingImages, type Bounds, type Raster } from '../../src/visual.ts';
import type { Point } from '../../src/profiles.ts';

const markers: readonly [Point, Point] = [{ x: 64, y: 0 }, { x: 768, y: 24 }];
const frame: Bounds = { x: 120, y: 100, width: 700, height: 400 };
const reference: Bounds = { x: 12, y: 10, width: 100, height: 32 };
const origin = { x: 100, y: 100 };
type Defect = 'inside' | 'old-scale' | 'shifted' | 'square' | 'filled' | 'center-fill' | 'corners' | 'missing' | 'title' | 'marker';

function paint(image: Raster, area: Bounds, color: readonly number[]): void {
  for (let y = Math.round(area.y); y < Math.round(area.y + area.height); y++) {
    for (let x = Math.round(area.x); x < Math.round(area.x + area.width); x++) image.data.set(color, (y * image.width + x) * 4);
  }
}

function fixture(scale: number, defect?: Defect, markerOffset = 0, textureShift = 0): Raster {
  const image: Raster = { width: 1900, height: 1300, data: new Uint8Array(1900 * 1300 * 4) };
  for (let at = 0; at < image.data.length; at += 4) image.data.set([50, 50, 50, 255], at);
  for (const [index, point] of markers.entries()) {
    if (index === 1 && defect === 'marker') continue;
    paint(image, { x: origin.x + point.x, y: origin.y + point.y + (index === 1 ? markerOffset : 0), width: 6 * scale, height: scale },
      index === 0 ? [255, 0, 255, 255] : [0, 255, 255, 255]);
  }
  for (const [index, point] of [
    { x: reference.x + 12 * scale, y: reference.y + 4 * scale },
    { x: frame.x + 12 * scale, y: frame.y + 8 * scale },
  ].entries()) {
    if (index === 1 && defect === 'title') continue;
    for (let y = 0; y < 8; y++) for (let x = 0; x < 40; x++) {
      if (x % 6 < 4 && (y === 0 || y === 7 || x % 3 === 0)) {
        paint(image, { x: origin.x + point.x + x * scale, y: origin.y + point.y + y * scale, width: scale, height: scale }, [255, 230, 190, 255]);
      }
    }
  }
  const center = { x: origin.x + frame.x + 320 * scale, y: origin.y + frame.y + 56 * scale };
  for (let y = Math.floor(center.y - 24 * scale); y <= Math.ceil(center.y + 24 * scale); y++) {
    for (let x = Math.floor(center.x - 24 * scale); x <= Math.ceil(center.x + 24 * scale); x++) {
      const dx = x + 0.5 - center.x, dy = y + 0.5 - center.y;
      if (Math.hypot(dx - textureShift, dy) <= 14 * scale) paint(image, { x, y, width: 1, height: 1 }, [70, 140, 180, 255]);
      if (defect === 'missing') continue;
      const shift = defect === 'shifted' ? 4 * scale : defect === 'old-scale' ? -8 * scale : 0;
      const distance = defect === 'square' ? Math.max(Math.abs(dx - shift), Math.abs(dy - shift)) : Math.hypot(dx - shift, dy - shift);
      const radius = defect === 'inside' ? 12 * scale : defect === 'old-scale' ? 14.5 : 18.125 * scale;
      if (Math.abs(distance - radius) <= 2 * scale) paint(image, { x, y, width: 1, height: 1 }, [130, 100, 75, 255]);
      const extraFill = defect === 'center-fill' && distance <= 4 * scale;
      const extraCorners = defect === 'corners' && Math.abs(dx) >= 16 * scale && Math.abs(dx) <= 18 * scale
        && Math.abs(dy) >= 16 * scale && Math.abs(dy) <= 18 * scale;
      if (extraFill || extraCorners || (defect === 'filled' ? distance <= 19 * scale : Math.abs(distance - radius) <= 1.25 * scale)) {
        paint(image, { x, y, width: 1, height: 1 }, [255, 166, 77, 255]);
      }
    }
  }
  return image;
}

function check(scale: number, defect?: Defect) {
  return checkRingImages(fixture(scale, defect), fixture(scale, defect), frame, frame, reference, scale, markers).checks;
}

test('a concentric outer ring passes at each supported rendered GUI scale', () => {
  for (const scale of [1, 1.25, 1.5, 2]) {
    const checks = check(scale);
    assert.ok(checks.every((item) => item.passed), JSON.stringify({ scale, checks }));
  }
});

test('inside, intrinsically sized, shifted, square, filled and missing rings cannot pass', () => {
  for (const scale of [1, 1.25, 1.5, 2]) for (const defect of ['inside', 'old-scale', 'shifted', 'square', 'filled', 'missing'] as const) {
    assert.ok(check(scale, defect).some((item) => !item.passed), `${scale}: ${defect}`);
  }
});

test('a correct outer ring cannot hide additional center fill or square corners', () => {
  for (const scale of [1, 1.25, 1.5, 2]) for (const defect of ['center-fill', 'corners'] as const) {
    const checks = check(scale, defect);
    assert.equal(checks.find((item) => item.name === 'before orange contour is circular and complete')?.passed, true);
    assert.equal(checks.find((item) => item.name === 'before orange pixels stay on the contour')?.passed, false);
  }
});

test('markers and a reference title do not replace the real production title', () => {
  for (const scale of [1, 1.25, 1.5, 2]) {
    assert.equal(check(scale, 'title').find((item) => item.name === 'before production title is rendered')?.passed, false);
    assert.ok(check(scale, 'marker').some((item) => !item.passed));
  }
});

test('a smaller rendered planet cannot pass merely because the requested scale says 200%', () => {
  const proof = checkRingImages(fixture(1), fixture(1), frame, frame, reference, 2, markers);
  assert.ok(proof.checks.some((item) => !item.passed));
});

test('fractional-scale glyph rounding allows one pixel, not a displaced calibration marker', () => {
  for (const offset of [-1, 1]) {
    const image = fixture(1.25, undefined, offset);
    const proof = checkRingImages(image, image, frame, frame, reference, 1.25, markers);
    assert.ok(proof.checks.every((item) => item.passed), JSON.stringify(proof.checks));
    assert.equal(proof.before.scale, 1);
  }
  for (const offset of [-2, 2]) {
    const image = fixture(1.25, undefined, offset);
    const proof = checkRingImages(image, image, frame, frame, reference, 1.25, markers);
    assert.equal(proof.checks.find((item) => item.name === 'before ring calibration')?.passed, false);
  }
});

test('a cyan pixel in another icon cannot expand the local calibration glyph', () => {
  const image = fixture(1.5);
  paint(image, { x: origin.x + frame.x + 450 * 1.5, y: origin.y + frame.y + 56 * 1.5, width: 1, height: 1 }, [0, 255, 255, 255]);
  const proof = checkRingImages(image, image, frame, frame, reference, 1.5, markers);
  assert.ok(proof.checks.every((item) => item.passed), JSON.stringify(proof.checks));
});

test('texture-mask raster rounding is bounded and cannot hide a displaced ring', () => {
  for (const [offset, expected] of [[2, true], [3, false]] as const) {
    const image = fixture(1.25, undefined, 0, offset);
    const proof = checkRingImages(image, image, frame, frame, reference, 1.25, markers);
    assert.equal(proof.checks.find((item) => item.name === 'before ring and planet are concentric')?.passed, expected);
  }
});
