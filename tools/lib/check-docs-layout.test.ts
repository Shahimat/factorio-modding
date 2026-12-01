import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { rm } from 'node:fs/promises';
import { join } from 'node:path';
import { test } from 'node:test';
import { promisify } from 'node:util';

import { checkProject } from './check-docs-context.ts';
import { entry, fixture, goal, populatedFixture } from './check-docs-fixture.ts';
import { checkLayers } from './check-docs-layers.ts';
import { checkIndex, checkQueue } from './check-docs-navigation.ts';
import { REPO_ROOT } from './packages.ts';
import { countErrors, type Problem } from './problems.ts';

async function layers(root: string) {
  const project = await checkProject(root);
  const index = await checkIndex(root);
  return checkLayers(root, project.namespaces, index);
}

function expectError(problems: Problem[], file: string, message: RegExp): void {
  assert.ok(problems.some((p) => p.severity === 'error' && p.file === file && message.test(p.message)),
    `${file} ${message}: ${JSON.stringify(problems)}`);
}

const componentFile = '.oc/data/components/sample.yml';
const caseFile = '.oc/data/verification-cases/works.yml';
const topicFile = '.oc/data/engine-facts/engine-sample.yml';

test('discovers and checks real records in all three structures on an isolated root', async (t) => {
  const { root } = await populatedFixture(t);
  const { stdout } = await promisify(execFile)(join(REPO_ROOT, 'node_modules/.bin/ai'), ['data', 'check'], { cwd: root });
  assert.match(stdout, /\b3 structures, 3 records\b/);
  assert.deepEqual((await checkProject(root)).problems, []);
  assert.deepEqual((await checkIndex(root)).problems, []);
  assert.deepEqual(await checkQueue(root), []);
  assert.deepEqual(await layers(root), { problems: [], componentCount: 1, caseCount: 1, engineTopicCount: 1 });
});

test('legacy docs and context cannot make a missing .oc pass', async (t) => {
  const { root, put, text } = await fixture(t);
  // Regression: a missing directory was read as an empty successful scan.
  await put('context/project.yml', { namespaces: { fixture: 'Fixture' } });
  await put('context/index.yml', { namespaces: { fixture: {} }, conventions: {} });
  await put('context/views/goals.yaml', { goals: [] });
  await put('docs/entities/sample.yml', { id: 'sample', namespace: 'fixture', behaviors: ['works'] });
  await put('docs/behavior/works.yml', { id: 'works', entities: ['sample'] });
  await text('docs/manuals/setup.md', '# Setup\n');
  expectError((await checkProject(root)).problems, '.oc/project.yml', /не читается/);
  expectError((await checkIndex(root)).problems, '.oc/index.yml', /не читается/);
  expectError(await checkQueue(root), '.oc/goals/goals.yaml', /не читается/);
  const result = await layers(root);
  for (const key of ['components', 'verification-cases', 'engine-facts']) {
    expectError(result.problems, `.oc/data/${key}/index.yaml`, /не читается/);
  }
  assert.equal(result.componentCount + result.caseCount + result.engineTopicCount, 0);
});

test('neither metadata alone nor an index row without its record counts as populated', async (t) => {
  const { root, put, text } = await populatedFixture(t);
  for (const key of ['components', 'verification-cases', 'engine-facts']) {
    await put(`.oc/data/${key}/index.yaml`, { key, records: [] });
  }
  let result = await layers(root);
  for (const key of ['components', 'verification-cases', 'engine-facts']) {
    expectError(result.problems, `.oc/data/${key}/index.yaml`, /непустой список records/);
  }
  await put('.oc/data/components/index.yaml', { records: [{ id: 'missing', file: 'missing.yml' }] });
  await text('.oc/data/components/schema.json', '');
  result = await layers(root);
  expectError(result.problems, '.oc/data/components/missing.yml', /не читается/);
  expectError(result.problems, '.oc/data/components/schema.json', /схемы/);
  assert.equal(result.componentCount, 0);
});

test('malformed, misnamed and duplicate record IDs cannot form valid links', async (t) => {
  const { root, put, text, component } = await populatedFixture(t);
  const file = '.oc/data/components/index.yaml';
  const row = { id: 'sample', file: 'sample.yml', summary: 'Sample' };
  await put(file, { records: [row, row, { ...row, file: '../sample.yml' }] });
  let result = await layers(root);
  expectError(result.problems, file, /дубликат/);
  expectError(result.problems, file, /имя файла/);
  await put(componentFile, { ...component, id: 'someone-else' });
  expectError((await layers(root)).problems, componentFile, /не совпадает/);
  await text(componentFile, 'id: [broken\n');
  result = await layers(root);
  expectError(result.problems, componentFile, /не парсится/);
  assert.equal(result.componentCount, 0);
});

