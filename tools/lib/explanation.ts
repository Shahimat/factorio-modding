import { join } from 'node:path';

import type browserSync from 'browser-sync';

/** Статический сервер объяснений; корень репозитория наружу не выставляется. */
export function explanationOptions(root: string): browserSync.Options {
  const directory = join(root, 'docs', 'explanation');
  return {
    server: {
      baseDir: directory,
      index: 'index.html',
      directory: false,
    },
    files: [join(directory, '**', '*.html'), join(directory, '**', '*.css')],
    watchEvents: ['add', 'change', 'unlink'],
    watchOptions: { ignoreInitial: true },
    injectChanges: false,
    host: '127.0.0.1',
    listen: '127.0.0.1',
    port: 3000,
    startPath: '/index.html',
    open: 'local',
    ui: false,
    tunnel: false,
    online: false,
    ghostMode: false,
    notify: false,
  };
}
