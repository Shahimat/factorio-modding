import assert from 'node:assert/strict';
import { test } from 'node:test';

import { checkSpecTrace, checkTerminalTrace, checkTrace, parseEvent, type Check, type NativeEvent } from '../../src/protocol.ts';
import { profileFor } from '../../src/profiles.ts';

function event(fields: Readonly<Record<string, unknown>>): NativeEvent {
  const parsed = parseEvent(`  12.3 Script control.lua: SHM_UI_TEST ${JSON.stringify({ protocol: 1, run_id: 'run-test', tick: 12, ...fields })}`);
  assert.notEqual(parsed, undefined);
  assert.ok(parsed);
  return parsed;
}

function trace(actual = 1): NativeEvent[] {
  return [
    event({ type: 'started', scenario: 'counter' }),
    event({ type: 'capture', role: 'before' }),
    event({ type: 'located', position: { x: 1.5, y: -2 } }),
    event({ type: 'input', action: 'mouse_click' }),
    event({ type: 'result', checks: [{ name: 'clicks', expected: 1, actual }] }),
    event({ type: 'capture', role: 'after' }),
    event({ type: 'complete' }),
  ];
}

test('a complete native trace passes and a disabled-button result fails', () => {
  assert.ok(checkTrace(trace(), 'run-test').every((check) => check.passed));
  const negative = checkTrace(trace(0), 'run-test');
  assert.equal(negative.find((check) => check.name === 'clicks')?.passed, false);
  assert.equal(negative.find((check) => check.name === 'native lifecycle')?.passed, true);
});

test('a press-and-hold drag is an input of its own and takes the click place in the lifecycle', () => {
  const drag = trace().map((item) => item.type === 'input' ? event({ type: 'input', action: 'mouse_drag' }) : item);
  const input = drag[3];
  if (!input || input.type !== 'input') throw new Error('the drag step must be an input');
  assert.equal(input.action, 'mouse_drag');
  assert.ok(checkTrace(drag, 'run-test').every((check) => check.passed));
});

test('missing, reordered, duplicated and foreign-run events cannot pass', () => {
  for (let i = 0; i < trace().length; i += 1) {
    assert.ok(checkTrace(trace().filter((_, index) => index !== i), 'run-test').some((check) => !check.passed));
  }
  const reordered = trace();
  [reordered[1], reordered[3]] = [reordered[3]!, reordered[1]!];
  assert.equal(checkTrace(reordered, 'run-test')[0]?.passed, false);
  assert.equal(checkTrace([...trace(), event({ type: 'complete' })], 'run-test')[0]?.passed, false);
  assert.ok(checkTrace(trace(), 'another-run').some((check) => !check.passed));
  assert.ok(checkTrace([], 'run-test').some((check) => !check.passed));
});

test('native errors are fatal even if a complete sequence was also printed', () => {
  const checks = checkTrace([...trace(), event({ type: 'error', source: 'simulation', message: 'no widget' })], 'run-test');
  assert.equal(checks.find((check) => check.name === 'native simulation')?.passed, false);
});

test('ordinary logs are ignored; malformed or unsupported protocol data is rejected', () => {
  assert.equal(parseEvent('Factorio initialised'), undefined);
  assert.throws(() => parseEvent('SHM_UI_TEST {'), /\[protocol\]/);
  for (const fields of [
    { type: 'complete', protocol: 2 }, { type: 'complete', run_id: '' },
    { type: 'complete', tick: null }, { type: 'mystery' },
    { type: 'started', scenario: '' }, { type: 'located', position: { x: '1', y: 2 } },
    { type: 'input', action: 'invoke_handler' }, { type: 'capture', role: 'other' },
    { type: 'result', checks: [] }, { type: 'result', checks: [{}] },
    { type: 'result', checks: [{ name: 'x', actual: {}, expected: 1 }] },
    { type: 'result', checks: [{ name: 'x', actual: 1, expected: 1 }, { name: 'x', actual: 1, expected: 1 }] },
    { type: 'error', source: 'host', message: '' },
  ]) assert.throws(() => event(fields), /\[protocol\]/);
  assert.throws(() => parseEvent('SHM_UI_TEST []'), /\[protocol\]/);
});

