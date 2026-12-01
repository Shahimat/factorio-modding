#!/usr/bin/env node
/**
 * Проверяет диалект Lua 5.2 и подписки в заданном скоупе:
 *
 *     npm run check-lua -- <mod-key|poc/<имя>|путь>...
 *     npm run check-lua -- --all
 *
 * Отдельный режим проверяет комментарии во всех проектных Lua-файлах:
 *
 *     node tools/check-lua.ts --comments
 */
import { execFile } from 'node:child_process';
import { lstat, readFile } from 'node:fs/promises';
import { join, relative } from 'node:path';
import { promisify } from 'node:util';

import { scanLuaComments, scanLuaDialect } from './lib/lua-dialect.ts';
import {
  dirExists,
  listFilesBySuffix,
  listPackageDirs,
  LUA_ROOTS,
  packageCandidatePaths,
  REPO_ROOT,
} from './lib/packages.ts';
import { countErrors, formatProblem, type Problem } from './lib/problems.ts';

async function readWorkingLuaFile(file: string): Promise<string | null> {
  try {
    // В индексе могут остаться дочерние файлы каталога, заменённого симлинком.
    let dir = REPO_ROOT;
    for (const part of file.split('/').slice(0, -1)) {
      dir = join(dir, part);
      if (!(await lstat(dir)).isDirectory()) return null;
    }
    const path = join(REPO_ROOT, file);
    if (!(await lstat(path)).isFile()) return null;
    return await readFile(path, 'utf8');
  } catch (cause: unknown) {
    const { code } = cause as NodeJS.ErrnoException;
    if (code === 'ENOENT' || code === 'ENOTDIR') return null;
    throw cause;
  }
}

async function checkProjectComments(): Promise<void> {
  const { stdout } = await promisify(execFile)('git', [
    'ls-files', '-z', '--cached', '--others', '--exclude-standard', '--deduplicate',
    '--', '*.lua', ':(exclude,glob)**/node_modules/**', ':(exclude,glob)**/.work/**',
  ], { cwd: REPO_ROOT });

  let files = 0;
  let errors = 0;
  for (const file of stdout.split('\0').filter(Boolean)) {
    const text = await readWorkingLuaFile(file);
    if (text === null) continue;
    files += 1;
    const problems = scanLuaComments(file, text);
    errors += countErrors(problems);
    for (const problem of problems) console.log(formatProblem(problem));
  }

  if (files === 0) throw new Error('не найдено проектных Lua-файлов для проверки комментариев');
  console.log(`Комментарии Lua: проверено файлов ${files}, ошибок ${errors}`);
  if (errors > 0) process.exitCode = 1;
}

async function resolveTargets(
  args: readonly string[],
): Promise<{ dirs: string[]; unknown: string[] }> {
  if (args.includes('--all')) {
    const dirs: string[] = [];
    for (const root of LUA_ROOTS) {
      dirs.push(...(await listPackageDirs(root)));
    }
    return { dirs, unknown: [] };
  }

  const dirs: string[] = [];
  const unknown: string[] = [];

  for (const arg of args) {
    // Путь принимается любым каталогом: в `poc/` может лежать щуп, который
    // ещё не дорос до info.json.
    if (arg.includes('/') || arg.startsWith('.')) {
      if (await dirExists(arg)) {
        dirs.push(arg);
      } else {
        unknown.push(arg);
      }
      continue;
    }

    const candidate = (
      await Promise.all(
        packageCandidatePaths(LUA_ROOTS, arg).map(async (path) =>
          (await dirExists(path)) ? path : null,
        ),
      )
    ).find((path): path is string => path !== null);

    if (candidate === undefined) {
      unknown.push(arg);
    } else {
      dirs.push(candidate);
    }
  }

  return { dirs: [...new Set(dirs)], unknown };
}

async function main(): Promise<void> {
  const args = process.argv.slice(2);
  if (args.includes('--comments')) {
    if (args.length !== 1) throw new Error('режим --comments запускается без скоупа');
    await checkProjectComments();
    return;
  }
  if (args.length === 0) {
    throw new Error(
      'не задан скоуп: `npm run check-lua -- <mod-key|poc/<имя>|путь>` либо `-- --all`',
    );
  }

  const { dirs, unknown } = await resolveTargets(args);
  if (unknown.length > 0) {
    throw new Error(
      `не найдены каталоги: ${unknown.join(', ')} — искал в mods/ и poc/, с приставкой shm- и без`,
    );
  }
  if (dirs.length === 0) {
    console.log('Lua-кода в mods/ и poc/ нет — проверять нечего.');
    return;
  }

  let errorsTotal = 0;
  let filesTotal = 0;

  for (const dir of dirs) {
    const problems: Problem[] = [];
    const files = await listFilesBySuffix(dir, '.lua');
    filesTotal += files.length;

    for (const path of files) {
      let text: string;
      try {
        text = await readFile(path, 'utf8');
      } catch {
        continue;
      }
      problems.push(...scanLuaDialect(relative(REPO_ROOT, path), text));
    }

    const errors = countErrors(problems);
    errorsTotal += errors;
    console.log(
      `${relative(REPO_ROOT, dir) || '.'}: ${errors > 0 ? 'ОШИБКИ' : 'ок'} — файлов ${files.length}`,
    );
    for (const problem of problems) {
      console.log(formatProblem(problem));
    }
  }

  console.log(
    `\nИтого: каталогов ${dirs.length}, файлов ${filesTotal}, ошибок ${errorsTotal}`,
  );

  if (errorsTotal > 0) {
    process.exitCode = 1;
  }
}

try {
  await main();
} catch (cause: unknown) {
  console.error(cause instanceof Error ? cause.message : String(cause));
  process.exitCode = 1;
}
