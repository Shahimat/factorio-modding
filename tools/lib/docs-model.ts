import { readdir, readFile } from 'node:fs/promises';
import { join } from 'node:path';

import { parse } from 'yaml';

import { error, type Problem } from './problems.ts';

export const INDEX_FILE = '.oc/index.yml';
export const PROJECT_FILE = '.oc/project.yml';
export const MANUALS_DIR = '.oc/manuals';
export const GOALS_DIR = '.oc/goals';
export const QUEUE_FILE = `${GOALS_DIR}/goals.yaml`;
export const REQUIRED_STRUCTURES = [
  'components', 'verification-cases', 'engine-facts', 'specs', 'mechanics', 'portal-publications',
] as const;
export type StructureKey = typeof REQUIRED_STRUCTURES[number];

export function structureDir(key: string): string {
  return `.oc/data/${key}`;
}

export type YamlRecord = Record<string, unknown>;

export function asRecord(value: unknown): YamlRecord | null {
  return typeof value === 'object' && value !== null && !Array.isArray(value)
    ? (value as YamlRecord)
    : null;
}

export function nonempty(value: unknown): value is string {
  return typeof value === 'string' && value.trim().length > 0;
}

export function singleLine(value: unknown): value is string {
  return nonempty(value) && !/[\r\n]/.test(value);
}

export function isId(value: unknown): value is string {
  return typeof value === 'string' && /^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(value);
}

export function isCalendarDate(value: unknown): boolean {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const date = new Date(`${value}T00:00:00Z`);
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

export async function readYaml(root: string, file: string, problems: Problem[]): Promise<unknown> {
  try {
    return parse(await readFile(join(root, file), 'utf8'));
  } catch (cause: unknown) {
    problems.push(error(file, `не читается или не парсится: ${String(cause)}`));
    return undefined;
  }
}

export async function readYamlObject(
  root: string, file: string, problems: Problem[],
): Promise<YamlRecord | null> {
  const raw = await readYaml(root, file, problems);
  const data = asRecord(raw);
  if (raw !== undefined && !data) problems.push(error(file, 'ожидается YAML-объект'));
  return data;
}

/** Файлы непосредственно в каталоге. При отсутствии каталога множество пусто. */
export async function listFileNames(root: string, dir: string, problems: Problem[]): Promise<string[]> {
  try {
    const entries = await readdir(join(root, dir), { withFileTypes: true });
    return entries.filter((entry) => entry.isFile() && !entry.name.startsWith('.'))
      .map((entry) => entry.name).sort();
  } catch (cause: unknown) {
    if (!(cause instanceof Error && 'code' in cause && cause.code === 'ENOENT')) {
      problems.push(error(dir, `не читается каталог: ${String(cause)}`));
    }
    return [];
  }
}