test('assertions compare primitive values without coercion', () => {
  const result = event({ type: 'result', checks: [
    { name: 'caption', actual: 'Clicks: 1', expected: 'Clicks: 1' },
    { name: 'bool', actual: true, expected: true },
    { name: 'null', actual: null, expected: null },
    { name: 'number versus text', actual: '1', expected: 1 },
  ] });
  const checks = checkTrace([result], 'run-test');
  assert.equal(checks.find((check) => check.name === 'caption')?.passed, true);
  assert.equal(checks.find((check) => check.name === 'bool')?.passed, true);
  assert.equal(checks.find((check) => check.name === 'null')?.passed, true);
  assert.equal(checks.find((check) => check.name === 'number versus text')?.passed, false);
});

function orbitalTrace(): NativeEvent[] {
  const frame = { x: 100, y: 40, width: 760, height: 600 };
  const checks = [{ name: 'state', actual: true, expected: true }];
  const stepEvents = (step: string, action: 'mouse_click' | 'control') => [
    event({ type: 'located', step, position: { x: 1, y: 2 } }),
    event({ type: 'input', step, action }),
  ];
  return [
    event({ type: 'started', scenario: 'orbital' }),
    ...stepEvents('open', 'mouse_click'),
    ...stepEvents('expand', 'mouse_click'),
    event({ type: 'checkpoint', checks, frame }),
    ...stepEvents('take-for-cross', 'control'),
    ...stepEvents('close-cross', 'mouse_click'),
    ...stepEvents('reopen-cross', 'mouse_click'),
    ...stepEvents('take-for-key', 'control'),
    ...stepEvents('close-key', 'control'),
    ...stepEvents('reopen-key', 'mouse_click'),
    // The pipette on the real hand by the steps of the owner's report.
    ...stepEvents('q-first', 'control'),
    ...stepEvents('hub-name', 'mouse_click'),
    ...stepEvents('q-remote', 'control'),
    ...stepEvents('stop-click', 'mouse_click'),
    ...stepEvents('q-after-stop', 'control'),
    ...stepEvents('q-release', 'control'),
    event({ type: 'capture-request', role: 'before' }),
    event({ type: 'capture', role: 'before' }),
    ...stepEvents('collapse', 'mouse_click'),
    event({ type: 'result', checks, frame }),
    event({ type: 'capture-request', role: 'after' }),
    event({ type: 'capture', role: 'after' }), event({ type: 'complete' }),
  ];
}

test('real-mod trace requires all three native actions, a pre-capture checkpoint and correct scenario', () => {
  const events = orbitalTrace();
  assert.ok(checkTrace(events, 'run-test', profileFor('orbital')).every((check) => check.passed));
  assert.ok(checkTrace(events.filter((item) => item.type !== 'checkpoint'), 'run-test', profileFor('orbital')).some((check) => !check.passed));
  assert.ok(checkTrace(events, 'run-test', profileFor('counter')).some((check) => !check.passed));
  const wrong = [event({ type: 'started', scenario: 'counter' }), ...events.slice(1)];
  assert.equal(checkTrace(wrong, 'run-test', profileFor('orbital')).find((check) => check.name === 'scenario identity')?.passed, false);
});

