import { MOD_NAME_PREFIX } from './conventions.ts';
import {
  asRecord, GOALS_DIR, INDEX_FILE, isId, listFileNames, MANUALS_DIR, nonempty, QUEUE_FILE,
  readYaml, readYamlObject, REQUIRED_STRUCTURES, singleLine, structureDir, type YamlRecord,
} from './docs-model.ts';
import { REPO_ROOT } from './packages.ts';
import { error, type Problem } from './problems.ts';

function indexEntries(index: YamlRecord, section: string, problems: Problem[]): Map<string, YamlRecord> {
  const entries = new Map<string, YamlRecord>();
  const rows = index[section];
  if (!Array.isArray(rows)) {
    problems.push(error(INDEX_FILE, `${section}: ожидается список записей с path и summary`));
    return entries;
  }
  for (const [i, raw] of rows.entries()) {
    const row = asRecord(raw);
    if (!row || !nonempty(row['path'])) {
      problems.push(error(INDEX_FILE, `${section}[${i}]: нет path`));
      continue;
    }
    const path = row['path'];
    if (!singleLine(row['summary'])) {
      problems.push(error(INDEX_FILE, `${path}: summary должно быть одной непустой строкой`));
    }
    if (entries.has(path)) problems.push(error(INDEX_FILE, `${section}: дубликат path "${path}"`));
    entries.set(path, row);
  }
  return entries;
}

/** Сравниваем с именами реальных файлов, не разрешая произвольные пути из индекса. */
function checkPaths(
  section: string, indexed: ReadonlySet<string>, actual: ReadonlySet<string>, problems: Problem[],
  required: Iterable<string> = actual,
): void {
  for (const path of indexed) {
    if (!actual.has(path)) problems.push(error(INDEX_FILE, `${section}: отсутствует допустимый файл "${path}"`));
  }
  for (const path of required) {
    if (!indexed.has(path)) problems.push(error(INDEX_FILE, `${section}: нет записи в индексе для "${path}"`));
  }
}

function specPaths(index: YamlRecord, problems: Problem[]): Set<string> {
  const paths = new Set<string>();
  const specs = asRecord(index['specs']);
  if (!specs) {
    problems.push(error(INDEX_FILE, 'specs: ожидается карта регистраций ТЗ'));
    return paths;
  }
  for (const [key, raw] of Object.entries(specs)) {
    const spec = asRecord(raw);
    if (!isId(key) || !spec) {
      problems.push(error(INDEX_FILE, `specs/${key}: ожидается объект регистрации с ключом в kebab-case`));
      continue;
    }
    const modKey = spec['mod_key'];
    const modName = spec['mod_name'];
    if (!isId(modKey)) problems.push(error(INDEX_FILE, `specs/${key}: нужен mod_key в kebab-case`));
    if (!singleLine(modName)) {
      problems.push(error(INDEX_FILE, `specs/${key}: нужен mod_name`));
    } else if (isId(modKey) && modName.startsWith(MOD_NAME_PREFIX) && modName !== `${MOD_NAME_PREFIX}${modKey}`) {
      problems.push(error(INDEX_FILE, `specs/${key}: mod_name своего мода не соответствует mod_key`));
    }
    if (!singleLine(spec['one_liner'])) problems.push(error(INDEX_FILE, `specs/${key}: нужен однострочный one_liner`));
    const path = spec['path'];
    if (!nonempty(path)) {
      problems.push(error(INDEX_FILE, `specs/${key}: нет path`));
      continue;
    }
    if (paths.has(path)) problems.push(error(INDEX_FILE, `specs/${key}: дубликат path "${path}"`));
    paths.add(path);
  }
  return paths;
}

export async function checkIndex(root = REPO_ROOT) {
  const problems: Problem[] = [];
  const names = await listFileNames(root, MANUALS_DIR, problems);
  const manualIds = new Set(names.filter((name) => name.endsWith('.md')).map((name) => name.slice(0, -3)));
  const index = await readYamlObject(root, INDEX_FILE, problems);
  if (!index) return { problems, manualIds, specPaths: new Set<string>(), goalPaths: new Set<string>() };

  const structures = new Set<string>();
  for (const [path, row] of indexEntries(index, 'data', problems)) {
    const key = row['key'];
    if (!isId(key) || path !== `${structureDir(key)}/index.yaml`) {
      problems.push(error(INDEX_FILE, `data: key и путь к index.yaml структуры не согласованы: "${path}"`));
      continue;
    }
    structures.add(key);
  }
  for (const key of REQUIRED_STRUCTURES) {
    if (!structures.has(key)) problems.push(error(INDEX_FILE, `data: нет обязательной структуры "${key}"`));
  }

  const manualPaths = new Set<string>();
  for (const id of manualIds) {
    const path = `${MANUALS_DIR}/${id}.md`;
    if (!isId(id)) problems.push(error(path, 'имя manual должно быть в kebab-case'));
    manualPaths.add(path);
  }
  checkPaths('manuals', new Set(indexEntries(index, 'manuals', problems).keys()), manualPaths, problems);

  const goals = await listFileNames(root, GOALS_DIR, problems);
  const goalPaths = new Set(goals.filter((name) => /^(goal|program)--[a-z0-9]+(?:-[a-z0-9]+)*\.yaml$/.test(name))
    .map((name) => `${GOALS_DIR}/${name}`));
  const queuePaths = new Set(goalPaths);
  if (goals.includes('goals.yaml')) queuePaths.add(QUEUE_FILE);
  checkPaths('goals', new Set(indexEntries(index, 'goals', problems).keys()), queuePaths, problems, [QUEUE_FILE]);

  const specs = await listFileNames(root, 'specs', problems);
  const actualSpecs = new Set(specs.filter((name) => name.endsWith('.md')).map((name) => `specs/${name}`));
  const registeredSpecs = specPaths(index, problems);
  checkPaths('specs', registeredSpecs, actualSpecs, problems);
  return { problems, manualIds, specPaths: registeredSpecs, goalPaths };
}

