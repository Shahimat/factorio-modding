import { CaptureSequence, type CaptureRole } from './capture-state.ts';

export interface Check {
  readonly name: string;
  readonly passed: boolean;
  readonly detail: string;
}

type Scalar = string | number | boolean | null;
interface Assertion {
  readonly name: string;
  readonly actual: Scalar;
  readonly expected: Scalar;
}
interface Envelope {
  readonly protocol: 1;
  readonly run_id: string;
  readonly tick: number;
}
export interface GuiFrame { readonly x: number; readonly y: number; readonly width: number; readonly height: number }
export interface TestResult {
  readonly id: string;
  readonly name: string;
  readonly passed: boolean;
  readonly checks: readonly Check[];
  readonly duration: number;
  readonly error?: string;
}

export type NativeEvent = Envelope & (
  | { readonly type: 'started'; readonly scenario: string; readonly tests?: readonly string[] }
  | { readonly type: 'test-start'; readonly id: string; readonly name: string }
  | ({ readonly type: 'test-end' } & TestResult)
  | { readonly type: 'capture-request'; readonly role: CaptureRole }
  | { readonly type: 'located'; readonly position: { readonly x: number; readonly y: number }; readonly step?: string }
  | { readonly type: 'input'; readonly action: 'mouse_click' | 'mouse_drag' | 'control'; readonly step?: string }
  | { readonly type: 'result'; readonly checks: readonly Assertion[]; readonly frame?: GuiFrame }
  | { readonly type: 'checkpoint'; readonly checks: readonly Assertion[]; readonly frame: GuiFrame }
  | { readonly type: 'capture'; readonly role: 'before' | 'after' }
  | { readonly type: 'complete' }
  | { readonly type: 'error'; readonly source: string; readonly message: string }
);

function record(value: unknown): Record<string, unknown> {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    throw new Error('[protocol] expected object');
  }
  return value as Record<string, unknown>;
}

function text(value: unknown): string {
  if (typeof value !== 'string' || value.length === 0) throw new Error('[protocol] expected nonempty text');
  return value;
}

function number(value: unknown): number {
  if (typeof value !== 'number' || !Number.isFinite(value)) throw new Error('[protocol] expected finite number');
  return value;
}

function scalar(value: unknown): Scalar {
  if (value === null || typeof value === 'string' || typeof value === 'boolean') return value;
  return number(value);
}

function boolean(value: unknown): boolean {
  if (typeof value !== 'boolean') throw new Error('[protocol] expected boolean');
  return value;
}

function frameOf(raw: unknown): GuiFrame {
  const value = record(raw);
  const frame = { x: number(value['x']), y: number(value['y']), width: number(value['width']), height: number(value['height']) };
  if (frame.width <= 0 || frame.height <= 0) throw new Error('[protocol] invalid GUI frame');
  return frame;
}

/** Only complete newline-delimited Factorio log lines enter this parser. */
export function parseEvent(line: string): NativeEvent | undefined {
  const marker = 'SHM_UI_TEST ';
  const at = line.indexOf(marker);
  if (at === -1) return undefined;
  let parsed: unknown;
  try { parsed = JSON.parse(line.slice(at + marker.length)); }
  catch { throw new Error('[protocol] malformed JSON'); }
  const value = record(parsed);
  if (value['protocol'] !== 1) throw new Error('[protocol] unsupported version');
  const envelope: Envelope = { protocol: 1, run_id: text(value['run_id']), tick: number(value['tick']) };
  const type = value['type'];
  const step = value['step'] === undefined ? {} : { step: text(value['step']) };
  switch (type) {
    case 'started': {
      if (value['tests'] === undefined) return { ...envelope, type, scenario: text(value['scenario']) };
      if (!Array.isArray(value['tests']) || value['tests'].length === 0) throw new Error('[protocol] empty test manifest');
      const tests = value['tests'].map(text);
      if (new Set(tests).size !== tests.length) throw new Error('[protocol] duplicate test title');
      return { ...envelope, type, scenario: text(value['scenario']), tests };
    }
    case 'test-start': return { ...envelope, type, id: text(value['id']), name: text(value['name']) };
    case 'test-end': {
      if (!Array.isArray(value['checks'])) throw new Error('[protocol] test checks must be an array');
      const checks = value['checks'].map((raw: unknown): Check => {
        const check = record(raw);
        return { name: text(check['name']), passed: boolean(check['passed']), detail: text(check['detail']) };
      });
      const duration = number(value['duration']);
      if (duration < 0 || !Number.isInteger(duration)) throw new Error('[protocol] invalid test duration');
      const error = value['error'] === undefined ? {} : { error: text(value['error']) };
      const passed = boolean(value['passed']);
      if (passed && (checks.length === 0 || checks.some((check) => !check.passed) || error.error !== undefined)) {
        throw new Error('[protocol] inconsistent passing test');
      }
      if (!passed && checks.every((check) => check.passed) && error.error === undefined) throw new Error('[protocol] failed test needs a diagnostic');
      return { ...envelope, type, id: text(value['id']), name: text(value['name']), checks, duration, passed, ...error };
    }
    case 'located': {
      const point = record(value['position']);
      return { ...envelope, type, ...step, position: { x: number(point['x']), y: number(point['y']) } };
    }
    case 'input': {
      const action = value['action'];
      if (action !== 'mouse_click' && action !== 'mouse_drag' && action !== 'control') throw new Error('[protocol] unsupported input');
      return { ...envelope, type, ...step, action };
    }
    case 'checkpoint':
    case 'result': {
      const checks = value['checks'];
      if (!Array.isArray(checks) || checks.length === 0) throw new Error('[protocol] empty assertions');
      const assertions = checks.map((item: unknown): Assertion => {
        const check = record(item);
        return { name: text(check['name']), actual: scalar(check['actual']), expected: scalar(check['expected']) };
      });
      if (new Set(assertions.map((item) => item.name)).size !== assertions.length) {
        throw new Error('[protocol] duplicate assertion');
      }
      if (type === 'checkpoint') return { ...envelope, type, checks: assertions, frame: frameOf(value['frame']) };
      const frame = value['frame'] === undefined ? {} : { frame: frameOf(value['frame']) };
      return { ...envelope, type, checks: assertions, ...frame };
    }
    case 'capture-request':
    case 'capture':
      if (value['role'] !== 'before' && value['role'] !== 'after') throw new Error('[protocol] invalid capture');
      return { ...envelope, type, role: value['role'] };
    case 'complete': return { ...envelope, type };
    case 'error': return { ...envelope, type, source: text(value['source']), message: text(value['message']) };
    default: throw new Error('[protocol] unknown event');
  }
}

