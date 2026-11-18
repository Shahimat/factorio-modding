import { cp, mkdir, writeFile } from 'node:fs/promises';
import { basename, join } from 'node:path';

import { copyLuaLibraries } from '../../../tools/lib/lua-library.ts';
import { modList, type Profile } from './profiles.ts';
import type { CaptureRole } from './capture-state.ts';

/** Lua require cannot address dots inside a basename: `a.spec.lua` stages as `a_spec.lua`. */
function requireableDependencyName(file: string): string {
  const name = basename(file);
  return name.slice(0, -'.lua'.length).replace(/\./g, '_') + '.lua';
}

/** One staging path for legacy scenarios and readable specs; never edits source mods. */
export async function prepareProfileFiles(repository: string, profile: Profile, output: string, sourceOptions: string, role?: CaptureRole): Promise<string> {
  if (role === 'before' && profile.specSource !== undefined && profile.baselineSource === undefined) throw new Error('[profile] baseline spec is required');
  const source = role === 'before' ? profile.baselineSource ?? profile.specSource : profile.specSource ?? profile.scenarioSource;
  if (source === undefined) throw new Error('[profile] spec or scenario source required');
  const engine = join(repository, 'packages', 'ui-test-engine');
  const mods = join(output, 'mods');
  const driver = join(mods, 'shm-ui-test-engine');
  await mkdir(mods);
  await cp(join(engine, 'runtime'), driver, { recursive: true });
  for (const mod of profile.mods) {
    const destination = join(mods, mod.name);
    await cp(join(repository, mod.source), destination, { recursive: true });
    await copyLuaLibraries(repository, destination, mod.libraries ?? []);
  }
  await cp(
    join(repository, source),
    join(driver, profile.specSource === undefined ? 'scenario.lua' : 'suite.lua'),
  );
  for (const dependency of profile.scenarioDependencies ?? []) {
    await mkdir(join(driver, 'scenarios'), { recursive: true });
    await cp(join(repository, dependency), join(driver, 'scenarios', requireableDependencyName(dependency)));
  }
  await writeFile(join(driver, 'run-options.lua'), sourceOptions);
  await writeFile(join(mods, 'mod-list.json'), JSON.stringify(modList(profile), null, 2));
  return mods;
}
