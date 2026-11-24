/** @deprecated The orbital-depot profile that selected this oracle was
 * retired on 2026-11-24; removal is queued as the low ticket
 * ui-engine-deprecated. */
import type { Check, NativeEvent } from './protocol.ts';
import { markerPoints, type Point, type Viewport } from './profiles.ts';
import { checkWindowImages, crop, type Bounds, type Raster, type WindowProof } from './visual.ts';

/** @deprecated Together with the whole module. */
export interface DepotTargets { readonly direction: Point; readonly proxy: Point }

/** Use the actual native locator trace, not a guessed window offset or a test label.
 * @deprecated Together with the whole module. */
export function depotTargets(events: readonly NativeEvent[], viewport: Viewport): DepotTargets {
  const target = (step: string): Point => {
    const matches = events.filter((event) => event.type === 'located' && event.step === step);
    if (matches.length !== 1 || matches[0]?.type !== 'located') throw new Error(`[image] missing or ambiguous depot target: ${step}`);
    const position = matches[0].position;
    if (![position.x, position.y].every(Number.isFinite)) throw new Error('[image] invalid depot target position');
    return position;
  };
  const a = target('depot-calibration-a'), b = target('depot-calibration-b');
  const [first, last] = markerPoints(viewport);
  const sx = (last.x - first.x) / (b.x - a.x), sy = (last.y - first.y) / (b.y - a.y);
  if (![sx, sy].every((scale) => Number.isFinite(scale) && scale > 0)
    || Math.abs(sx - sy) > Math.max(sx, sy) * 0.01) throw new Error('[image] invalid native-to-GUI calibration');
  const project = (point: Point): Point => ({
    // locator.lua gives a zero-sized parent's child a one-pixel margin.
    x: first.x + 1 + (point.x - a.x) * sx, y: first.y + 1 + (point.y - a.y) * sy,
  });
  const center = (name: 'direction' | 'proxy'): Point => {
    const anchor = project(target(`depot-${name}-anchor`)), actual = project(target(name));
    // The temporary 116x32 calibration button starts at the first marker.
    // Its style/caption match the production button (asserted by the scenario).
    const dx = first.x + 58 - anchor.x, dy = first.y + 16 - anchor.y;
    if (dx < -2 || dx > 116 || Math.abs(dy) > 32) throw new Error('[image] invalid button anchor calibration');
    return { x: actual.x + dx, y: actual.y + dy };
  };
  return { direction: center('direction'), proxy: center('proxy') };
}

function inside(inner: Bounds, outer: Bounds): boolean {
  return inner.x >= outer.x && inner.y >= outer.y && inner.width > 0 && inner.height > 0
    && inner.x + inner.width <= outer.x + outer.width && inner.y + inner.height <= outer.y + outer.height;
}

/** Caption ink excludes the grey button background; both black text/arrows and
 * white platform/planet sprites count. A disabled background or solid fill is
 * not an accepted state transition. The native assertions check exact policy.
 * The dark-text bucket must sit BELOW the button face grey (62,61,62 on Linux
 * color profiles) so the face itself never floods the caption ROI. */
function ink(image: Raster): Uint8Array {
  const result = new Uint8Array(image.width * image.height);
  for (let pixel = 0; pixel < result.length; pixel++) {
    const at = pixel * 4;
    const r = image.data[at] ?? 0, g = image.data[at + 1] ?? 0, b = image.data[at + 2] ?? 0;
    const low = Math.min(r, g, b), high = Math.max(r, g, b);
    if ((image.data[at + 3] ?? 0) >= 250 && ((high <= 40 && high - low <= 24) || low >= 210)) result[pixel] = 1;
  }
  return result;
}

/** @deprecated Together with the whole module. */
export function checkDepotImages(before: Raster, after: Raster, firstFrame: Bounds, lastFrame: Bounds,
  viewport: Viewport, reference: Bounds, targets: DepotTargets): {
  checks: Check[]; before: WindowProof; after: WindowProof;
} {
  // Reuse the established viewport calibration and production-title mask.
  // Collapse/clearing are deliberately not this profile's postconditions.
  const proof = checkWindowImages(before, after, firstFrame, lastFrame, viewport, reference);
  const checks = proof.checks.filter((check) => check.name !== 'card content visibly changes'
    && check.name !== 'collapsed content area is cleared to GUI background');
  const first = proof.before, last = proof.after;
  const calibrated = first.origin !== undefined && first.scale !== undefined
    && JSON.stringify(first) === JSON.stringify(last) && JSON.stringify(firstFrame) === JSON.stringify(lastFrame)
    && before.width === after.width && before.height === after.height;
  const distinct = Math.abs(targets.direction.x - targets.proxy.x) >= 100
    || Math.abs(targets.direction.y - targets.proxy.y) >= 20;
  checks.push({ name: 'depot button ROIs are distinct', passed: distinct, detail: 'each native target has its own caption area' });
  for (const name of ['direction', 'proxy'] as const) {
    const center = targets[name];
    // The native probes plus same-style button calibration give the center
    // of the 116x32 production button. Exclude borders and hover shadows.
    const local: Bounds = { x: center.x - 50, y: center.y - 10, width: 100, height: 20 };
    const body = { x: firstFrame.x + 8, y: firstFrame.y + 96, width: firstFrame.width - 16, height: firstFrame.height - 112 };
    let visible = false, changed = 0, firstInk = 0, lastInk = 0;
    let area: Bounds | undefined;
    if (calibrated && distinct && first.origin !== undefined && first.scale !== undefined && inside(local, body)) {
      const scale = first.scale;
      area = {
        x: Math.round(first.origin.x + local.x * scale), y: Math.round(first.origin.y + local.y * scale),
        width: Math.round(local.width * scale), height: Math.round(local.height * scale),
      };
      if (inside(area, { x: 0, y: 0, width: before.width, height: before.height })) {
        const a = ink(crop(before, area)), b = ink(crop(after, area));
        for (let pixel = 0; pixel < a.length; pixel++) {
          firstInk += a[pixel] ?? 0;
          lastInk += b[pixel] ?? 0;
          if (a[pixel] !== b[pixel]) changed++;
        }
        const minimum = 12 * scale * scale;
        visible = firstInk >= minimum && lastInk >= minimum && firstInk < a.length * 0.6 && lastInk < b.length * 0.6;
      }
    }
    checks.push(
      { name: `${name} button caption is visible in both PNGs`, passed: visible, detail: `${firstInk} → ${lastInk} caption pixels; ${JSON.stringify(area)}` },
      // 8, not 12: real sprite flips (mirrored antialiased arrows) register
      // fewer ink flips than the solid black fixture arrows; every pinned
      // fixture transition and every pinned negative still separates.
      { name: `${name} button caption visibly changes`, passed: visible && changed >= 8 * (first.scale ?? 1) ** 2,
        detail: `${changed} changed caption pixels, excluding button borders and outside animation` },
    );
  }
  return { checks, before: first, after: last };
}
