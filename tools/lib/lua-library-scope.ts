import { dirname, join, resolve } from 'node:path';

export function libraryTestScope(args: readonly string[], cwd: string): {
  readonly directory: string;
  readonly moduleRoot: string;
} | undefined {
  if (args[0] !== '--library') return undefined;
  if (args.length !== 2 || !args[1] || args[1].startsWith('--')) {
    throw new Error('[lua-library] --library requires one directory');
  }
  const library = resolve(cwd, args[1]);
  return { directory: join(library, 'tests', 'unit'), moduleRoot: dirname(library) };
}