test('a scenario trace passes only with the whole capture handshake in order', () => {
  const full = orbitalTrace();
  const profile = profileFor('orbital');
  const at = (type: string, role?: string): number => full.findIndex((item) => item.type === type && (role === undefined || ('role' in item && item.role === role)));
  const lifecycle = (events: readonly NativeEvent[]): Check | undefined => checkTrace(events, 'run-test', profile).find((check) => check.name === 'native lifecycle');
  const without = (index: number): NativeEvent[] => full.filter((_, position) => position !== index);
  assert.equal(lifecycle(full)?.passed, true);
  // Regression: host-tick captures landed inside the scene when the simulation was slow.
  // A capture without its INNER request, a request without the screenshot and a completion
  // ahead of the second screenshot now fail the lifecycle check by name.
  for (const index of [at('capture-request', 'before'), at('capture', 'before'), at('capture-request', 'after'), at('capture', 'after')]) {
    assert.ok(index > 0);
    assert.equal(lifecycle(without(index))?.passed, false, `without ${full[index]?.type}`);
  }
  const early = without(at('capture', 'after'));
  early.splice(at('result'), 0, event({ type: 'capture', role: 'after' }));
  assert.equal(lifecycle(early)?.passed, false);
  assert.match(lifecycle(early)?.detail ?? '', /capture:after → result/);
  const premature = without(at('complete'));
  premature.splice(at('capture-request', 'after'), 0, event({ type: 'complete' }));
  assert.equal(lifecycle(premature)?.passed, false);
});

test('checkpoint geometry and action names are validated, not trusted JSON', () => {
  const checks = [{ name: 'state', actual: true, expected: true }];
  assert.throws(() => event({ type: 'checkpoint', checks }), /\[protocol\]/);
  assert.throws(() => event({ type: 'checkpoint', checks, frame: { x: 0, y: 0, width: 0, height: 10 } }), /\[protocol\]/);
  assert.throws(() => event({ type: 'result', checks, frame: { x: null, y: 0, width: 10, height: 10 } }), /\[protocol\]/);
  assert.throws(() => event({ type: 'input', action: 'mouse_click', step: '' }), /\[protocol\]/);
});

function specTrace(passed = true): NativeEvent[] {
  return [
    event({ type: 'started', scenario: 'spec', tests: ['Counter › increments'] }),
    event({ type: 'test-start', id: '1', name: 'Counter › increments' }),
    event({ type: 'capture', role: 'before' }),
    event({ type: 'located', step: '1:2', position: { x: 1, y: 2 } }),
    event({ type: 'input', step: '1:2', action: 'mouse_click' }),
    event({ type: 'capture', role: 'after' }),
    event({ type: 'test-end', id: '1', name: 'Counter › increments', passed, duration: 20,
      checks: [{ name: 'caption', passed, detail: 'expected 1' }], ...(passed ? {} : { error: 'wrong caption' }) }),
    event({ type: 'result', checks: [{ name: 'all tests completed', actual: 1, expected: 1 }] }),
    event({ type: 'complete' }),
  ];
}

test('spec traces report each named test without a hand-written action timetable', () => {
  assert.ok(checkSpecTrace(specTrace(), 'run-test', 'spec').every((check) => check.passed));
  const negative = checkSpecTrace(specTrace(false), 'run-test', 'spec');
  assert.equal(negative.find((check) => check.name === 'native spec lifecycle')?.passed, true);
  assert.equal(negative.find((check) => check.name === 'test Counter › increments')?.passed, false);
});

test('spec manifest rejects missing/duplicate outcomes, foreign steps and premature completion', () => {
  for (let index = 0; index < specTrace().length; index++) {
    assert.ok(checkSpecTrace(specTrace().filter((_, at) => at !== index), 'run-test', 'spec').some((check) => !check.passed));
  }
  const duplicate = specTrace();
  duplicate.splice(7, 0, duplicate[6]!);
  assert.equal(checkSpecTrace(duplicate, 'run-test', 'spec')[0]?.passed, false);
  const foreign = specTrace().map((item) => item.type === 'input'
    ? event({ type: 'input', step: '2:2', action: 'mouse_click' }) : item);
  assert.equal(checkSpecTrace(foreign, 'run-test', 'spec')[0]?.passed, false);
  assert.equal(checkSpecTrace([...specTrace(), event({ type: 'complete' })], 'run-test', 'spec')[0]?.passed, false);
  assert.ok(checkSpecTrace(specTrace(), 'wrong-run', 'spec').some((check) => !check.passed));
});

