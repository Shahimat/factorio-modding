import { createHash } from 'node:crypto';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import type { TestContext } from 'node:test';

import { stringify } from 'yaml';

import { REQUIRED_STRUCTURES, type StructureKey } from './docs-model.ts';
import { REPO_ROOT } from './packages.ts';

interface FixtureRecord extends Record<string, unknown> {
  id: string;
  title?: string;
}

export function entry(key: string, extra: Record<string, unknown> = {}) {
  return { key, file: `goal--${key}.yaml`, status: 'planned', one_liner: key, ...extra };
}

export function goal(key: string, extra: Record<string, unknown> = {}) {
  return {
    key, title: key, status: 'planned', why: key, description: key,
    tasks: { blocker: [], high: ['Deliver result → feat → none'], medium: [], low: [] },
    depends_on: [], ...extra,
  };
}

export async function fixture(t: TestContext) {
  const root = await mkdtemp(join(tmpdir(), 'check-docs-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  async function text(file: string, value: string) {
    await mkdir(dirname(join(root, file)), { recursive: true });
    await writeFile(join(root, file), value);
  }
  async function put(file: string, data: unknown) {
    await text(file, stringify(data));
  }
  async function structure(
    key: StructureKey, records: readonly FixtureRecord[], metadata: { namespace?: string; skill?: string } = {},
  ) {
    const dir = `.oc/data/${key}`;
    const schema = `${dir}/schema.json`;
    await text(schema, await readFile(join(REPO_ROOT, schema), 'utf8'));
    await put(`${dir}/index.yaml`, {
      key, title: key, summary: key, ...metadata,
      records: records.map(({ id, title }) => ({ id, file: `${id}.yml`, summary: title ?? id })),
    });
    await Promise.all(records.map((row) => put(`${dir}/${row.id}.yml`, row)));
  }
  return { root, put, text, structure };
}

export async function populatedFixture(t: TestContext) {
  const files = await fixture(t);
  const sha = createHash('sha256').update('fixture').digest('hex');
  const skills = Object.fromEntries(
    ['flow', 'project-docs', 'data-structures', 'goals', 'manuals', 'contract-setup', 'source-sync', 'skill-builder']
      .map((name) => [name, sha] as const),
  );
  const project = {
    name: 'fixture', summary: 'Documentation fixture', stack: ['typescript'], reality: ['this-repo'],
    license: { mod_portal_enum: 'default_unlicense' },
    namespaces: { fixture: 'Fixture', engine: 'Engine' },
    sync: {
      index_source: 'https://example.invalid/index.yml', index_sha: sha,
      contract: { key: 'agent-operational-contract-v2-1', synced_sha: sha, synced_at: '2000-02-29', parts: { skills } },
    },
  };
  const index = {
    data: REQUIRED_STRUCTURES.map((key) => ({
      key, path: `.oc/data/${key}/index.yaml`, summary: key,
    })),
    manuals: [{ path: '.oc/manuals/setup.md', summary: 'Setup' }],
    goals: [{ path: '.oc/goals/goals.yaml', summary: 'Queue' }],
  };
  const component = {
    id: 'sample', kind: 'mod', title: 'Sample', namespace: 'fixture',
    verification_cases: ['works'], manuals: ['setup'], engine_facts: ['engine-sample'],
  };
  const mechanic = {
    id: 'quota', title: 'Refill to quota', rules: ['Count cargo in transit.'],
    used_by: [{ component: component.id, source: 'mods/sample/transfer.lua' }],
  };
  const spec = {
    id: 'delivery', component: component.id, title: 'Delivery',
    points: [{ id: 'refill', rule: 'Refill only the missing quantity.', mechanics: [mechanic.id] }],
  };
  const verificationCase = {
    id: 'works', title: 'Works', namespace: 'fixture', components: [component.id],
    spec_points: ['delivery#refill'],
    scenarios: [{ given: 'input', when: 'action', then: 'output' }],
    verified: false, verified_at: null, verified_note: 'Waiting for an observation',
  };
  const topic = {
    id: 'engine-sample', title: 'Engine sample', facts: [{ claim: 'Observation', checked_on: 'Fixture 1.0, 2000-02-29' }],
  };
  const publication = {
    id: component.id, checked_at: '2000-02-29', page: 'https://mods.factorio.com/mod/shm-sample',
    source: 'https://mods.factorio.com/api/mods/shm-sample/full',
    releases: [{ version: '1.0.0', date: '2000-02-28', note: 'First release.' }],
  };
  await Promise.all([
    files.put('.oc/project.yml', project),
    files.put('.oc/index.yml', index),
    files.text('.oc/manuals/setup.md', '# Setup\n'),
    files.text('mods/sample/transfer.lua', 'return {}\n'),
    files.put('.oc/goals/goals.yaml', { goals: [] }),
    files.structure('components', [component]),
    files.structure('verification-cases', [verificationCase]),
    files.structure('engine-facts', [topic], { namespace: 'engine' }),
    files.structure('specs', [spec]),
    files.structure('mechanics', [mechanic], { namespace: 'fixture' }),
    files.structure('portal-publications', [publication], { namespace: 'fixture' }),
  ]);
  return { ...files, project, index, component, verificationCase, topic, spec, mechanic, publication };
}
