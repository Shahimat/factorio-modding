import assert from 'node:assert/strict';
import { test } from 'node:test';

import { entry, fixture, goal, populatedFixture } from './check-docs-fixture.ts';
import { checkIndex, checkQueue } from './check-docs-navigation.ts';

test('queue accepts an empty ordered list and a program, subgoal and standalone goal', async (t) => {
  const { root, put } = await fixture(t);
  await put('.oc/goals/goals.yaml', []);
  assert.deepEqual(await checkQueue(root), []);
  await put('.oc/goals/goals.yaml', { goals: [
    entry('platform', { file: 'program--platform.yaml', kind: 'program', subgoals: [entry('child')] }),
    entry('solo'),
  ] });
  await put('.oc/goals/program--platform.yaml', goal('platform', { kind: 'program' }));
  await put('.oc/goals/goal--child.yaml', goal('child', { program: 'platform' }));
  await put('.oc/goals/goal--solo.yaml', goal('solo', { depends_on: ['child'] }));
  assert.deepEqual(await checkQueue(root), []);
});

test('queue rejects missing index/file, duplicates, done, malformed tasks, membership and dependency errors', async (t) => {
  const cases: Array<[string, unknown[], Record<string, unknown>, RegExp]> = [
    ['missing file', [entry('a')], {}, /не читается/],
    ['duplicate key', [entry('a'), entry('a')], { 'goal--a.yaml': goal('a') }, /дубликат/],
    ['wrong filename', [entry('a', { file: '../goal--a.yaml' })], {}, /file должен/],
    ['wrong key', [entry('a')], { 'goal--a.yaml': goal('b') }, /key не совпадает/],
    ['malformed entry', [entry('bad--id')], {}, /допустимого key/],
    ['blank summary', [entry('a', { one_liner: ' ' })], { 'goal--a.yaml': goal('a') }, /one_liner/],
    ['unknown kind', [entry('a', { kind: 'task' })], { 'goal--a.yaml': goal('a') }, /неизвестный kind/],
    ['wrong kind', [entry('a')], { 'goal--a.yaml': goal('a', { kind: 'program' }) }, /kind не совпадает/],
    ['missing subgoals', [entry('p', { file: 'program--p.yaml', kind: 'program' })],
      { 'program--p.yaml': goal('p', { kind: 'program' }) }, /нет списка subgoals/],
    ['subgoals on a goal', [entry('a', { subgoals: [] })], { 'goal--a.yaml': goal('a') }, /только у программы/],
    ['nested program', [entry('p', { file: 'program--p.yaml', kind: 'program', subgoals: [
      entry('q', { file: 'program--q.yaml', kind: 'program', subgoals: [] }),
    ] })], {
      'program--p.yaml': goal('p', { kind: 'program' }), 'program--q.yaml': goal('q', { kind: 'program', program: 'p' }),
    }, /вложенная программа/],
    ['done', [entry('a', { status: 'done' })], { 'goal--a.yaml': goal('a', { status: 'done' }) }, /status/],
    ['status mismatch', [entry('a')], { 'goal--a.yaml': goal('a', { status: 'active' }) }, /status/],
    ['bad tasks', [entry('a')], { 'goal--a.yaml': goal('a', { tasks: { high: [7], done: [] } }) }, /tasks/],
    ['blank task', [entry('a')], {
      'goal--a.yaml': goal('a', { tasks: { blocker: [], high: [' '], medium: [], low: [] } }),
    }, /tasks.high/],
    ['missing description', [entry('a')], { 'goal--a.yaml': goal('a', { description: ' ' }) }, /description/],
    ['invalid goal YAML', [entry('a')], { 'goal--a.yaml': [] }, /YAML-объект/],
    ['invalid dependencies', [entry('a')], { 'goal--a.yaml': goal('a', { depends_on: null }) }, /список ключей/],
    ['unknown dependency', [entry('a')], { 'goal--a.yaml': goal('a', { depends_on: ['missing'] }) }, /неизвестный key/],
    ['self cycle', [entry('a')], { 'goal--a.yaml': goal('a', { depends_on: ['a'] }) }, /цикл/],
    ['cycle', [entry('a'), entry('b')], {
      'goal--a.yaml': goal('a', { depends_on: ['b'] }),
      'goal--b.yaml': goal('b', { depends_on: ['a'] }),
    }, /цикл/],
    ['membership', [entry('a')], { 'goal--a.yaml': goal('a', { program: 'missing' }) }, /membership/],
    ['unindexed file', [], { 'goal--a.yaml': goal('a') }, /не включён/],
  ];
  for (const [name, entries, files, expected] of cases) {
    await t.test(name, async (t) => {
      const { root, put } = await fixture(t);
      await put('.oc/goals/goals.yaml', { goals: entries });
      for (const [file, data] of Object.entries(files)) await put(`.oc/goals/${file}`, data);
      assert.ok((await checkQueue(root)).some((p) => p.severity === 'error' && expected.test(p.message)), name);
    });
  }
});