/** Structural checks only: intent conflicts and dependency priority need human review. */
export async function checkQueue(root = REPO_ROOT): Promise<Problem[]> {
  const problems: Problem[] = [];
  const indexFile = QUEUE_FILE;
  const raw = await readYaml(root, indexFile, problems);
  if (raw === undefined) return problems;
  const entries: unknown = Array.isArray(raw) ? raw : asRecord(raw)?.['goals'];
  if (!Array.isArray(entries)) return [error(indexFile, 'ожидается список goals')];
  const nodes = new Map<string, { file: string; deps: string[] }>();
  const files = new Set<string>();
  const statuses = new Set<unknown>(['active', 'planned', 'paused']);
  const priorities = ['blocker', 'high', 'medium', 'low'];

  async function visit(rawEntry: unknown, parent?: string): Promise<void> {
    const entry = asRecord(rawEntry);
    if (!entry || !isId(entry['key'])) {
      problems.push(error(indexFile, 'запись: нет допустимого key'));
      return;
    }
    const key = entry['key'];
    const program = entry['kind'] === 'program';
    const expected = `${program ? 'program' : 'goal'}--${key}.yaml`;
    if (entry['file'] !== expected) {
      problems.push(error(indexFile, `${key}: file должен быть ${expected}`));
      return;
    }
    if (nodes.has(key) || files.has(expected)) {
      problems.push(error(indexFile, `${key}: дубликат key/file`));
      return;
    }
    const file = `${GOALS_DIR}/${expected}`;
    files.add(expected);
    nodes.set(key, { file, deps: [] });
    if (!statuses.has(entry['status'])) problems.push(error(indexFile, `${key}: недопустимый status`));
    if (!singleLine(entry['one_liner'])) problems.push(error(indexFile, `${key}: нужен однострочный one_liner`));
    if (entry['kind'] !== undefined && !program) problems.push(error(indexFile, `${key}: неизвестный kind`));
    if (parent && program) problems.push(error(indexFile, `${key}: вложенная программа недопустима`));
    const data = await readYamlObject(root, file, problems);
    if (data) {
      if (data['key'] !== key) problems.push(error(file, 'key не совпадает с индексом'));
      if (data['status'] !== entry['status'] || !statuses.has(data['status'])) {
        problems.push(error(file, 'status не совпадает с индексом или недопустим'));
      }
      if ((data['kind'] === 'program') !== program || (data['kind'] !== undefined && data['kind'] !== 'program')) {
        problems.push(error(file, 'kind не совпадает с индексом'));
      }
      if (data['program'] !== parent) problems.push(error(file, 'program membership не совпадает с индексом'));
      for (const field of ['title', 'why', 'description']) {
        if (!nonempty(data[field])) problems.push(error(file, `нет непустого поля "${field}"`));
      }
      const tasks = asRecord(data['tasks']);
      if (!tasks) problems.push(error(file, 'нет объекта tasks'));
      else {
        for (const priority of Object.keys(tasks)) {
          if (!priorities.includes(priority)) problems.push(error(file, `tasks: неизвестный приоритет ${priority}`));
        }
        for (const priority of priorities) {
          const tasksAtPriority = tasks[priority];
          if (!Array.isArray(tasksAtPriority) || tasksAtPriority.some((task) => !nonempty(task))) {
            problems.push(error(file, `tasks.${priority}: ожидается список непустых строк`));
          }
        }
      }
      const deps = data['depends_on'];
      if (!Array.isArray(deps) || !deps.every(isId)) {
        problems.push(error(file, 'depends_on: ожидается список ключей'));
      } else nodes.set(key, { file, deps });
    }
    if (program) {
      if (!Array.isArray(entry['subgoals'])) problems.push(error(indexFile, `${key}: нет списка subgoals`));
      else for (const child of entry['subgoals']) await visit(child, key);
    } else if (entry['subgoals'] !== undefined) problems.push(error(indexFile, `${key}: subgoals только у программы`));
  }
  for (const entry of entries) await visit(entry);
  for (const name of await listFileNames(root, GOALS_DIR, problems)) {
    if (/^(goal|program)--.*\.ya?ml$/.test(name) && !files.has(name)) {
      problems.push(error(indexFile, `${name}: файл не включён в индекс`));
    }
  }
  const active = new Set<string>();
  const visited = new Set<string>();
  function walk(key: string): void {
    const node = nodes.get(key);
    if (!node || visited.has(key)) return;
    if (active.has(key)) {
      problems.push(error(node.file, `цикл depends_on: ${[...active, key].join(' → ')}`));
      return;
    }
    active.add(key);
    for (const dep of node.deps) {
      if (!nodes.has(dep)) problems.push(error(node.file, `depends_on: неизвестный key ${dep}`));
      else walk(dep);
    }
    active.delete(key);
    visited.add(key);
  }
  for (const key of nodes.keys()) walk(key);
  return problems;
}
