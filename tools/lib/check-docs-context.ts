import { asRecord, isCalendarDate, isId, nonempty, PROJECT_FILE, readYamlObject, singleLine } from './docs-model.ts';
import { REPO_ROOT } from './packages.ts';
import { error, type Problem } from './problems.ts';

const CONTRACT = 'agent-operational-contract-v2-1';
// provides.skills контракта; дополнительные исходные skills тоже могут иметь checkpoint.
const REQUIRED_SKILLS = [
  'flow', 'project-docs', 'data-structures', 'goals', 'manuals', 'contract-setup', 'source-sync', 'skill-builder',
] as const;

function isSha256(value: unknown): boolean {
  return typeof value === 'string' && /^[a-f0-9]{64}$/i.test(value);
}

/** Формат локальных checkpoints. Сверка байтов поставки выполняется при синхронизации. */
export async function checkProject(root = REPO_ROOT) {
  const problems: Problem[] = [];
  const namespaces = new Set<string>();
  const project = await readYamlObject(root, PROJECT_FILE, problems);
  if (!project) return { problems, namespaces };

  for (const field of ['name', 'summary']) {
    if (!singleLine(project[field])) problems.push(error(PROJECT_FILE, `${field}: нужна непустая строка`));
  }
  for (const field of ['stack', 'reality']) {
    const values = project[field];
    if (!Array.isArray(values) || values.length === 0 || !values.every(singleLine)) {
      problems.push(error(PROJECT_FILE, `${field}: нужен непустой список строк`));
    }
  }

  if (!singleLine(asRecord(project['license'])?.['mod_portal_enum'])) {
    problems.push(error(PROJECT_FILE, 'license.mod_portal_enum: нужен идентификатор лицензии для публикации'));
  }

  const declared = asRecord(project['namespaces']);
  if (!declared || Object.keys(declared).length === 0) {
    problems.push(error(PROJECT_FILE, 'нет непустого блока namespaces'));
  } else {
    for (const [key, description] of Object.entries(declared)) {
      if (!isId(key) || !nonempty(description)) {
        problems.push(error(PROJECT_FILE, `namespaces/${key}: нужны ключ и описание области`));
      }
      namespaces.add(key);
    }
  }

  const sync = asRecord(project['sync']);
  const contract = asRecord(sync?.['contract']);
  if (!nonempty(sync?.['index_source'])) problems.push(error(PROJECT_FILE, 'нет sync.index_source'));
  if (!isSha256(sync?.['index_sha'])) problems.push(error(PROJECT_FILE, 'sync.index_sha: ожидается SHA-256'));
  if (contract?.['key'] !== CONTRACT) {
    problems.push(error(PROJECT_FILE, `sync.contract.key: ожидается ${CONTRACT}`));
  }
  if (!isSha256(contract?.['synced_sha'])) {
    problems.push(error(PROJECT_FILE, 'sync.contract.synced_sha: ожидается SHA-256'));
  }
  if (!isCalendarDate(contract?.['synced_at'])) {
    problems.push(error(PROJECT_FILE, 'sync.contract.synced_at: нужна календарная дата YYYY-MM-DD'));
  }

  const skills = asRecord(asRecord(contract?.['parts'])?.['skills']);
  if (!skills) {
    problems.push(error(PROJECT_FILE, 'нет карты sync.contract.parts.skills'));
  } else {
    for (const name of REQUIRED_SKILLS) {
      if (!Object.hasOwn(skills, name)) {
        problems.push(error(PROJECT_FILE, `sync.contract.parts.skills: нет обязательного ${name}`));
      }
    }
    for (const [name, sha] of Object.entries(skills)) {
      if (!isSha256(sha)) problems.push(error(PROJECT_FILE, `sync.contract.parts.skills.${name}: ожидается SHA-256`));
    }
  }
  return { problems, namespaces };
}