test('requires canonical data, manuals and goals routes; checks actual files in both directions', async (t) => {
  const { root, put, index } = await populatedFixture(t);
  const file = '.oc/index.yml';
  await put(file, {
    ...index, data: index.data.filter((row) => row.key !== 'engine-facts'),
    manuals: [
      { path: 'docs/manuals/setup.md', summary: 'Wrong root' },
      { path: '.oc/manuals/missing.md', summary: ' ' },
      { path: '.oc/manuals/missing.md', summary: 'Repeated' },
    ],
    goals: [{ path: '.oc/goals/goal--absent.yaml', summary: 'Absent' }],
  });
  let { problems } = await checkIndex(root);
  for (const expected of [
    /обязательной структуры "engine-facts"/, /нет записи.*\.oc\/manuals\/setup.md/, /отсутствует.*docs\/manuals\/setup.md/,
    /отсутствует.*missing.md/, /missing.md.*summary/, /дубликат.*missing.md/,
    /отсутствует.*goal--absent/, /нет записи.*\.oc\/goals\/goals.yaml/,
  ]) assert.ok(problems.some((p) => p.severity === 'error' && expected.test(p.message)), String(expected));

  await put(file, { ...index, data: [{ key: 'components', path: '.oc/data/engine-facts/index.yaml', summary: 'X' }] });
  problems = (await checkIndex(root)).problems;
  assert.ok(problems.some((p) => /key и путь/.test(p.message)));
  await put(file, { data: [], manuals: {}, goals: null, specs: [] });
  problems = (await checkIndex(root)).problems;
  for (const name of ['components', 'verification-cases', 'engine-facts', 'manuals', 'goals', 'specs']) {
    assert.ok(problems.some((p) => p.severity === 'error' && p.message.includes(name)), name);
  }
});

test('spec registration covers author-named Markdown files once and permits several specs for one mod', async (t) => {
  const { root, put, text, index } = await populatedFixture(t);
  const sample = index.specs.sample;
  const second = { ...sample, path: 'specs/Second_req.md', one_liner: 'Another aspect' };
  await text(second.path, '# Another request\n');
  await text('specs/diagram.drawio', 'Diagram\n');
  await put('.oc/index.yml', { ...index, plans: {}, specs: { sample, detail: second } });
  assert.deepEqual((await checkIndex(root)).problems, []);
  await put('.oc/index.yml', { ...index, specs: { sample, detail: { ...second, mod_name: 'shm-other' } } });
  assert.ok((await checkIndex(root)).problems.some((p) => /mod_name.*не соответствует mod_key/.test(p.message)));
  await put('.oc/index.yml', { ...index, specs: {
    sample: { ...sample, mod_key: ' ', mod_name: null, one_liner: '' },
    duplicate: sample, wrong: { ...sample, path: 'specs/../specs/Second_req.md' },
  } });
  const { problems } = await checkIndex(root);
  for (const expected of [/mod_key/, /mod_name/, /one_liner/, /дубликат path/, /отсутствует.*\.\.\//, /нет записи.*Second_req.md/]) {
    assert.ok(problems.some((p) => p.severity === 'error' && expected.test(p.message)), String(expected));
  }
});