test('requires a reciprocal link for each declared component and verification case ID', async (t) => {
  const { root, put, component, verificationCase } = await populatedFixture(t);
  await put(caseFile, { ...verificationCase, components: [] });
  const orphan = await layers(root);
  expectError(orphan.problems, componentFile, /обратной ссылки components/);
  expectError(orphan.problems, caseFile, /хотя бы на один компонент/);
  await put(caseFile, verificationCase);
  await put(componentFile, { ...component, verification_cases: [] });
  expectError((await layers(root)).problems, caseFile, /обратной ссылки verification_cases/);
  await put(caseFile, { ...verificationCase, components: ['absent-component'] });
  await put(componentFile, { ...component, verification_cases: ['absent-case'] });
  const result = await layers(root);
  expectError(result.problems, caseFile, /absent-component/);
  expectError(result.problems, componentFile, /absent-case/);
});

test('reference lists reject wrong types, duplicates, unknown manuals and engine IDs', async (t) => {
  const { root, put, component, verificationCase } = await populatedFixture(t);
  await put(componentFile, {
    ...component, verification_cases: 'works', manuals: ['absent'], engine_facts: ['engine-absent'],
    components: ['absent-related'], engine_evidence: '.oc/data/engine-facts/absent.yml',
  });
  await put(caseFile, { ...verificationCase, components: ['sample', 2] });
  const result = await layers(root);
  expectError(result.problems, componentFile, /verification_cases:.*список id/);
  expectError(result.problems, caseFile, /components:.*список id/);
  expectError(result.problems, componentFile, /manuals\/absent\.md/);
  expectError(result.problems, componentFile, /engine-absent/);
  expectError(result.problems, componentFile, /engine_evidence/);
  expectError(result.problems, componentFile, /absent-related/);
  await put(componentFile, { ...component, manuals: ['setup', 'setup'] });
  expectError((await layers(root)).problems, componentFile, /manuals: дубликат/);
});

test('enabled features use exact feature_refs or words in linked cases; absence only warns', async (t) => {
  const { root, structure, component, verificationCase } = await populatedFixture(t);
  // Regression: the migration lost the warning even when only an unrelated case mentioned the feature.
  await structure('components', [
    { ...component, features_enabled: ['explicit-quota', 'buffer-size', 'gui-api', 'slotted-quota', 'silent-handoff'] },
    { ...component, id: 'outside', verification_cases: ['elsewhere'] },
  ]);
  await structure('verification-cases', [
    { ...verificationCase, feature_refs: ['explicit-quota'], scenarios: [{ given: 'a BUFFER', when: 'action', then: 'output' }] },
    { ...verificationCase, id: 'elsewhere', components: ['outside'], scenarios: [{ given: 'handoff', when: 'action', then: 'output' }] },
  ]);
  const { problems } = await layers(root);
  assert.equal(countErrors(problems), 0);
  assert.equal(problems.length, 2);
  for (const id of ['slotted-quota', 'silent-handoff']) {
    assert.ok(problems.some((p) => p.file === componentFile && p.severity === 'warning' && p.message.includes(`"${id}"`)), id);
  }
});

test('explicit feature_refs must exist on at least one linked component, regardless of textual matches', async (t) => {
  const { root, put, structure, component, verificationCase } = await populatedFixture(t);
  await structure('components', [
    component,
    { ...component, id: 'partner', features_enabled: ['shared-counter'] },
    { ...component, id: 'outside', verification_cases: ['elsewhere'], features_enabled: ['foreign-counter'] },
  ]);
  const joint = { ...verificationCase, components: ['sample', 'partner'], feature_refs: ['shared-counter'] };
  await structure('verification-cases', [
    joint, { ...verificationCase, id: 'elsewhere', components: ['outside'], feature_refs: ['foreign-counter'] },
  ]);
  assert.deepEqual((await layers(root)).problems, []);
  await put(caseFile, { ...joint, feature_refs: ['shared-counter', 'foreign-counter', 'unknown-counter'] });
  const { problems } = await layers(root);
  assert.equal(countErrors(problems), 2);
  expectError(problems, caseFile, /feature_refs:.*foreign-counter/);
  expectError(problems, caseFile, /feature_refs:.*unknown-counter/);
});

