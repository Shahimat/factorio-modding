import type { LuaLibrary } from '../../../tools/lib/lua-library.ts';
import type { CaptureRole } from './capture-state.ts';

export type ScenarioName = 'counter' | 'gui-engine' | 'orbital' | 'orbital-v2';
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
  /** @deprecated The 'ring' and 'depot' checks lost their profiles on
   * 2026-11-24 and are queued for removal as the low ticket
   * ui-engine-deprecated; only 'counter' is selected by a profile. */
  readonly imageCheck?: 'counter' | 'ring' | 'depot';
  /** The scenario edits the expanded row and leaves it expanded: the after
   * frame keeps its content, so the collapse-clears-content check is off. */
  readonly keepsContent?: boolean;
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
  // INNER asks for each screenshot when its scene is ready; OUTER serves it over the UDP bridge.
  order: ['started', 'located:open', 'input:open', 'located:expand', 'input:expand', 'checkpoint',
    'located:take-for-cross', 'input:take-for-cross', 'located:close-cross', 'input:close-cross',
    'located:reopen-cross', 'input:reopen-cross', 'located:take-for-key', 'input:take-for-key',
    'located:close-key', 'input:close-key', 'located:reopen-key', 'input:reopen-key',
    'located:q-first', 'input:q-first', 'located:hub-name', 'input:hub-name', 'located:q-remote', 'input:q-remote',
    'located:stop-click', 'input:stop-click', 'located:q-after-stop', 'input:q-after-stop',
    'located:q-release', 'input:q-release',
    'capture-request:before', 'capture:before',
    'located:collapse', 'input:collapse',
    'result', 'capture-request:after', 'capture:after', 'complete'],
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
  'orbital-v2': {
    ...orbital, name: 'orbital-v2', keepsContent: true,
    scenarioSource: 'mods/shm-orbital-logistics/tests/e2e/orbital-v2.spec.lua',
    order: ['started', 'located:open', 'input:open', 'located:expand', 'input:expand', 'checkpoint',
      'capture-request:before', 'capture:before',
      'located:add', 'input:add', 'located:reject-depot-item', 'input:reject-depot-item',
      'located:select-depot', 'input:select-depot', 'located:supply', 'input:supply',
      'located:proxy', 'input:proxy', 'located:proxy-off', 'input:proxy-off', 'located:proxy-on', 'input:proxy-on',
      'located:edit', 'input:edit', 'located:pick', 'input:pick',
      'located:kind', 'input:kind', 'located:select-first', 'input:select-first',
      'located:remove-fulgora', 'input:remove-fulgora',
      'located:source-platforms', 'input:source-platforms', 'located:source-planets', 'input:source-planets',
      'located:sink-platforms', 'input:sink-platforms', 'located:sink-either', 'input:sink-either',
      'located:amount', 'input:amount', 'located:confirm', 'input:confirm',
      'located:group', 'input:group', 'located:add-group', 'input:add-group',
      'located:off', 'input:off', 'located:on', 'input:on',
      'located:block-trash', 'input:block-trash', 'located:select-third', 'input:select-third',
      'located:remove', 'input:remove',
      'located:collapse', 'input:collapse', 'located:expand-plain', 'input:expand-plain',
      'located:add-first', 'input:add-first', 'located:planet', 'input:planet',
      'located:name', 'input:name', 'located:pick-confirm', 'input:pick-confirm',
      'located:inactive-click', 'input:inactive-click', 'located:inactive-confirm', 'input:inactive-confirm',
      'located:drag', 'input:drag', 'located:quality', 'input:quality',
      'located:quality-confirm', 'input:quality-confirm',
      'located:pipette-item', 'input:pipette-item',
      'located:pipette-planet', 'input:pipette-planet', 'located:pipette-place', 'input:pipette-place',
      'located:pipette-replace', 'input:pipette-replace',
      'located:pipette-release', 'input:pipette-release',
      'located:pipette-unknown', 'input:pipette-unknown',
      'located:reorder-collapse-plain', 'input:reorder-collapse-plain', 'located:reorder-expand', 'input:reorder-expand',
      'located:reorder-select', 'input:reorder-select', 'located:reorder-narrow', 'input:reorder-narrow',
      'located:select-trash-case', 'input:select-trash-case',
      'located:trash-physical-a', 'input:trash-physical-a', 'located:return-to-long-group', 'input:return-to-long-group',
      'result', 'capture-request:after', 'capture:after', 'complete'],
  },
};

export function isScenarioName(value: string): value is ScenarioName {
  return value === 'counter' || value === 'gui-engine' || value === 'orbital' || value === 'orbital-v2';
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

/** The screenshots INNER requests in one process, in order; a profile without `capture:before` asks only for `after`. */
export function captureRolesOf(profile: Profile): readonly CaptureRole[] {
  return profile.order.includes('capture:before') ? ['before', 'after'] : ['after'];
}

/** Only registry-owned ASCII names and a validated generated run identifier enter Lua. */
export function runOptions(profile: Profile, runId: string, negative: boolean, displayScale: DisplayScale = 1, capture?: {readonly nodePort: number; readonly roles: readonly CaptureRole[]}): string {
  if (!/^run-[A-Za-z0-9-]+$/.test(runId)) throw new Error('[profile] invalid run identifier');
  const mods = profile.simulationMods.map((name) => JSON.stringify(name)).join(', ');
  const viewport = profile.viewport === undefined ? 'nil' : `{width=${profile.viewport.width}, height=${profile.viewport.height}}`;
  const markers = profile.viewport === undefined || profile.hideMarkers ? '{}' : `{${(profile.markers ?? markerPoints(profile.viewport)).map((point) => `{x=${point.x}, y=${point.y}}`).join(',')}}`;
  const reference = profile.reference === undefined ? 'nil' : `{x=${profile.reference.x}, y=${profile.reference.y}, width=${profile.reference.width}, height=${profile.reference.height}}`;
  const quoted = capture?.roles.map((role) => JSON.stringify(role));
  const bridge = capture === undefined || quoted === undefined ? '' : quoted.length === 1
    ? `capture_role=${quoted[0]}, node_port=${capture.nodePort}, `
    : `capture_roles={${quoted.join(', ')}}, node_port=${capture.nodePort}, `;
  if (quoted !== undefined && quoted.length === 0) throw new Error('[profile] capture roles required');
  if (capture !== undefined && (!Number.isInteger(capture.nodePort) || capture.nodePort < 1 || capture.nodePort > 65535)) throw new Error('[profile] invalid UDP port');
  return `return {${bridge}spec=${String(profile.specSource !== undefined)}, negative=${String(negative)}, display_scale=${displayScale}, run_id=${JSON.stringify(runId)}, simulation_mods={${mods}}, viewport=${viewport}, markers=${markers}, reference=${reference}}\n`;
}
