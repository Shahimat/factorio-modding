import assert from 'node:assert/strict';
import { test } from 'node:test';

import { CONFIG_VERSION_LINE } from '../../../../tools/lib/ingame-config.ts';
import { runConfigIniText } from '../../src/run-config.ts';

test('regression: run config starts with the version marker and holds only keys the game writes', () => {
  const text = runConfigIniText('__PATH__executable__/../../data', '/repo/.work/run-1', 2);
  assert.equal(text.split('\n')[0], CONFIG_VERSION_LINE);
  assert.equal(text, `${CONFIG_VERSION_LINE}
[path]
read-data=__PATH__executable__/../../data
write-data=/repo/.work/run-1

[general]
locale=en

[other]
enable-blueprint-storage-cloud-sync=false

[interface]
ui-scale-mode=manual-pixels
custom-ui-scale=2
`);
});