test('component skill links need SKILL.md; goal links need real goal or program files under .oc/goals', async (t) => {
  const { root, put, text, component } = await populatedFixture(t);
  const skillFile = '.agents/skills/local-rule/SKILL.md';
  const goalFile = '.oc/goals/goal--child.yaml';
  const programFile = '.oc/goals/program--platform.yaml';
  await text(skillFile, '# Local rule\n');
  await put(goalFile, goal('child', { program: 'platform' }));
  await put(programFile, goal('platform', { kind: 'program' }));
  await put('.oc/goals/goals.yaml', { goals: [
    entry('platform', { file: 'program--platform.yaml', kind: 'program', subgoals: [entry('child')] }),
  ] });
  const linked = { ...component, skills: ['local-rule'], goals: [goalFile, programFile] };
  await put(componentFile, linked);
  assert.deepEqual((await layers(root)).problems, []);
  assert.deepEqual(await checkQueue(root), []);

  // A directory, a legacy convention and the queue's index are not replacements for the referenced files.
  await rm(join(root, skillFile));
  await text(`${skillFile}/README.md`, '# Directory only\n');
  await put('context/conventions/local-rule.yml', { key: 'local-rule' });
  await rm(join(root, goalFile));
  await put('context/views/goal--child.yaml', goal('child'));
  await put(componentFile, { ...linked, goals: [goalFile, programFile, '.oc/goals/goals.yaml', 'context/views/goal--child.yaml'] });
  const { problems } = await layers(root);
  assert.equal(countErrors(problems), 4);
  expectError(problems, componentFile, /skills:.*local-rule\/SKILL\.md/);
  expectError(problems, componentFile, /goals:.*\.oc\/goals\/goal--child\.yaml/);
  expectError(problems, componentFile, /goals:.*\.oc\/goals\/goals\.yaml/);
  expectError(problems, componentFile, /goals:.*context\/views/);
});

test('a spec used by a component or case must be registered; a component may have no spec', async (t) => {
  const { root, put, component, verificationCase } = await populatedFixture(t);
  await put(componentFile, { ...component, spec: 'none' });
  assert.deepEqual((await layers(root)).problems, []);
  await put(componentFile, { ...component, spec: 'specs/missing.md' });
  await put(caseFile, { ...verificationCase, spec: 'specs/other.md' });
  const { problems } = await layers(root);
  expectError(problems, componentFile, /нет регистрации пути/);
  expectError(problems, caseFile, /нет регистрации пути/);
});

test('checks record and structure namespaces, required text and real observations', async (t) => {
  const { root, put, component, topic, verificationCase } = await populatedFixture(t);
  await put(componentFile, { ...component, kind: ' ', namespace: 'undeclared' });
  await put(caseFile, { ...verificationCase, namespace: undefined, title: '  ' });
  await put('.oc/data/engine-facts/index.yaml', {
    namespace: 'unknown', records: [{ id: topic.id, file: 'engine-sample.yml' }],
  });
  await put(topicFile, { ...topic, facts: [{ claim: ' ', checked_on: null }] });
  let result = await layers(root);
  expectError(result.problems, componentFile, /namespace/);
  expectError(result.problems, componentFile, /kind/);
  expectError(result.problems, caseFile, /namespace/);
  expectError(result.problems, caseFile, /title/);
  expectError(result.problems, '.oc/data/engine-facts/index.yaml', /namespace/);
  expectError(result.problems, topicFile, /claim и checked_on/);
  await put(topicFile, { ...topic, facts: [] });
  result = await layers(root);
  expectError(result.problems, topicFile, /списка facts/);
});

test('verified requires a real ISO calendar date or null, and an explanation in both states', async (t) => {
  const { root, put, verificationCase } = await populatedFixture(t);
  // A non-null empty string used to pass as a date. Dates are never compared with the clock.
  for (const date of ['2000-02-29', '2400-02-29']) {
    await put(caseFile, { ...verificationCase, verified: true, verified_at: date });
    assert.deepEqual((await layers(root)).problems, []);
  }
  for (const date of [null, ' ', '1900-02-29', '2000-04-31', '01/01/2000', 20000101]) {
    await put(caseFile, { ...verificationCase, verified: true, verified_at: date });
    expectError((await layers(root)).problems, caseFile, /verified_at/);
  }
  await put(caseFile, { ...verificationCase, verified_at: '2000-02-29' });
  expectError((await layers(root)).problems, caseFile, /verified: false/);
  await put(caseFile, { ...verificationCase, verified: 'true' });
  expectError((await layers(root)).problems, caseFile, /true\/false/);
  for (const verified of [false, true]) {
    await put(caseFile, { ...verificationCase, verified, verified_at: verified ? '2000-02-29' : null, verified_note: ' \n' });
    expectError((await layers(root)).problems, caseFile, /verified_note/);
  }
});

test('each scenario needs nonblank given, when and then', async (t) => {
  const { root, put, verificationCase } = await populatedFixture(t);
  await put(caseFile, { ...verificationCase, scenarios: [] });
  expectError((await layers(root)).problems, caseFile, /списка scenarios/);
  await put(caseFile, { ...verificationCase, scenarios: [...verificationCase.scenarios, { given: ' ', when: null }] });
  const { problems } = await layers(root);
  for (const field of ['given', 'when', 'then']) expectError(problems, caseFile, new RegExp(`scenarios\\[1\\].*${field}`));
});

