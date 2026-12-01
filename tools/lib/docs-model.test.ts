import assert from 'node:assert/strict';
import { test } from 'node:test';

import { asRecord, isId, nonempty, singleLine } from './docs-model.ts';

test('asRecord принимает только объект', () => {
  assert.deepEqual(asRecord({ a: 1 }), { a: 1 });
  assert.equal(asRecord([]), null);
  assert.equal(asRecord(null), null);
  assert.equal(asRecord('x'), null);
  assert.equal(asRecord(42), null);
  assert.equal(asRecord(undefined), null);
});

test('nonempty distinguishes prose from a blank or a non-string', () => {
  assert.ok(nonempty('first\nsecond'));
  for (const value of ['', ' \t\n', 42, null, ['text']]) assert.equal(nonempty(value), false);
});

test('index descriptions must fit on one line', () => {
  assert.ok(singleLine('One line'));
  for (const value of ['first\nsecond', 'first\rsecond', '   ', null]) assert.equal(singleLine(value), false);
});

test('IDs are stable kebab-case keys, not filenames, paths or arbitrary strings', () => {
  for (const value of ['x', '2-1', 'toolchain-02']) assert.ok(isId(value));
  for (const value of ['A', '', '../x', 'x-', 'a--b', 'x.yml', ['x'], undefined]) assert.equal(isId(value), false);
});
