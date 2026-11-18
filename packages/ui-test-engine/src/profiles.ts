import type { LuaLibrary } from '../../../tools/lib/lua-library.ts';
import type { CaptureRole } from './capture-state.ts';

export type ScenarioName = 'counter' | 'gui-engine' | 'orbital' | 'orbital-ring' | 'orbital-depot';
export const DISPLAY_SCALES = [1, 1.25, 1.5, 2] as const;
export type DisplayScale = typeof DISPLAY_SCALES[number];
export function isDisplayScale(value: number): value is DisplayScale {
  return DISPLAY_SCALES.some((scale) => scale === value);
}
export interface Viewport { readonly width: number; readonly height: number }
export interface Point { readonly x: number; readonly y: number }
export interface Profile {
  readonly name: ScenarioName;
  readonly specSource?: string;
  readonly baselineSource?: string;
  readonly scenarioSource?: string;
  readonly scenarioDependencies?: readonly string[];
  readonly mods: readonly { readonly name: string; readonly source: string; readonly libraries?: readonly LuaLibrary[] }[];
  readonly builtins: readonly string[];
  readonly simulationMods: readonly string[];
  readonly window: string;
  readonly viewport?: Viewport;
  readonly reference?: Viewport & Point;
  readonly markers?: readonly [Point, Point];
  readonly imageCheck?: 'counter' | 'ring' | 'depot';
  readonly hideMarkers?: boolean;
  readonly order: readonly string[];
}

export const BUILTINS = ['elevated-rails', 'recycler', 'quality', 'space-age'] as const;

const orbital: Profile = {
  name: 'orbital',
  mods: [{ name: 'shm-orbital-logistics', source: 'mods/shm-orbital-logistics', libraries: ['gui-engine'] }],
  scenarioSource: 'mods/shm-orbital-logistics/tests/e2e/orbital.spec.lua',
  builtins: BUILTINS, simulationMods: ['space-age', 'shm-orbital-logistics', 'shm-ui-test-engine'],
  window: '1600x1000', viewport: { width: 1920, height: 1080 },
  reference: { x: 64, y: 48, width: 256, height: 64 },
  order: ['started', 'located:open', 'input:open', 'located:expand', 'input:expand', 'checkpoint',
    'capture:before', 'located:collapse', 'input:collapse', 'result', 'capture:after', 'complete'],
};

const PROFILES: Record<ScenarioName, Profile> = {
  counter: {
    name: 'counter',
    mods: [{ name: 'shm-ui-test-fixture', source: 'packages/ui-test-engine/fixtures/counter' }],
    specSource: 'packages/ui-test-engine/tests/e2e/counter.spec.lua',
    baselineSource: 'packages/ui-test-engine/tests/e2e/counter-baseline.spec.lua',
    builtins: [], simulationMods: ['shm-ui-test-engine', 'shm-ui-test-fixture'], window: '1280x720',
    order: [],
  },
  'gui-engine': {
    name: 'gui-engine',
    specSource: 'packages/gui-engine/tests/e2e/gui-engine.spec.lua',
    baselineSource: 'packages/gui-engine/tests/e2e/baseline.spec.lua',
    mods: [{ name: 'shm-gui-engine-examples', source: 'packages/gui-engine/fixtures/shm-gui-engine-examples', libraries: ['gui-engine'] }],
    builtins: [], simulationMods: ['shm-ui-test-engine', 'shm-gui-engine-examples'], window: '1280x720',
    viewport: { width: 640, height: 480 }, hideMarkers: true, imageCheck: 'counter',
    order: [],
  },
  orbital,
  'orbital-ring': {
    ...orbital, name: 'orbital-ring', imageCheck: 'ring',
    scenarioSource: 'mods/shm-orbital-logistics/tests/e2e/orbital-ring.spec.lua',
    scenarioDependencies: ['mods/shm-orbital-logistics/tests/e2e/orbital.spec.lua'],
    // Local calibration stays visible even when the rest of the 200% GUI
    // exceeds the desktop. This profile accepts only the planet/title ROI.
    markers: [{ x: 64, y: 0 }, { x: 768, y: 24 }],
    order: ['started', 'located:open', 'input:open', 'checkpoint', 'result',
      'capture:before', 'capture:after', 'complete'],
  },
  'orbital-depot': {
    ...orbital, name: 'orbital-depot', imageCheck: 'depot',
    scenarioSource: 'mods/shm-orbital-logistics/tests/e2e/orbital-depot.spec.lua',
    order: ['started', 'located:depot-calibration-a', 'located:depot-calibration-b',
      'located:depot-direction-anchor', 'located:depot-proxy-anchor',
      'located:open', 'input:open', 'located:expand', 'input:expand', 'checkpoint',
      'capture:before', 'located:direction', 'input:direction', 'located:proxy', 'input:proxy',
      'located:legacy-proxy', 'input:legacy-proxy', 'located:details', 'input:details',
      'result', 'capture:after', 'complete'],
  },
};

export function isScenarioName(value: string): value is ScenarioName {
  return value === 'counter' || value === 'gui-engine' || value === 'orbital' || value === 'orbital-ring' || value === 'orbital-depot';
}

export function profileFor(name: ScenarioName): Profile { return PROFILES[name]; }

export function markerPoints(viewport: Viewport): readonly [Point, Point] {
  return [{ x: 64, y: 0 }, { x: viewport.width - 24, y: viewport.height - 24 }];
}

export function modList(profile: Profile): { mods: { name: string; enabled: boolean }[] } {
  return { mods: [
    { name: 'base', enabled: true },
    ...BUILTINS.map((name) => ({ name, enabled: profile.builtins.includes(name) })),
    ...profile.mods.map(({ name }) => ({ name, enabled: true })),
    { name: 'shm-ui-test-engine', enabled: true },
  ] };
}

/** Only registry-owned ASCII names and a validated generated run identifier enter Lua. */
export function runOptions(profile: Profile, runId: string, negative: boolean, displayScale: DisplayScale = 1, capture?: {readonly role: CaptureRole; readonly nodePort: number}): string {
  if (!/^run-[A-Za-z0-9-]+$/.test(runId)) throw new Error('[profile] invalid run identifier');
  const mods = profile.simulationMods.map((name) => JSON.stringify(name)).join(', ');
  const viewport = profile.viewport === undefined ? 'nil' : `{width=${profile.viewport.width}, height=${profile.viewport.height}}`;
  const markers = profile.viewport === undefined || profile.hideMarkers ? '{}' : `{${(profile.markers ?? markerPoints(profile.viewport)).map((point) => `{x=${point.x}, y=${point.y}}`).join(',')}}`;
  const reference = profile.reference === undefined ? 'nil' : `{x=${profile.reference.x}, y=${profile.reference.y}, width=${profile.reference.width}, height=${profile.reference.height}}`;
  const bridge = capture === undefined ? '' : `capture_role=${JSON.stringify(capture.role)}, node_port=${capture.nodePort}, `;
  if (capture !== undefined && (!Number.isInteger(capture.nodePort) || capture.nodePort < 1 || capture.nodePort > 65535)) throw new Error('[profile] invalid UDP port');
  return `return {${bridge}spec=${String(profile.specSource !== undefined)}, negative=${String(negative)}, display_scale=${displayScale}, run_id=${JSON.stringify(runId)}, simulation_mods={${mods}}, viewport=${viewport}, markers=${markers}, reference=${reference}}\n`;
}