test('spec results cannot claim PASS for no assertions, failed assertions or malformed fields', () => {
  const fields = { type: 'test-end', id: '1', name: 'test', passed: true, duration: 1,
    checks: [{ name: 'assert', passed: true, detail: 'ok' }] };
  for (const patch of [
    { checks: [] }, { checks: [{ name: 'assert', passed: false, detail: 'failed' }] },
    { passed: 'true' }, { duration: -1 }, { duration: 0.5 }, { error: 'failure' },
    { passed: false }, { id: '' },
  ]) assert.throws(() => event({ ...fields, ...patch }), /\[protocol\]/);
  assert.throws(() => event({ type: 'started', scenario: 'spec', tests: [] }), /\[protocol\]/);
  assert.throws(() => event({ type: 'started', scenario: 'spec', tests: ['same', 'same'] }), /\[protocol\]/);
});

function terminalTrace(passed = true): NativeEvent[] {
  return [
    event({type: 'started', scenario: 'spec', tests: ['Counter']}),
    event({type: 'test-start', id: '1', name: 'Counter'}),
    event({type: 'located', step: '1:1', position: {x: 1, y: 2}}),
    event({type: 'input', step: '1:1', action: 'mouse_click'}),
    event({type: 'capture-request', role: 'after'}),
    event({type: 'test-end', id: '1', name: 'Counter', passed, duration: 3,
      checks: [{name: 'value', passed, detail: 'state observed'}], ...(passed ? {} : {error: 'wrong value'})}),
    event({type: 'capture', role: 'after'}),
    event({type: 'result', checks: [{name: 'completed', expected: 1, actual: 1}]}),
    event({type: 'complete'}),
  ];
}

test('terminal phase accepts writer/result in either order but retains per-test failure', () => {
  const trace = terminalTrace();
  assert.ok(checkTerminalTrace(trace, 'run-test', 'spec', 'after', true).every((check) => check.passed));
  const swapped = [...trace];
  [swapped[6], swapped[7]] = [swapped[7]!, swapped[6]!];
  assert.ok(checkTerminalTrace(swapped, 'run-test', 'spec', 'after', true).every((check) => check.passed));
  const negative = checkTerminalTrace(terminalTrace(false), 'run-test', 'spec', 'after', true);
  assert.equal(negative[0]?.passed, true);
  assert.equal(negative.find((check) => check.name === 'test Counter')?.passed, false);
});

test('terminal capture rejects missing events, wrong image role and post-snapshot GUI actions', () => {
  for (let index = 0; index < terminalTrace().length; index++) {
    assert.ok(checkTerminalTrace(terminalTrace().filter((_, at) => at !== index), 'run-test', 'spec', 'after', true).some((check) => !check.passed));
  }
  assert.equal(checkTerminalTrace(terminalTrace(), 'run-test', 'spec', 'before', true)[0]?.passed, false);
  const late = terminalTrace();
  late.splice(5, 0, event({type: 'located', step: '1:2', position: {x: 1, y: 2}}));
  assert.equal(checkTerminalTrace(late, 'run-test', 'spec', 'after', true)[0]?.passed, false);
});

test('terminal input cannot consume a locator from a previous test', () => {
  // A matching step existed, but it belongs to a test that has already ended.
  const checks = [{name: 'ready', passed: true, detail: 'observed'}];
  const trace = [
    event({type: 'started', scenario: 'spec', tests: ['first', 'second']}),
    event({type: 'test-start', id: '1', name: 'first'}),
    event({type: 'located', step: '1:2', position: {x: 1, y: 2}}),
    event({type: 'test-end', id: '1', name: 'first', passed: true, duration: 1, checks}),
    event({type: 'test-start', id: '2', name: 'second'}),
    event({type: 'input', step: '1:2', action: 'mouse_click'}),
    event({type: 'capture-request', role: 'after'}),
    event({type: 'test-end', id: '2', name: 'second', passed: true, duration: 1, checks}),
    event({type: 'result', checks: [{name: 'completed', expected: 2, actual: 2}]}),
    event({type: 'capture', role: 'after'}),
    event({type: 'complete'}),
  ];
  assert.equal(checkTerminalTrace(trace, 'run-test', 'spec', 'after', true)[0]?.passed, false);
});
