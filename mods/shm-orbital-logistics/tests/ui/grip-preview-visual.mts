import assert from 'node:assert/strict';
import type { Point } from '../../../../packages/ui-test-engine/src/profiles.ts';
import type { Raster } from '../../../../packages/ui-test-engine/src/visual.ts';

export function offset(p: Point, x: number, y: number, scale = 1): Point {
  return {x: Math.round(p.x + x * scale), y: Math.round(p.y + y * scale)};
}

export function near(a: Point, b: Point, tolerance = 2): boolean {
  return Math.abs(a.x - b.x) <= tolerance && Math.abs(a.y - b.y) <= tolerance;
}

// The three coloured titles locate the floating card, its neighbour and the stationary window on the X display.
export function titlePixels(image: Raster, sample: {modal: Point; scale: number}) {
  const first: Record<'A' | 'B' | 'modal', Point | undefined> = {A: undefined, B: undefined, modal: undefined};
  const right = Math.min(image.width, Math.ceil(sample.modal.x + 500 * sample.scale));
  const bottom = Math.min(image.height, Math.ceil(sample.modal.y + 305 * sample.scale));
  for (let y = sample.modal.y; y < bottom; y++) {
    for (let x = sample.modal.x; x < right; x++) {
      const i = 4 * (y * image.width + x);
      const r = image.data[i] ?? 0, g = image.data[i + 1] ?? 0, b = image.data[i + 2] ?? 0;
      const key = r > 215 && g < 40 && b > 215 ? 'B' : r < 40 && g > 215 && b > 215 ? 'A'
        : r < 40 && g > 215 && b < 40 ? 'modal' : undefined;
      if (key) {
        const old = first[key];
        first[key] = old ? {x: Math.min(x, old.x), y: Math.min(y, old.y)} : {x, y};
      }
    }
  }
  const {A, B, modal} = first;
  assert(A && B && modal, `Missing visible title: ${JSON.stringify(first)}`);
  return {A, B, modal};
}
