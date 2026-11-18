import assert from 'node:assert/strict';
import { mkdtemp, mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import { prepareProfileFiles } from '../../src/profile-files.ts';
import type { Profile } from '../../src/profiles.ts';

test('legacy scenarios and specs share isolated staging without copying test components into the library', async () => {
  const repository = await mkdtemp(join(tmpdir(), 'shm-ui-profile-files-'));
  try {
    await mkdir(join(repository, 'packages', 'ui-test-engine', 'runtime'), { recursive: true });
    await mkdir(join(repository, 'fixture', 'deps'), { recursive: true });
    await writeFile(join(repository, 'packages', 'ui-test-engine', 'runtime', 'control.lua'), 'return "driver"');
    await writeFile(join(repository, 'fixture', 'scenario.lua'), 'return "scenario"');
    await writeFile(join(repository, 'fixture', 'deps', 'base.lua'), 'return "base"');
    await writeFile(join(repository, 'fixture', 'control.lua'), 'return "fixture"');
    await writeFile(join(repository, 'fixture', 'test.spec.lua'), 'return "spec"');
    await writeFile(join(repository, 'fixture', 'baseline.spec.lua'), 'return "baseline"');
    const profile: Profile = {name: 'counter', mods: [{name: 'fixture', source: 'fixture'}],
      scenarioSource: 'fixture/scenario.lua',
      scenarioDependencies: ['fixture/deps/base.lua'],
      builtins: [], simulationMods: ['fixture'], window: '1280x720', order: []};
    for (const spec of [false, true]) {
      const output = join(repository, spec ? 'spec-run' : 'scenario-run');
      await mkdir(output);
      const mods = await prepareProfileFiles(repository, {...profile, ...(spec ? {specSource: 'fixture/test.spec.lua'} : {})}, output, 'return {local_options=true}');
      assert.equal(await readFile(join(mods, 'fixture', 'control.lua'), 'utf8'), 'return "fixture"');
      assert.equal(await readFile(join(mods, 'shm-ui-test-engine', spec ? 'suite.lua' : 'scenario.lua'), 'utf8'), spec ? 'return "spec"' : 'return "scenario"');
      assert.equal(await readFile(join(mods, 'shm-ui-test-engine', 'scenarios', 'base.lua'), 'utf8'), 'return "base"');
      assert.equal(await readFile(join(mods, 'shm-ui-test-engine', 'run-options.lua'), 'utf8'), 'return {local_options=true}');
      await assert.rejects(prepareProfileFiles(repository, profile, output, 'return {}'));
    }
    const dotted: Profile = {...profile, scenarioDependencies: ['fixture/deps/shared.spec.lua']};
    const dottedRun = join(repository, 'dotted-run');
    await mkdir(dottedRun);
    await writeFile(join(repository, 'fixture', 'deps', 'shared.spec.lua'), 'return "shared"');
    const dottedMods = await prepareProfileFiles(repository, dotted, dottedRun, 'return {}');
    assert.equal(await readFile(join(dottedMods, 'shm-ui-test-engine', 'scenarios', 'shared_spec.lua'), 'utf8'), 'return "shared"');
    const {scenarioSource, specSource, ...noSource} = profile;
    await assert.rejects(
      prepareProfileFiles(repository, noSource, join(repository, 'empty-run'), 'return {}'),
      /\[profile\] spec or scenario source required/,
    );
    const before = join(repository, 'baseline-run');
    await mkdir(before);
    const mods = await prepareProfileFiles(repository, {...profile, specSource: 'fixture/test.spec.lua',
      baselineSource: 'fixture/baseline.spec.lua'}, before, 'return {}', 'before');
    assert.equal(await readFile(join(mods, 'shm-ui-test-engine', 'suite.lua'), 'utf8'), 'return "baseline"');
  } finally {
    await rm(repository, { recursive: true, force: true });
  }
});