/** One capture per process; the world is held until Node confirms result + writer. */
export function checkTerminalTrace(events: readonly NativeEvent[], runId: string, scenario: string, role: CaptureRole, specs: boolean): Check[] {
  const first = events[0];
  const manifest = first?.type === 'started' ? first.tests : undefined;
  let valid = first?.type === 'started' && (!specs || manifest !== undefined);
  let active: {id: string; name: string} | undefined;
  let count = 0;
  let requested = false;
  let captured = false;
  let result = false;
  let complete = false;
  const located = new Set<string>();
  const inputs = new Set<string>();
  const checks: Check[] = [];
  const sequence = new CaptureSequence(runId, role);
  for (const [index, event] of events.entries()) {
    try { sequence.accept(event); } catch { valid = false; }
    if (complete) valid = false;
    switch (event.type) {
      case 'started': if (index !== 0) valid = false; break;
      case 'test-start':
        if (!specs || active !== undefined || requested || result || event.id !== String(count + 1) || event.name !== manifest?.[count]) valid = false;
        active = {id: event.id, name: event.name};
        break;
      case 'test-end':
        if (!specs || active?.id !== event.id || active.name !== event.name) valid = false;
        active = undefined;
        count++;
        checks.push({name: `test ${event.name}`, passed: event.passed, detail: event.error ?? `${event.checks.length} assertions; ${event.duration} ticks`});
        break;
      case 'located':
        if (requested || result || (specs && active === undefined)) valid = false;
        if (specs && (event.step === undefined || !event.step.startsWith(`${active?.id}:`))) valid = false;
        if (located.has(event.step ?? 'click')) valid = false;
        located.add(event.step ?? 'click');
        break;
      case 'input':
        if (requested || result || (specs && active === undefined) || !located.has(event.step ?? 'click') || inputs.has(event.step ?? 'click')) valid = false;
        if (specs && (event.step === undefined || !event.step.startsWith(`${active?.id}:`))) valid = false;
        inputs.add(event.step ?? 'click');
        break;
      case 'capture-request':
        if (requested || event.role !== role || (specs && active?.id !== String(manifest?.length))) valid = false;
        requested = true;
        break;
      case 'capture':
        if (!requested || captured || event.role !== role || (specs && count !== manifest?.length)) valid = false;
        captured = true;
        break;
      case 'result':
        if (result || active !== undefined || (specs && count !== manifest?.length)) valid = false;
        result = true;
        for (const check of event.checks) checks.push({
          name: check.name, passed: Object.is(check.actual, check.expected),
          detail: `expected ${JSON.stringify(check.expected)}, actual ${JSON.stringify(check.actual)}`,
        });
        break;
      case 'complete': if (!captured || !result) valid = false; complete = true; break;
      case 'error': checks.push({name: `native ${event.source}`, passed: false, detail: event.message}); break;
      default: valid = false;
    }
  }
  valid = valid && requested && captured && result && complete && located.size === inputs.size && (!specs || count === manifest?.length);
  return [
    {name: 'terminal native lifecycle', passed: valid, detail: `${count}/${manifest?.length ?? 0} tests; capture=${captured}; complete=${complete}`},
    {name: 'run identity', passed: events.length > 0 && events.every((event) => event.run_id === runId), detail: runId},
    {name: 'scenario identity', passed: first?.type === 'started' && first.scenario === scenario, detail: scenario},
    ...checks,
  ];
}