test('namespace limits are inclusive and only exceedances warn; one engine topic counts once', async (t) => {
  const { root, structure, component, verificationCase, topic } = await populatedFixture(t);
  const cases = [verificationCase, ...Array.from({ length: 100 }, (_, i) => ({ ...verificationCase, id: `case-${i}` }))];
  const components = Array.from({ length: 7 }, (_, i) => ({
    ...component, id: `component-${i}`, verification_cases: [],
  }));
  const topics = Array.from({ length: 7 }, (_, i) => ({ ...topic, id: `topic-${i}` }));
  const engineTopic = { ...topic, facts: Array.from({ length: 20 }, () => topic.facts).flat() };

  for (const extra of [0, 1]) {
    const activeCases = cases.slice(0, 100 + extra);
    await structure('verification-cases', activeCases);
    await structure('components', [
      { ...component, verification_cases: activeCases.map((item) => item.id) }, ...components.slice(0, 6 + extra),
    ]);
    await structure('engine-facts', [engineTopic, ...topics.slice(0, 6 + extra)], 'engine');
    const { problems } = await layers(root);
    assert.equal(countErrors(problems), 0);
    assert.equal(problems.length, extra * 3);
    if (extra) {
      for (const expected of [/fixture.*8.*порог 7/, /engine.*8.*порог 7/, /fixture.*101.*порог 100/]) {
        assert.ok(problems.some((p) => expected.test(p.message)), String(expected));
      }
    }
  }
});

test('sync requires the v2.1 key, SHA-256 checkpoints and every mandatory skill by name', async (t) => {
  const { root, put, project } = await populatedFixture(t);
  const file = '.oc/project.yml';
  const sync = project.sync;
  const contract = sync.contract;
  await put(file, { ...project, sync: { ...sync, contract: {
    ...contract, parts: { skills: { ...contract.parts.skills, extra: sync.index_sha } },
  } } });
  assert.deepEqual((await checkProject(root)).problems, []);
  for (const missing of Object.keys(contract.parts.skills)) {
    const skills: Record<string, string> = { ...contract.parts.skills, extra: sync.index_sha };
    delete skills[missing];
    await put(file, { ...project, sync: { ...sync, contract: { ...contract, parts: { skills } } } });
    expectError((await checkProject(root)).problems, file, new RegExp(`нет обязательного ${missing}$`));
  }
  const skills = { ...contract.parts.skills, flow: 'not-a-digest', extra: 'g'.repeat(64) };
  await put(file, {
    namespaces: {}, sync: {
      index_source: ' ', index_sha: 'f'.repeat(63),
      contract: { key: 'agent-operational-contract-v2', synced_sha: 'fixture', parts: { skills } },
    },
  });
  const { problems } = await checkProject(root);
  for (const field of ['namespaces', 'index_source', 'index_sha', 'contract.key', 'synced_sha', 'skills.flow', 'skills.extra']) {
    expectError(problems, file, new RegExp(field));
  }
  await put(file, { namespaces: { fixture: '  ' }, sync: { ...sync, contract: { ...contract, parts: null } } });
  const incomplete = await checkProject(root);
  expectError(incomplete.problems, file, /parts\.skills/);
  expectError(incomplete.problems, file, /namespaces\/fixture/);
  await rm(join(root, file));
  expectError((await checkProject(root)).problems, file, /не читается/);
});

test('project requires nonblank identity, stack and reality lists, and a real contract checkpoint date', async (t) => {
  const { root, put, project } = await populatedFixture(t);
  const file = '.oc/project.yml';
  for (const invalid of [
    { name: undefined, summary: undefined, stack: undefined, reality: undefined },
    { name: ' ', summary: 'line\nbreak', stack: [], reality: 'this-repo' },
    { name: 7, summary: '\t', stack: ['node', ' '], reality: [null] },
  ]) {
    await put(file, { ...project, ...invalid });
    const { problems } = await checkProject(root);
    assert.equal(countErrors(problems), 4);
    for (const field of Object.keys(invalid)) expectError(problems, file, new RegExp(`^${field}:`));
  }
  for (const synced_at of [undefined, null, ' ', '1900-02-29', '2000-04-31', 20000229, '2400-02-29']) {
    const sync = { ...project.sync, contract: { ...project.sync.contract, synced_at } };
    await put(file, { ...project, sync });
    const { problems } = await checkProject(root);
    if (synced_at === '2400-02-29') assert.deepEqual(problems, []);
    else expectError(problems, file, /sync\.contract\.synced_at/);
  }
});
