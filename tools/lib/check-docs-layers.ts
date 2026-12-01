import { stat } from 'node:fs/promises';
import { join } from 'node:path';

import { stringify } from 'yaml';

import {
  asRecord, isCalendarDate, isId, nonempty, PROJECT_FILE, readYamlObject, singleLine, structureDir,
  type StructureKey, type YamlRecord,
} from './docs-model.ts';
import { fileExists } from './packages.ts';
import { error, warning, type Problem } from './problems.ts';

interface DataRecord {
  readonly id: string;
  readonly file: string;
  readonly data: YamlRecord;
  readonly namespace: string | null;
}

/** ai data check сверяет схемы и полноту индексов. Здесь нужны реальные записи, а не число строк индекса. */
async function loadStructure(
  root: string, key: StructureKey, namespaces: ReadonlySet<string>, problems: Problem[],
): Promise<Map<string, DataRecord>> {
  const records = new Map<string, DataRecord>();
  const dir = structureDir(key);
  const schemaFile = `${dir}/schema.json`;
  const schema = await stat(join(root, schemaFile)).catch(() => null);
  if (!schema?.isFile() || schema.size === 0) problems.push(error(schemaFile, 'нет непустой схемы структуры'));

  const indexFile = `${dir}/index.yaml`;
  const index = await readYamlObject(root, indexFile, problems);
  if (!index) return records;
  const namespace = index['namespace'];
  if ((key === 'engine-facts' || namespace !== undefined) && (!isId(namespace) || !namespaces.has(namespace))) {
    problems.push(error(indexFile, 'namespace структуры не объявлен в .oc/project.yml'));
  }
  const rows = index['records'];
  if (!Array.isArray(rows) || rows.length === 0) {
    problems.push(error(indexFile, 'обязательная структура должна содержать непустой список records'));
    return records;
  }
  for (const [i, raw] of rows.entries()) {
    const row = asRecord(raw);
    const id = row?.['id'];
    if (!isId(id) || row?.['file'] !== `${id}.yml`) {
      problems.push(error(indexFile, `records[${i}]: нужны id и совпадающее имя файла <id>.yml`));
      continue;
    }
    if (records.has(id)) {
      problems.push(error(indexFile, `records: дубликат id "${id}"`));
      continue;
    }
    const file = `${dir}/${id}.yml`;
    const data = await readYamlObject(root, file, problems);
    if (!data) continue;
    if (data['id'] !== id) {
      problems.push(error(file, `id не совпадает с именем файла "${id}.yml"`));
      continue;
    }
    if (!singleLine(data['title'])) problems.push(error(file, 'нет однострочного title'));
    // У тем движка namespace принадлежит индексу структуры, у компонентов и кейсов — самой записи.
    const ns = key === 'engine-facts' ? namespace : data['namespace'];
    if (key !== 'engine-facts') {
      if (!isId(ns)) problems.push(error(file, 'нужен namespace в kebab-case'));
      else if (!namespaces.has(ns)) problems.push(error(file, `namespace "${ns}" не объявлен в .oc/project.yml`));
    }
    records.set(id, { id, file, data, namespace: typeof ns === 'string' ? ns : null });
  }
  return records;
}

function references(
  item: DataRecord, field: string, problems: Problem[], format: 'id' | 'path' = 'id', required = false,
): string[] {
  const refs = item.data[field];
  if (refs === undefined && !required) return [];
  if (!Array.isArray(refs) || !refs.every(format === 'id' ? isId : singleLine)) {
    problems.push(error(item.file, `${field}: ожидается список ${format === 'id' ? 'id' : 'путей'}`));
    return [];
  }
  if (new Set(refs).size !== refs.length) problems.push(error(item.file, `${field}: дубликат ссылки`));
  return refs;
}

function hasReference(item: DataRecord, field: string, id: string): boolean {
  const refs = item.data[field];
  return Array.isArray(refs) && refs.includes(id);
}

function checkBacklinks(
  item: DataRecord, field: string, targets: ReadonlyMap<string, DataRecord>, inverse: string,
  problems: Problem[],
): DataRecord[] {
  const linked: DataRecord[] = [];
  for (const ref of references(item, field, problems, 'id', true)) {
    const target = targets.get(ref);
    if (!target) {
      problems.push(error(item.file, `${field}: неизвестный id "${ref}"`));
      continue;
    }
    if (!hasReference(target, inverse, item.id)) {
      problems.push(error(item.file, `${field}: у "${ref}" нет обратной ссылки ${inverse} на "${item.id}"`));
    }
    linked.push(target);
  }
  return linked;
}

function checkFeatureCoverage(component: DataRecord, cases: readonly DataRecord[], problems: Problem[]): void {
  const enabled = references(component, 'features_enabled', problems);
  if (enabled.length === 0) return;
  // Явная ссылка засчитывается целиком. Для текста кейса сохраняем эвристику по словам длиннее трёх букв.
  const text = cases.map(({ data: { feature_refs: _refs, ...description } }) => stringify(description))
    .join('\n').toLowerCase();
  for (const feature of enabled) {
    if (cases.some((item) => hasReference(item, 'feature_refs', feature))) continue;
    const words = feature.split(/[-_]/).filter((word) => word.length > 3);
    if (words.length > 0 && !words.some((word) => text.includes(word))) {
      problems.push(warning(component.file, `features_enabled "${feature}" не отражён ни в одном связанном кейсе`));
    }
  }
}

