import assert from 'node:assert/strict';
import { test } from 'node:test';

import { CaptureSequence } from '../../src/capture-state.ts';
import { parseEvent, type NativeEvent } from '../../src/protocol.ts';

function event(fields: Record<string, unknown>): NativeEvent {
  const value = parseEvent(`SHM_UI_TEST ${JSON.stringify({protocol: 1, run_id: 'run-phase', tick: 1, ...fields})}`);
  assert.ok(value);
  return value;
}

test('terminal capture needs both an actual OUTER capture and the INNER result before completion', () => {
  for (const first of ['result', 'capture'] as const) {
    const state = new CaptureSequence('run-phase', 'after');
    assert.equal(state.accept(event({type: 'capture-request', role: 'after'}))?.kind, 'capture');
    const result = event({type: 'result', checks: [{name: 'ready', expected: true, actual: true}]});
    const capture = event({type: 'capture', role: 'after'});
    assert.equal(state.accept(first === 'result' ? result : capture), undefined);
    assert.equal(state.accept(first === 'result' ? capture : result)?.kind, 'complete');
    assert.equal(state.accept(event({type: 'complete'})), undefined);
    assert.throws(() => state.accept(event({type: 'complete'})), /\[capture\]/);
  }
});

test('wrong phase, duplicate requests/captures and a bare complete cannot pass', () => {
  const fresh = () => new CaptureSequence('run-phase', 'before');
  assert.throws(() => fresh().accept(event({type: 'complete'})), /premature/);
  assert.throws(() => fresh().accept(event({type: 'capture', role: 'before'})), /unexpected/);
  assert.throws(() => fresh().accept(event({type: 'capture-request', role: 'after'})), /wrong/);
  assert.throws(() => fresh().accept(event({type: 'capture-request', role: 'before', run_id: 'foreign'})), /foreign/);
  const state = fresh();
  state.accept(event({type: 'capture-request', role: 'before'}));
  assert.throws(() => state.accept(event({type: 'capture-request', role: 'before'})), /duplicate/);
  state.accept(event({type: 'capture', role: 'before'}));
  assert.throws(() => state.accept(event({type: 'capture', role: 'before'})), /unexpected/);
});

test('two screenshots of one process are requested in order and complete only after both', () => {
  // Regression: one screenshot per process forced a host-tick timer for the second one.
  const state = new CaptureSequence('run-phase', ['before', 'after']);
  assert.throws(() => state.accept(event({type: 'capture-request', role: 'after'})), /wrong/);
  assert.deepEqual(state.accept(event({type: 'capture-request', role: 'before'})),
    {protocol: 1, run_id: 'run-phase', kind: 'capture', role: 'before'});
  assert.throws(() => state.accept(event({type: 'capture-request', role: 'before'})), /duplicate/);
  assert.equal(state.accept(event({type: 'capture', role: 'before'})), undefined);
  const result = event({type: 'result', checks: [{name: 'ready', expected: true, actual: true}]});
  assert.equal(state.accept(result), undefined);
  assert.throws(() => state.accept(event({type: 'complete'})), /premature/);
  assert.deepEqual(state.accept(event({type: 'capture-request', role: 'after'})),
    {protocol: 1, run_id: 'run-phase', kind: 'capture', role: 'after'});
  assert.throws(() => state.accept(event({type: 'capture', role: 'before'})), /unexpected/);
  assert.deepEqual(state.accept(event({type: 'capture', role: 'after'})), {protocol: 1, run_id: 'run-phase', kind: 'complete'});
  assert.equal(state.accept(event({type: 'complete'})), undefined);
  assert.throws(() => state.accept(result), /foreign or already completed/);
  assert.throws(() => new CaptureSequence('run-phase', []), /distinct/);
  assert.throws(() => new CaptureSequence('run-phase', ['after', 'after']), /distinct/);
});
