import assert from 'node:assert/strict';
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { mkdir, open, stat, writeFile } from 'node:fs/promises';
import { basename, join } from 'node:path';
import { createInterface } from 'node:readline';

import { runProcess } from '../../../../packages/ui-test-engine/src/process.ts';
import type { Check } from '../../../../packages/ui-test-engine/src/protocol.ts';

type SaveKind = 'manual' | 'autosave';

// Only this probe's game receives input. Never fall back to the user's active X11 display.
async function withTestDisplay(output: string, run: (env: NodeJS.ProcessEnv) => Promise<void>): Promise<void> {
  if (process.platform !== 'linux') throw new Error('The single-player Save game dialog test requires Linux/X11');
  execFileSync('xdotool', ['-v'], { stdio: 'ignore' });
  const xvfb = !spawnSync('Xvfb', ['-help'], { stdio: 'ignore' }).error;
  if (!xvfb && !process.env['WAYLAND_DISPLAY']) throw new Error('Install Xvfb or run with Xwayland in a Wayland session');
  const log = await open(join(output, 'display.log'), 'wx');
  const display = spawn(xvfb ? 'Xvfb' : 'Xwayland', [
    '-displayfd', '1', '-noreset', '-nolisten', 'tcp',
    ...(xvfb ? ['-screen', '0', '1600x1000x24'] : ['-geometry', '1600x1000']),
  ], { stdio: ['ignore', 'pipe', log.fd] });
  const closed = once(display, 'close');
  assert(display.stdout, 'Expected the test X server to announce its display on stdout');
  const lines = createInterface({ input: display.stdout });
  const stop = (): void => { display.kill(); };
  process.once('exit', stop);
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
  try {
    const [number] = await Promise.race([
      once(lines, 'line', { signal: AbortSignal.timeout(10_000) }),
      closed.then(() => { throw new Error('Test X server exited before announcing its display; see display.log'); }),
    ]);
    if (typeof number !== 'string' || !/^\d+$/.test(number)) throw new Error('Invalid test X display');
    const env: NodeJS.ProcessEnv = { ...process.env, DISPLAY: `:${number}`, SDL_VIDEO_DRIVER: 'x11', SDL_VIDEODRIVER: 'x11' };
    delete env['WAYLAND_DISPLAY'];
    await run(env);
  } finally {
    lines.close();
    stop();
    process.removeListener('exit', stop);
    process.removeListener('SIGINT', stop);
    process.removeListener('SIGTERM', stop);
    try { await closed; } finally { await log.close(); }
  }
}

function saveFromMenu(env: NodeJS.ProcessEnv): void {
  const xdo = (...args: string[]) => execFileSync('xdotool', args, { env, encoding: 'utf8', timeout: 5000 }).trim();
  const window = xdo('search', '--sync', '--onlyvisible', '--name', '^Factorio(: Space Age)? 2\\.1\\.');
  if (!/^\d+$/.test(window)) throw new Error('Expected exactly one Factorio window on the test display');
  // English game menu, 1280×720, UI scale 1. Save game focuses the filename field.
  xdo('windowfocus', '--sync', window, 'key', 'Escape', 'sleep', '0.5',
    'mousemove', '--window', window, '640', '393', 'click', '1', 'sleep', '0.5', 'key', 'ctrl+a');
  xdo('type', 'orbital-manual');
  xdo('key', 'Return');
}

export async function runSaveLoad(binary: string, output: string, timeoutMs: number, negative: boolean, version: string): Promise<number> {
  const runId = basename(output);
  const mods = join(output, 'mods');
  const args = ['--config', join(output, 'config.ini'), '--mod-directory', mods];
  const checks: Check[] = [];

  async function roundTrip(kind: SaveKind, env: NodeJS.ProcessEnv): Promise<void> {
    const scenario = join(mods, 'shm-ui-test-engine', 'scenarios', kind);
    await mkdir(scenario, { recursive: true });
    await writeFile(join(scenario, 'control.lua'), '');
    const marker = `ORBITAL_SAVE ${runId} ${kind}`;
    const filename = kind === 'manual' ? 'orbital-manual.zip' : '_autosave-orbital.zip';
    const archive = join(output, 'saves', filename);
    let ready = false;
    const writer = await runProcess({
      binary, cwd: output, env, timeoutMs,
      args: [...args, '--disable-audio', '--window-size', '1280x720', '--load-scenario', `shm-ui-test-engine/${kind}`],
      onLine(line) {
        if (line.endsWith(`${marker} ready`)) {
          if (ready) throw new Error('Fixture was seeded twice');
          ready = true;
          if (kind === 'manual') saveFromMenu(env);
        }
        if (ready && line.endsWith('Saving finished')) return 'complete';
        if (line.includes('OL-GUI-ERROR') || line.includes('Error while running event')) return 'native-error';
        return undefined;
      },
    });
    await writeFile(join(output, `${kind}-write.log`), writer.log);
    if (writer.reason === 'interrupted') throw new Error(`Interrupted while writing ${filename}`);
    const file = await stat(archive).catch(() => undefined);
    const written = ready && writer.reason === 'complete' && writer.diagnostics.length === 0
      && (writer.code === 0 || writer.signal === 'SIGTERM') && file?.isFile() === true && file.size > 0;
    checks.push({ name: `${kind}: configured editor and wrote ${filename}`, passed: written,
      detail: [writer.reason, `${file?.size ?? 0} bytes`, ...writer.diagnostics, `${kind}-write.log`].join('; ') });
    if (!written) return;

    let verified = false;
    const reader = await runProcess({
      binary, cwd: output, timeoutMs, args: [...args, '--test-save', archive, '--test-arg', kind],
      onLine(line) {
        if (line.endsWith(`${marker} verified`)) verified = true;
        return undefined;
      },
    });
    await writeFile(join(output, `${kind}-load.log`), reader.log);
    if (reader.reason === 'interrupted') throw new Error(`Interrupted while loading ${filename}`);
    const passed = verified && reader.reason === 'exit' && reader.code === 0 && reader.diagnostics.length === 0;
    const failure = reader.log.match(/Error while running event[^\n]*\n([^\n]+)/)?.[1];
    checks.push({ name: `${kind}: cold-loaded registry, hub filters and editor`, passed,
      detail: [`${reader.reason} (code ${reader.code})`, failure, ...reader.diagnostics, `${kind}-load.log`].filter(Boolean).join('; ') });
  }

  try {
    await withTestDisplay(output, async (env) => {
      await roundTrip('manual', env);
      await roundTrip('autosave', env);
    });
  } catch (error) {
    checks.push({ name: 'save-load fixture', passed: false, detail: String(error) });
  }
  const passed = checks.length === 4 && checks.every((check) => check.passed);
  await writeFile(join(output, 'report.json'), JSON.stringify({
    schema: 1, runId, scenario: 'orbital-assignment-save-load', suite: 'save-load', owner: 'ui-test-engine',
    context: 'ordinary-world-control', version, negative, passed, checks,
  }, null, 2) + '\n');
  for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
  return passed ? 0 : 1;
}
