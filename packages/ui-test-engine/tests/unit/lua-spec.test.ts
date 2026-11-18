import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

import { runLuaTests } from '../../../../tools/lib/lua-tests.ts';

test('native Lua spec runner and page backend have executable unit regressions', async () => {
  const directory = fileURLToPath(new URL('./', import.meta.url));
  const root = fileURLToPath(new URL('../../runtime/', import.meta.url));
  const result = await runLuaTests(directory, root);
  assert.equal(result.failed, 0, JSON.stringify(result.problems));
  assert.equal(result.problems.length, 0, JSON.stringify(result.problems));
  assert.ok(result.passed >= 10);
});
