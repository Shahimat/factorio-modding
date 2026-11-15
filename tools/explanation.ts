#!/usr/bin/env node
/**
 * `npm run explanation`: localhost, live-reload и открытие index.html.
 * HTML не создаёт: содержание и создание страниц согласуются отдельно.
 */
import { mkdir } from 'node:fs/promises';
import { join } from 'node:path';

import browserSync from 'browser-sync';

import { explanationOptions } from './lib/explanation.ts';
import { fileExists, REPO_ROOT } from './lib/packages.ts';

const directory = join(REPO_ROOT, 'docs', 'explanation');
await mkdir(directory, { recursive: true });
if (!(await fileExists(join(directory, 'index.html')))) {
  console.warn(
    'docs/explanation/index.html ещё не создан: браузер откроет 404. Создание и содержание страницы согласуются отдельно.',
  );
}

const server = browserSync.create();
server.init(explanationOptions(REPO_ROOT), (error) => {
  if (error) {
    console.error(`Не удалось запустить сервер объяснений: ${error.message}`);
    process.exitCode = 1;
    server.exit();
  }
});