/** State and capture order are checked independently of the process exit code. */
export function checkTrace(events: readonly NativeEvent[], runId: string, profile?: { readonly name: string; readonly order: readonly string[]; readonly specSource?: string }): Check[] {
  if (profile?.specSource !== undefined) return checkSpecTrace(events, runId, profile.name);
  const checks: Check[] = [];
  const order = events.filter((event) => event.type !== 'error').map((event) =>
    event.type === 'capture' || event.type === 'capture-request' ? `${event.type}:${event.role}` :
      (event.type === 'located' || event.type === 'input') && event.step !== undefined ? `${event.type}:${event.step}` : event.type);
  const expected = profile?.order ?? ['started', 'capture:before', 'located', 'input', 'result', 'capture:after', 'complete'];
  checks.push({ name: 'native lifecycle', passed: JSON.stringify(order) === JSON.stringify(expected), detail: order.join(' → ') || 'no events' });
  checks.push({ name: 'run identity', passed: events.length > 0 && events.every((event) => event.run_id === runId), detail: runId });
  if (profile !== undefined) checks.push({ name: 'scenario identity', passed: events.some((event) => event.type === 'started' && event.scenario === profile.name), detail: profile.name });
  for (const event of events) {
    if (event.type === 'error') checks.push({ name: `native ${event.source}`, passed: false, detail: event.message });
    if (event.type === 'result' || event.type === 'checkpoint') {
      for (const assertion of event.checks) checks.push({
        name: assertion.name,
        passed: Object.is(assertion.actual, assertion.expected),
        detail: `expected ${JSON.stringify(assertion.expected)}, actual ${JSON.stringify(assertion.actual)}`,
      });
    }
  }
  return checks;
}

/** Specs have a manifest and individual outcomes, not a profile-owned action timetable. */
export function checkSpecTrace(events: readonly NativeEvent[], runId: string, name: string): Check[] {
  const first = events[0];
  const manifest = first?.type === 'started' ? first.tests : undefined;
  let valid = manifest !== undefined && manifest.length > 0;
  let active: { id: string; name: string } | undefined;
  let completed = 0;
  let result = false;
  let complete = false;
  let before: string | undefined;
  let after = false;
  const located = new Set<string>();
  const inputs = new Set<string>();
  const checks: Check[] = [];
  for (const [index, event] of events.entries()) {
    if (complete) valid = false;
    switch (event.type) {
      case 'started': if (index !== 0) valid = false; break;
      case 'test-start':
        if (active !== undefined || result || event.id !== String(completed + 1) || event.name !== manifest?.[completed]) valid = false;
        active = { id: event.id, name: event.name };
        break;
      case 'located':
        if (active === undefined || event.step === undefined || !event.step.startsWith(`${active.id}:`) || located.has(event.step)) valid = false;
        if (event.step !== undefined) located.add(event.step);
        break;
      case 'input':
        if (active === undefined || event.step === undefined || !event.step.startsWith(`${active.id}:`) || !located.has(event.step) || inputs.has(event.step)) valid = false;
        if (event.step !== undefined) inputs.add(event.step);
        break;
      case 'test-end':
        if (active?.id !== event.id || active.name !== event.name) valid = false;
        completed++;
        active = undefined;
        checks.push({
          name: `test ${event.name}`, passed: event.passed,
          detail: event.error ?? `${event.checks.length} assertions; ${event.duration} ticks`,
        });
        break;
      case 'capture':
        if (active === undefined) valid = false;
        if (event.role === 'before') {
          if (before !== undefined || after) valid = false;
          before = active?.id;
        } else {
          if (before === undefined || before !== active?.id || after) valid = false;
          after = true;
        }
        break;
      case 'result':
        if (active !== undefined || result || completed !== manifest?.length || before === undefined || !after) valid = false;
        result = true;
        for (const check of event.checks) checks.push({
          name: check.name, passed: Object.is(check.actual, check.expected),
          detail: `expected ${JSON.stringify(check.expected)}, actual ${JSON.stringify(check.actual)}`,
        });
        break;
      case 'complete':
        if (!result || !after || active !== undefined) valid = false;
        complete = true;
        break;
      case 'error': checks.push({ name: `native ${event.source}`, passed: false, detail: event.message }); break;
      default: valid = false;
    }
  }
  valid = valid && complete && result && completed === manifest?.length && located.size === inputs.size;
  return [
    { name: 'native spec lifecycle', passed: valid, detail: `${completed}/${manifest?.length ?? 0} tests; captures=${before !== undefined && after}; complete=${complete}` },
    { name: 'run identity', passed: events.length > 0 && events.every((event) => event.run_id === runId), detail: runId },
    { name: 'scenario identity', passed: first?.type === 'started' && first.scenario === name, detail: name },
    ...checks,
  ];
}