function checkVerification({ data, file }: DataRecord, problems: Problem[]): void {
  const components = data['components'];
  if (Array.isArray(components) && components.length === 0) {
    problems.push(error(file, 'components: кейс должен ссылаться хотя бы на один компонент'));
  }
  const verified = data['verified'];
  const date = data['verified_at'];
  if (typeof verified !== 'boolean') {
    problems.push(error(file, 'verified должно быть true/false'));
  } else if (verified && !isCalendarDate(date)) {
    problems.push(error(file, 'verified: true требует календарную дату verified_at в формате YYYY-MM-DD'));
  } else if (!verified && date !== null) {
    problems.push(error(file, 'verified: false требует verified_at: null'));
  }
  if (!nonempty(data['verified_note'])) problems.push(error(file, 'verified_note: нужна причина статуса'));

  const scenarios = data['scenarios'];
  if (!Array.isArray(scenarios) || scenarios.length === 0) {
    problems.push(error(file, 'нет непустого списка scenarios'));
    return;
  }
  for (const [i, raw] of scenarios.entries()) {
    const scenario = asRecord(raw);
    for (const field of ['given', 'when', 'then']) {
      if (!nonempty(scenario?.[field])) problems.push(error(file, `scenarios[${i}]: нужно непустое ${field}`));
    }
  }
}

function checkFacts({ data, file }: DataRecord, problems: Problem[]): void {
  const facts = data['facts'];
  if (!Array.isArray(facts) || facts.length === 0) {
    problems.push(error(file, 'нет непустого списка facts'));
    return;
  }
  for (const [i, raw] of facts.entries()) {
    const fact = asRecord(raw);
    if (!nonempty(fact?.['claim']) || !nonempty(fact?.['checked_on'])) {
      problems.push(error(file, `facts[${i}]: нужны claim и checked_on`));
    }
  }
}

function checkNamespaceSizes(records: Iterable<DataRecord>, label: string, limit: number, problems: Problem[]): void {
  const counts = new Map<string, number>();
  for (const { namespace } of records) {
    if (namespace !== null) counts.set(namespace, (counts.get(namespace) ?? 0) + 1);
  }
  for (const [ns, count] of counts) {
    if (count > limit) {
      problems.push(warning(PROJECT_FILE, `namespace "${ns}": ${count} ${label}, порог ${limit} — обсудить дробление`));
    }
  }
}

function checkSpec(item: DataRecord, paths: ReadonlySet<string>, problems: Problem[]): void {
  const path = item.data['spec'];
  if (path !== undefined && (!nonempty(path) || !paths.has(path))) {
    problems.push(error(item.file, 'spec: нет регистрации пути в .oc/index.yml:specs'));
  }
}

export async function checkLayers(
  root: string, namespaces: ReadonlySet<string>,
  index: { manualIds: ReadonlySet<string>; specPaths: ReadonlySet<string>; goalPaths: ReadonlySet<string> },
) {
  const problems: Problem[] = [];
  const components = await loadStructure(root, 'components', namespaces, problems);
  const cases = await loadStructure(root, 'verification-cases', namespaces, problems);
  const engineFacts = await loadStructure(root, 'engine-facts', namespaces, problems);

  const engineFiles = new Set([...engineFacts.values()].map((item) => item.file));
  for (const item of components.values()) {
    const linkedCases = checkBacklinks(item, 'verification_cases', cases, 'components', problems);
    checkFeatureCoverage(item, linkedCases, problems);
    if (!nonempty(item.data['kind'])) problems.push(error(item.file, 'нет непустого kind компонента'));
    if (item.data['spec'] !== 'none') checkSpec(item, index.specPaths, problems);
    for (const ref of references(item, 'components', problems)) {
      if (!components.has(ref)) problems.push(error(item.file, `components: неизвестный id "${ref}"`));
    }
    const evidence = item.data['engine_evidence'];
    if (evidence !== undefined && (!nonempty(evidence) || !engineFiles.has(evidence))) {
      problems.push(error(item.file, 'engine_evidence должен вести к записи .oc/data/engine-facts/<id>.yml'));
    }
    for (const ref of references(item, 'manuals', problems)) {
      if (!index.manualIds.has(ref)) problems.push(error(item.file, `manuals: нет файла .oc/manuals/${ref}.md`));
    }
    for (const ref of references(item, 'engine_facts', problems)) {
      if (!engineFacts.has(ref)) problems.push(error(item.file, `engine_facts: неизвестный id "${ref}"`));
    }
    for (const ref of references(item, 'skills', problems)) {
      const file = `.agents/skills/${ref}/SKILL.md`;
      if (!(await fileExists(join(root, file)))) problems.push(error(item.file, `skills: нет файла "${file}"`));
    }
    for (const path of references(item, 'goals', problems, 'path')) {
      if (!index.goalPaths.has(path)) problems.push(error(item.file, `goals: нет файла цели или программы "${path}"`));
    }
  }
  for (const item of cases.values()) {
    const owners = checkBacklinks(item, 'components', components, 'verification_cases', problems);
    for (const ref of references(item, 'feature_refs', problems)) {
      if (!owners.some((owner) => hasReference(owner, 'features_enabled', ref))) {
        problems.push(error(item.file, `feature_refs: "${ref}" нет в features_enabled связанных компонентов`));
      }
    }
    checkSpec(item, index.specPaths, problems);
    checkVerification(item, problems);
  }
  for (const item of engineFacts.values()) checkFacts(item, problems);
  checkNamespaceSizes([...components.values(), ...engineFacts.values()], 'описаний', 7, problems);
  checkNamespaceSizes(cases.values(), 'кейсов', 100, problems);

  return { problems, componentCount: components.size, caseCount: cases.size, engineTopicCount: engineFacts.size };
}
