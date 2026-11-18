import assert from 'node:assert/strict';
import { resolve } from 'node:path';
import { test } from 'node:test';
import { libraryTestScope } from './lua-library-scope.ts';

test('library tests use the packages parent as the Lua module root without pretending to be a mod', () => {
  const root = resolve('.');
  assert.deepEqual(libraryTestScope(['--library', './packages/gui-engine'], root), {
    directory: resolve(root, 'packages', 'gui-engine', 'tests', 'unit'), moduleRoot: resolve(root, 'packages'),
  });
  assert.equal(libraryTestScope(['shm-orbital-logistics'], root), undefined);
  for (const args of [['--library'], ['--library', '--all'], ['--library', './packages/gui-engine', 'other']]) {
    assert.throws(() => libraryTestScope(args, root), /\[lua-library\]/);
  }
});
