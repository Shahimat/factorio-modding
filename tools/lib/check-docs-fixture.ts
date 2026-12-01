import { createHash } from 'node:crypto';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import type { TestContext } from 'node:test';

import { stringify } from 'yaml';

interface FixtureRecord extends Record<string, unknown> {
  id: string;
  title: string;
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
  async function structure(key: string, records: readonly FixtureRecord[], namespace?: string) {
    const dir = `.oc/data/${key}`;
    // У схемы фикстуры только id: проектные гарантии должны сработать независимо от её строгости.
    await text(`${dir}/schema.json`, JSON.stringify({
      $schema: 'https://json-schema.org/draft/2020-12/schema',
      type: 'object', required: ['id'], properties: { id: { type: 'string' } },
    }));
    await put(`${dir}/index.yaml`, {
      key, title: key, summary: key, namespace,
      records: records.map(({ id, title }) => ({ id, file: `${id}.yml`, summary: title })),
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
    namespaces: { fixture: 'Fixture', engine: 'Engine' },
    sync: {
      index_source: 'https://example.invalid/index.yml', index_sha: sha,
      contract: { key: 'agent-operational-contract-v2-1', synced_sha: sha, synced_at: '2000-02-29', parts: { skills } },
    },
  };
  const index = {
    data: ['components', 'engine-facts', 'verification-cases'].map((key) => ({
      key, path: `.oc/data/${key}/index.yaml`, summary: key,
    })),
    manuals: [{ path: '.oc/manuals/setup.md', summary: 'Setup' }],
    goals: [{ path: '.oc/goals/goals.yaml', summary: 'Queue' }],
    specs: {
      sample: { path: 'specs/01 Sample.md', mod_key: 'sample', mod_name: 'shm-sample', one_liner: 'Sample' },
    },
  };
  const component = {
    id: 'sample', kind: 'mod', version: '1', title: 'Sample', summary: 'Example mod', namespace: 'fixture',
    spec: index.specs.sample.path,
    verification_cases: ['works'], manuals: ['setup'], engine_facts: ['engine-sample'],
    engine_evidence: '.oc/data/engine-facts/engine-sample.yml',
  };
  const verificationCase = {
    id: 'works', title: 'Works', namespace: 'fixture', components: ['sample'], spec: index.specs.sample.path,
    scenarios: [{ given: 'input', when: 'action', then: 'output' }],
    verified: false, verified_at: null, verified_note: 'Waiting for an observation',
  };
  const topic = {
    id: 'engine-sample', title: 'Engine sample', facts: [{ claim: 'Observation', checked_on: 'Fixture run' }],
  };
  await Promise.all([
    files.put('.oc/project.yml', project),
    files.put('.oc/index.yml', index),
    files.text('.oc/manuals/setup.md', '# Setup\n'),
    files.text('specs/01 Sample.md', '# Spec\n'),
    files.put('.oc/goals/goals.yaml', { goals: [] }),
    files.structure('components', [component]),
    files.structure('verification-cases', [verificationCase]),
    files.structure('engine-facts', [topic], 'engine'),
  ]);
  return { ...files, project, index, component, verificationCase, topic };
}
