import { cp, lstat, readFile, unlink } from 'node:fs/promises';
import { lstatSync } from 'node:fs';
import { basename, join, relative } from 'node:path';

import { isExcludedFromPack } from './pack-filter.ts';

export const LUA_LIBRARIES = ['gui-engine'] as const;
export type LuaLibrary = typeof LUA_LIBRARIES[number];

/**
 * Ссылка разработки на библиотеку в каталоге мода (`gui-engine -> ../../packages/gui-engine`).
 * Копирование с разыменовыванием (pack) не должно переносить её в staging:
 * разыменованная копия выглядит как настоящий каталог, и строгая сборка
 * библиотеки (`copyLuaLibraries`) отказывается его перезаписывать.
 */
export function isDevLibraryLink(source: string): boolean {
  if (!LUA_LIBRARIES.some((name) => name === basename(source))) return false;
  try {
    return lstatSync(source).isSymbolicLink();
  } catch {
    return false;
  }
}

/** Явное подключение общих Lua-исходников; произвольные пути в manifest не принимаются. */
export function luaLibraries(value: unknown): LuaLibrary[] {
  if (value === undefined) return [];
  if (!Array.isArray(value) || value.some((item: unknown) => !LUA_LIBRARIES.some((name) => name === item))) {
    throw new Error('[lua-library] expected an array of registered library names');
  }
  if (new Set(value).size !== value.length) throw new Error('[lua-library] duplicate library');
  return value as LuaLibrary[];
}

export async function packageLibraries(modDirectory: string): Promise<LuaLibrary[]> {
  let text: string;
  try { text = await readFile(join(modDirectory, 'package.json'), 'utf8'); }
  catch (cause: unknown) {
    if ((cause as NodeJS.ErrnoException).code === 'ENOENT') return [];
    throw cause;
  }
  const manifest: unknown = JSON.parse(text);
  if (typeof manifest !== 'object' || manifest === null || Array.isArray(manifest)) {
    throw new Error('[lua-library] expected a package object');
  }
  return luaLibraries((manifest as Record<string, unknown>)['factorioLibraries']);
}

/** Каталоги библиотеки, не входящие в runtime мода: тестовый мод-фикстура. */
const LIBRARY_EXCLUDED = ['fixtures'];

/** Tests и документация не входят в runtime; тестовые компоненты принадлежат fixture. */
export function includeLibraryFile(path: string): boolean {
  const segments = path.split(/[\\/]/);
  if (LIBRARY_EXCLUDED.some((segment) => segments.includes(segment))) return false;
  return !isExcludedFromPack(path);
}

export async function copyLuaLibraries(
  repository: string,
  destination: string,
  libraries: readonly LuaLibrary[],
): Promise<void> {
  for (const name of luaLibraries([...libraries])) {
    const source = join(repository, 'packages', name);
    const target = join(destination, name);
    // A dev symlink (playing the working-copy mod directly) gets copied into
    // staging by the generic mod copy; a library may replace that link, but
    // never silently overwrite real staged content. A copy that dereferences
    // links must keep the link out (isDevLibraryLink): the dereferenced copy
    // is a real folder and is refused as a duplicate.
    const existing = await lstat(target).catch(() => undefined);
    if (existing?.isSymbolicLink()) await unlink(target);
    await cp(source, target, {
      recursive: true,
      errorOnExist: true,
      force: false,
      filter: (file) => {
        const path = relative(source, file);
        return includeLibraryFile(path) && (!basename(file).includes('.') || file.endsWith('.lua'));
      },
    });
  }
}
