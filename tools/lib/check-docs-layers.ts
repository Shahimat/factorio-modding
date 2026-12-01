import { stat } from 'node:fs/promises';
import { isAbsolute, join } from 'node:path';

import { stringify } from 'yaml';

import { checkSkillLink } from './check-docs-navigation.ts';
import {
  asRecord, isCalendarDate, isId, nonempty, PROJECT_FILE, readYamlObject, singleLine, structureDir,
  type StructureKey, type YamlRecord,
} from './docs-model.ts';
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
    if (key !== 'portal-publications' && !singleLine(data['title'])) problems.push(error(file, 'нет однострочного title'));
    const recordNamespace = key === 'components' || key === 'verification-cases';
    const ns = recordNamespace ? data['namespace'] : namespace;
    if (recordNamespace) {
      if (!isId(ns)) problems.push(error(file, 'нужен namespace в kebab-case'));
      else if (!namespaces.has(ns)) problems.push(error(file, `namespace "${ns}" не объявлен в .oc/project.yml`));
    }
    records.set(id, { id, file, data, namespace: typeof ns === 'string' ? ns : null });
  }
  return records;
}

function references(
  item: Pick<DataRecord, 'file' | 'data'>, field: string, problems: Problem[], format: 'id' | 'text' = 'id', required = false,
): string[] {
  const refs = item.data[field];
  if (refs === undefined && !required) return [];
  if (!Array.isArray(refs) || !refs.every(format === 'id' ? isId : singleLine)) {
    problems.push(error(item.file, `${field}: ожидается список ${format === 'id' ? 'id' : 'строк'}`));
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
  const text = cases.map(({ data: { feature_refs: _refs, spec_points: _points, ...description } }) => stringify(description))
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

/** Указатель на сегодняшнюю реализацию должен разрешаться в рабочем дереве. */
async function checkLocalPath(
  root: string, file: string, field: string, path: unknown, allowDirectory: boolean, problems: Problem[],
): Promise<void> {
  if (!singleLine(path) || isAbsolute(path) || path.includes('\\') || path.split('/').includes('..')) {
    problems.push(error(file, `${field}: нужен относительный путь внутри репозитория`));
    return;
  }
  const target = await stat(join(root, path)).catch(() => null);
  if (!target || !(target.isFile() || (allowDirectory && target.isDirectory()))) {
    problems.push(error(file, `${field}: не найден ${allowDirectory ? 'файл или каталог' : 'файл'} "${path}"`));
  }
}

async function checkMechanics(
  root: string, mechanics: ReadonlyMap<string, DataRecord>, components: ReadonlyMap<string, DataRecord>, problems: Problem[],
): Promise<void> {
  for (const { file, data } of mechanics.values()) {
    const uses = data['used_by'];
    if (!Array.isArray(uses) || uses.length === 0) {
      problems.push(error(file, 'used_by: нужна ссылка на реальное применение механики'));
      continue;
    }
    for (const [i, use] of uses.entries()) {
      const link = asRecord(use);
      const owner = link?.['component'];
      if (!isId(owner) || !components.has(owner)) {
        problems.push(error(file, `used_by[${i}].component: неизвестный компонент "${owner}"`));
      }
      await checkLocalPath(root, file, `used_by[${i}].source`, link?.['source'], false, problems);
    }
  }
}

function indexSpecPoints(
  specs: ReadonlyMap<string, DataRecord>, components: ReadonlyMap<string, DataRecord>,
  mechanics: ReadonlyMap<string, DataRecord>, problems: Problem[],
): Map<string, DataRecord> {
  const points = new Map<string, DataRecord>();
  for (const spec of specs.values()) {
    const owner = spec.data['component'];
    if (!isId(owner) || !components.has(owner)) problems.push(error(spec.file, `component: неизвестный компонент "${owner}"`));
    const rows = spec.data['points'];
    if (!Array.isArray(rows) || rows.length === 0) {
      problems.push(error(spec.file, 'points: нужен непустой список требований'));
      continue;
    }
    for (const [i, row] of rows.entries()) {
      const point = asRecord(row);
      if (!point || !isId(point['id']) || !nonempty(point['rule'])) {
        problems.push(error(spec.file, `points[${i}]: нужны id и непустое rule`));
        continue;
      }
      const address = `${spec.id}#${point['id']}`;
      if (points.has(address)) problems.push(error(spec.file, `points: дубликат id "${point['id']}"`));
      points.set(address, spec);
      for (const ref of references({ data: point, file: spec.file }, 'mechanics', problems)) {
        if (!mechanics.has(ref)) problems.push(error(spec.file, `${address}: неизвестная механика "${ref}"`));
      }
    }
  }
  return points;
}

function checkPublications(
  publications: ReadonlyMap<string, DataRecord>, components: ReadonlyMap<string, DataRecord>, problems: Problem[],
): void {
  for (const { id, file, data } of publications.values()) {
    if (components.get(id)?.data['kind'] !== 'mod') problems.push(error(file, `id: "${id}" не соответствует компоненту-моду`));
    if (!isCalendarDate(data['checked_at'])) problems.push(error(file, 'checked_at: нужна календарная дата снимка'));
    const releases = data['releases'];
    if (!Array.isArray(releases) || releases.length === 0) {
      problems.push(error(file, 'releases: нужен непустой список выпусков'));
      continue;
    }
    const versions = new Set<string>();
    for (const [i, raw] of releases.entries()) {
      const release = asRecord(raw);
      const version = release?.['version'];
      if (!singleLine(version) || !isCalendarDate(release?.['date'])) {
        problems.push(error(file, `releases[${i}]: нужны version и календарная дата date`));
        continue;
      }
      if (versions.has(version)) problems.push(error(file, `releases: версия "${version}" повторяется`));
      versions.add(version);
    }
  }
}

export async function checkLayers(
  root: string, namespaces: ReadonlySet<string>,
  index: { manualIds: ReadonlySet<string>; goalPaths: ReadonlySet<string> },
) {
  const problems: Problem[] = [];
  const components = await loadStructure(root, 'components', namespaces, problems);
  const cases = await loadStructure(root, 'verification-cases', namespaces, problems);
  const engineFacts = await loadStructure(root, 'engine-facts', namespaces, problems);
  const specs = await loadStructure(root, 'specs', namespaces, problems);
  const mechanics = await loadStructure(root, 'mechanics', namespaces, problems);
  const publications = await loadStructure(root, 'portal-publications', namespaces, problems);
  const points = indexSpecPoints(specs, components, mechanics, problems);
  await checkMechanics(root, mechanics, components, problems);
  checkPublications(publications, components, problems);

  for (const item of components.values()) {
    const linkedCases = checkBacklinks(item, 'verification_cases', cases, 'components', problems);
    checkFeatureCoverage(item, linkedCases, problems);
    if (!nonempty(item.data['kind'])) problems.push(error(item.file, 'нет непустого kind компонента'));
    for (const path of Object.keys(asRecord(item.data['paths']) ?? {})) {
      await checkLocalPath(root, item.file, 'paths', path, true, problems);
    }
    for (const ref of references(item, 'components', problems)) {
      if (!components.has(ref)) problems.push(error(item.file, `components: неизвестный id "${ref}"`));
    }
    for (const ref of references(item, 'manuals', problems)) {
      if (!index.manualIds.has(ref)) problems.push(error(item.file, `manuals: нет файла .oc/manuals/${ref}.md`));
    }
    for (const ref of references(item, 'engine_facts', problems)) {
      if (!engineFacts.has(ref)) problems.push(error(item.file, `engine_facts: неизвестный id "${ref}"`));
    }
    for (const ref of references(item, 'skills', problems)) {
      await checkSkillLink(root, item.file, 'skills', ref, problems);
    }
    for (const path of references(item, 'goals', problems, 'text')) {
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
    for (const ref of references(item, 'spec_points', problems, 'text')) {
      const spec = points.get(ref);
      if (!spec) problems.push(error(item.file, `spec_points: неизвестный пункт "${ref}"`));
      else if (!owners.some((owner) => owner.id === spec.data['component'])) {
        problems.push(error(item.file, `spec_points: владелец "${ref}" не входит в components кейса`));
      }
    }
    checkVerification(item, problems);
  }
  for (const item of engineFacts.values()) checkFacts(item, problems);
  checkNamespaceSizes([...components.values(), ...engineFacts.values()], 'описаний', 7, problems);
  checkNamespaceSizes(cases.values(), 'кейсов', 100, problems);

  return {
    problems, componentCount: components.size, caseCount: cases.size, engineTopicCount: engineFacts.size,
    specCount: specs.size, pointCount: points.size, mechanicCount: mechanics.size, publicationCount: publications.size,
  };
}
