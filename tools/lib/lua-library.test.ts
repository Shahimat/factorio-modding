import assert from 'node:assert/strict';
import { mkdtemp, mkdir, readFile, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import { copyLuaLibraries, includeLibraryFile, luaLibraries, packageLibraries } from './lua-library.ts';

test('staging replaces a dev library symlink but keeps rejecting real staged content', async () => {
  const root = await mkdtemp(join(tmpdir(), 'shm-lua-library-sym-'));
  try {
    await mkdir(join(root, 'packages', 'gui-engine'), { recursive: true });
    await writeFile(join(root, 'packages', 'gui-engine', 'init.lua'), 'return {}\n');
    const target = join(root, 'mod');
    await mkdir(target);
    await writeFile(join(target, 'package.json'), JSON.stringify({ factorioLibraries: ['gui-engine'] }));
    const source = join(root, 'elsewhere');
    await mkdir(source);
    await writeFile(join(source, 'init.lua'), 'stale dev link\n');
    await symlink(source, join(target, 'gui-engine'));
    await copyLuaLibraries(root, target, ['gui-engine']);
    assert.equal(await readFile(join(target, 'gui-engine', 'init.lua'), 'utf8'), 'return {}\n');
    // Real staged content is still a strict duplicate error, not an overwrite.
    await assert.rejects(copyLuaLibraries(root, target, ['gui-engine']));
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});

test('shared Lua libraries are explicitly allowlisted and deduplicated', () => {
  assert.deepEqual(luaLibraries(undefined), []);
  assert.deepEqual(luaLibraries(['gui-engine']), ['gui-engine']);
  for (const value of ['gui-engine', ['../gui-engine'], ['unknown'], ['gui-engine', 'gui-engine'], [null]]) {
    assert.throws(() => luaLibraries(value), /\[lua-library\]/);
  }
  assert.equal(includeLibraryFile('tests/store.test.lua'), false);
  assert.equal(includeLibraryFile('shared/constants.lua'), true);
});

test('staging copies the same library sources, without tests or release-only duplicates', async () => {
  const root = await mkdtemp(join(tmpdir(), 'shm-lua-library-'));
  try {
    await mkdir(join(root, 'packages', 'gui-engine', 'tests'), { recursive: true });
    await writeFile(join(root, 'packages', 'gui-engine', 'init.lua'), 'return {}\n');
    await writeFile(join(root, 'packages', 'gui-engine', 'tests', 'unit.test.lua'), 'error("not runtime")\n');
    const target = join(root, 'mod');
    await mkdir(target);
    assert.deepEqual(await packageLibraries(target), []);
    await writeFile(join(target, 'package.json'), JSON.stringify({ factorioLibraries: ['gui-engine'] }));
    assert.deepEqual(await packageLibraries(target), ['gui-engine']);
    await copyLuaLibraries(root, target, ['gui-engine']);
    assert.equal(await readFile(join(target, 'gui-engine', 'init.lua'), 'utf8'), 'return {}\n');
    await assert.rejects(readFile(join(target, 'packages', 'gui-engine', 'init.lua')));
    await assert.rejects(readFile(join(target, 'gui-engine', 'tests', 'unit.test.lua')));
    const fixture = join(root, 'fixture');
    await mkdir(fixture);
    await copyLuaLibraries(root, fixture, ['gui-engine']);
    assert.equal(await readFile(join(fixture, 'gui-engine', 'init.lua'), 'utf8'), 'return {}\n');
    await assert.rejects(copyLuaLibraries(root, fixture, ['gui-engine']));
  } finally {
    await rm(root, { recursive: true, force: true });
  }
});
