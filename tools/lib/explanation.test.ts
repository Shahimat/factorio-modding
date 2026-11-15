import assert from 'node:assert/strict';
import { join } from 'node:path';
import { test } from 'node:test';

import { explanationOptions } from './explanation.ts';

test('сервер раздаёт только explanation, без маршрутов библиотек и корня репозитория', () => {
  const root = '/repo';
  const options = explanationOptions(root);
  const server = options.server;
  assert.ok(server && typeof server === 'object' && !Array.isArray(server));
  assert.equal(server.baseDir, join(root, 'docs', 'explanation'));
  assert.equal(server.index, 'index.html');
  assert.equal(server.directory, false);
  assert.equal(server.routes, undefined);
});

test('сервер привязан к localhost без внешнего UI и туннеля', () => {
  const options = explanationOptions('/repo');
  assert.equal(options.host, '127.0.0.1');
  assert.equal(options.listen, '127.0.0.1');
  assert.equal(options.ui, false);
  assert.equal(options.tunnel, false);
  assert.equal(options.online, false);
  assert.equal(options.ghostMode, false);
});

test('команда автоматически открывает index.html в локальном браузере', () => {
  const options = explanationOptions('/repo');
  assert.equal(options.open, 'local');
  assert.equal(options.startPath, '/index.html');
  assert.equal(options.port, 3000);
});

test('live-reload следит за добавлением, изменением и удалением HTML и CSS, включая вложенные', () => {
  const root = '/repo';
  const options = explanationOptions(root);
  assert.deepEqual(options.files, [
    join(root, 'docs', 'explanation', '**', '*.html'),
    join(root, 'docs', 'explanation', '**', '*.css'),
  ]);
  assert.deepEqual(options.watchEvents, ['add', 'change', 'unlink']);
  assert.deepEqual(options.watchOptions, { ignoreInitial: true });
  // Изменение HTML или CSS перезагружает страницу, а не инъецирует стили.
  assert.equal(options.injectChanges, false);
});
