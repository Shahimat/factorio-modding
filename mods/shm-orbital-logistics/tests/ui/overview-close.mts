import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { writeFileSync } from 'node:fs';
import { copyFile, stat, writeFile } from 'node:fs/promises';
import { basename, join } from 'node:path';

import { PNG } from 'pngjs';

import { RunJournal, processChecks } from '../../../../packages/ui-test-engine/src/journal.ts';
import { NO_EVENT_TIMEOUT_MS, STALL_TIMEOUT_MS } from '../../../../packages/ui-test-engine/src/options.ts';
import { runProcess } from '../../../../packages/ui-test-engine/src/process.ts';
import type { Check } from '../../../../packages/ui-test-engine/src/protocol.ts';
import { inspectFrame } from '../../../../packages/ui-test-engine/src/visual.ts';
import { blockingClock, captureWindow, gameMenuVisible, runSteps } from '../../../../packages/ui-test-engine/src/x-steps.ts';
import { withTestDisplay } from './save-load.mts';

function expectWindow(output: string, window: string, env: NodeJS.ProcessEnv, name: string, expect: string, visible: (frame: PNG) => boolean): PNG {
  let frame: PNG | undefined;
  const failure = runSteps([{ name, expect, act() {}, verify() {
    frame = captureWindow(window, env);
    return visible(frame);
  } }], blockingClock());
  if (frame) writeFileSync(join(output, `${name}.png`), PNG.sync.write(frame));
  if (failure || !frame) throw new Error(`${failure?.detail ?? 'No frame'}${frame ? `; see ${name}.png` : ''}`);
  return frame;
}

export async function runOverviewClose(binary: string, output: string, timeoutMs: number, negative: boolean, version: string, save?: string): Promise<number> {
  const runId = basename(output);
  const marker = `OVERVIEW_KEY ${runId} `;
  const journal = new RunJournal();
  const checks: Check[] = [];
  const observations: string[] = [];
  let pending: string | undefined;
  let menuSeen = false;
  try {
    const archive = join(output, 'input.zip');
    if (save) await copyFile(save, archive);
    await withTestDisplay(output, async (env) => {
      const xdo = (...args: string[]): string => execFileSync('xdotool', args, { env, encoding: 'utf8', timeout: 5000 }).trim();
      const processOptions = { binary, cwd: output, env, timeoutMs, noEventMs: NO_EVENT_TIMEOUT_MS, stallMs: STALL_TIMEOUT_MS };
      const args = ['--config', join(output, 'config.ini'), '--mod-directory', join(output, 'mods'),
        '--disable-audio', '--window-size', '1280x720'];
      let start = ['--load-scenario', 'shm-ui-test-engine/host'];
      if (save) {
        const seedJournal = new RunJournal();
        let unbound = false;
        const writer = await runProcess({ ...processOptions, args: [...args, '--load-game', archive], onLine(line, progress) {
          if (line.includes('OVERVIEW_RESTORE archive ') || line.includes(`OVERVIEW_SEED ${runId} `)) {
            const label = line.slice(line.indexOf('OVERVIEW_'));
            console.log(label);
            observations.push(label);
            seedJournal.record({ label, elapsedMs: progress.elapsedMs });
            progress.activity();
            if (line.endsWith(`OVERVIEW_SEED ${runId} visible without native owner`)) unbound = true;
          }
          return unbound && line.endsWith('Saving finished') ? 'complete' : undefined;
        } });
        await writeFile(join(output, 'seed.log'), writer.log);
        const seedChecks = processChecks(writer, seedJournal);
        checks.push(...seedChecks.map((check) => ({ ...check, name: `seed: ${check.name}` })));
        if (!seedChecks.every((check) => check.passed)) return;
        const unboundSave = join(output, 'saves', '_autosave-overview-unbound.zip');
        assert(unbound && (await stat(unboundSave)).size > 0, 'Missing the unbound overview save');
        checks.push({ name: 'cold-loaded the input and saved the unbound overview', passed: true, detail: 'seed.log' });
        start = ['--load-game', unboundSave];
      }
      let window: string | undefined;
      const result = await runProcess({
        ...processOptions, args: [...args, ...start],
        onLine(line, progress) {
          if (line.includes('OVERVIEW_RESTORE ')) {
            const label = line.slice(line.indexOf('OVERVIEW_RESTORE '));
            observations.push(label);
            console.log(label);
          }
          const at = line.indexOf(marker);
          if (at === -1) return;
          const message = line.slice(at + marker.length);
          journal.record({ label: message, elapsedMs: progress.elapsedMs });
          progress.activity();
          console.log(message);
          if (message.startsWith('passed ')) {
            const name = message.slice('passed '.length);
            assert.equal(name, pending);
            checks.push({ name, passed: true, detail: 'observed on the ordinary map after one keypress' });
            pending = undefined;
            return;
          }
          const request = /^([a-z-]+) (Escape|Return|e)$/.exec(message);
          assert(request?.[1] && request[2] && pending === undefined, `Unexpected input request: ${message}`);
          pending = request[1];
          if (!window) {
            window = xdo('search', '--sync', '--onlyvisible', '--name', '^Factorio(: Space Age)? 2\\.1\\.');
            assert.match(window, /^\d+$/);
          }
          xdo('windowfocus', '--sync', window);
          assert.equal(xdo('getwindowfocus'), window);
          if (pending === 'overview-escape' || pending === 'overview-e' || pending === 'legacy-overview') {
            expectWindow(output, window, env, `${pending}-before`, 'the marked overview title',
              (frame) => inspectFrame(frame).anchor !== undefined && !gameMenuVisible(frame));
          }
          if (pending === 'leave-after-escape' || pending === 'leave-after-e') {
            const name = pending === 'leave-after-escape' ? 'overview-escape-after' : 'overview-e-after';
            expectWindow(output, window, env, name, 'remote view without the marked overview or the Game menu',
              (frame) => inspectFrame(frame).anchor === undefined && !gameMenuVisible(frame));
          }
          if (pending === 'assignment-name' || pending === 'group-name') {
            const frame = expectWindow(output, window, env, pending, 'the marked name in the text field',
              (image) => inspectFrame(image).anchor !== undefined);
            const text = inspectFrame(frame).anchor;
            assert(text);
            xdo('mousemove', '--window', window, String(text.x + 2), String(text.y + 2), 'click', '1');
          }
          const firstEscape = pending === 'overview-escape' || pending === 'legacy-overview';
          xdo('key', negative && firstEscape ? 'Shift_L' : request[2]);
          if (pending !== 'ordinary-menu') return;
          expectWindow(output, window, env, pending, 'the vanilla Game menu', gameMenuVisible);
          menuSeen = true;
          checks.push({ name: pending, passed: true, detail: 'Escape opened the Game menu: ordinary-menu.png' });
          return 'complete';
        },
      });
      await writeFile(join(output, 'process.log'), result.log);
      checks.push(...processChecks(result, journal));
    });
  } catch (error) {
    checks.push({ name: 'ordinary map keyboard input', passed: false, detail: String(error) });
  }
  const passed = menuSeen && checks.every((check) => check.passed);
  await writeFile(join(output, 'report.json'), JSON.stringify({
    schema: 1, runId, scenario: save ? 'orbital-overview-focus-restore' : 'orbital-overview-keyboard-close',
    suite: 'overview-close', ...(save ? { inputSave: basename(save), observations } : {}), owner: 'ui-test-engine',
    context: 'ordinary-world-control', version, negative, passed, checks,
  }, null, 2) + '\n');
  for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
  return passed ? 0 : 1;
}
