import { copyFile, mkdir, readFile, writeFile } from 'node:fs/promises';
import { basename, join, relative } from 'node:path';

import { PNG } from 'pngjs';

import { STEAM_APP_ID } from '../../../tools/lib/ingame-config.ts';
import type { Options } from './options.ts';
import { prepareProfileFiles } from './profile-files.ts';
import { runProcess, type ProcessResult } from './process.ts';
import { runOptions, type Profile } from './profiles.ts';
import { checkTerminalTrace, parseEvent, type Check, type NativeEvent } from './protocol.ts';
import { openCaptureBridge } from './udp-bridge.ts';
import type { CaptureRole } from './capture-state.ts';
import { checkImages, crop, type FrameProof, type Raster } from './visual.ts';

interface Phase {
  readonly role: CaptureRole;
  readonly runId: string;
  readonly events: NativeEvent[];
  readonly checks: Check[];
  readonly process: ProcessResult;
  readonly png: string;
}

async function phase(repository: string, profile: Profile, options: Options, binary: string, readData: string, parent: string, role: CaptureRole): Promise<Phase> {
  const output = join(parent, 'profiles', role);
  await mkdir(output, {recursive: true});
  const runId = `${basename(parent)}-${role}`;
  const bridge = await openCaptureBridge(runId, role);
  try {
    const mods = await prepareProfileFiles(repository, profile, output,
      runOptions(profile, runId, options.negative, options.displayScale, {role, nodePort: bridge.nodePort}), role);
    await writeFile(join(output, 'steam_appid.txt'), `${STEAM_APP_ID}\n`);
    const config = join(output, 'config.ini');
    await writeFile(config, `[path]\nread-data=${readData}\nwrite-data=${output}\n\n[general]\nlocale=en\n\n[other]\ncheck-updates=false\nenable-blueprint-storage-cloud-sync=false\n\n[interface]\nui-scale-mode=manual-pixels\ncustom-ui-scale=${options.displayScale}\n`);
    const events: NativeEvent[] = [];
    const result = await runProcess({
      binary,
      args: ['--config', config, '--mod-directory', mods, '--enable-lua-udp', String(bridge.gamePort),
        '--disable-audio', '--window-size', profile.window, '--load-scenario', 'shm-ui-test-engine/host'],
      cwd: output, timeoutMs: options.timeoutMs,
      onLine(line) {
        const event = parseEvent(line);
        if (event === undefined) return undefined;
        if (event.run_id !== runId) throw new Error('[protocol] wrong terminal-phase identity');
        events.push(event);
        bridge.observe(event);
        if (event.type === 'test-end') console.log(`${role}: ${event.passed ? 'PASS' : 'FAIL'} ${event.name} (${event.checks.length} assertions)${event.error === undefined ? '' : `: ${event.error}`}`);
        else if (event.type === 'capture') console.log(`${role}: capture saved by OUTER host`);
        if (event.type === 'error') return 'native-error';
        return event.type === 'complete' ? 'complete' : undefined;
      },
    });
    await writeFile(join(output, 'process.log'), result.log);
    const checks: Check[] = [
      {name: 'process completed', passed: result.reason === 'complete' && (result.code === 0 || result.signal === 'SIGTERM'),
        detail: `${result.reason}; code=${result.code}; signal=${result.signal}`},
      ...result.diagnostics.map((detail) => ({name: 'process diagnostic', passed: false, detail})),
      ...[...bridge.errors].map((detail) => ({name: 'UDP transport', passed: false, detail})),
      ...checkTerminalTrace(events, runId, profile.name, role, profile.specSource !== undefined),
    ];
    return {role, runId, events, checks, process: result, png: join(output, 'script-output', 'ui-test', `${role}.png`)};
  } finally {
    await bridge.close();
  }
}

async function saveCrop(output: string, role: CaptureRole, image: Raster, proof: FrameProof): Promise<void> {
  if (proof.anchor === undefined || proof.region === undefined) return;
  const clipped = crop(image, {x: proof.anchor.x, y: proof.anchor.y,
    width: proof.region.width, height: proof.anchor.height + proof.region.height});
  const png = new PNG({width: clipped.width, height: clipped.height});
  png.data = Buffer.from(clipped.data);
  await writeFile(join(output, `${role}-ui.png`), PNG.sync.write(png));
}

/** Baseline and main have clean independent worlds; neither resumes after a PNG request. */
export async function runPairedCaptures(repository: string, profile: Profile, options: Options, binary: string, readData: string, version: string, output: string, runPhase: typeof phase = phase): Promise<number> {
  console.log(`Factorio ${version}; ${profile.name}; GUI scale ${options.displayScale}${options.negative ? ' (negative case)' : ''}; isolated before/after phases`);
  console.log(`Артефакты: ${relative(repository, output)}`);
  const phases: Phase[] = [];
  const checks: Check[] = [];
  const imagesDirectory = join(output, 'script-output', 'ui-test');
  await mkdir(imagesDirectory, {recursive: true});
  for (const role of ['before', 'after'] as const) {
    const result = await runPhase(repository, profile, options, binary, readData, output, role);
    phases.push(result);
    checks.push(...result.checks.map((check) => ({...check, name: `${role}: ${check.name}`})));
    await writeFile(join(output, 'process.log'), phases.map((item) => `PHASE ${item.role}\n${item.process.log}`).join('\n'));
    try { await copyFile(result.png, join(imagesDirectory, `${role}.png`)); }
    catch (cause: unknown) { checks.push({name: `${role}: screenshot exists`, passed: false, detail: String(cause)}); }
    if (result.process.reason === 'interrupted') break;
  }
  let images: {before: FrameProof; after: FrameProof} | undefined;
  try {
    const before = PNG.sync.read(await readFile(join(imagesDirectory, 'before.png')));
    const after = PNG.sync.read(await readFile(join(imagesDirectory, 'after.png')));
    const proof = checkImages(before, after);
    images = {before: proof.before, after: proof.after};
    checks.push(...proof.checks);
    await saveCrop(output, 'before', before, proof.before);
    await saveCrop(output, 'after', after, proof.after);
  } catch (cause: unknown) {
    checks.push({name: 'screenshots decode', passed: false, detail: String(cause)});
  }
  const passed = checks.every((check) => check.passed);
  const main = phases.find((item) => item.role === 'after');
  const report = {
    schema: 2, runId: basename(output), scenario: profile.name, negative: options.negative, displayScale: options.displayScale,
    factorio: version, platform: process.platform, arch: process.arch, passed, checks, images,
    tests: main?.events.filter((event) => event.type === 'test-end') ?? [],
    phases: phases.map((item) => ({
      role: item.role, runId: item.runId, checks: item.checks, events: item.events,
      process: {reason: item.process.reason, code: item.process.code, signal: item.process.signal},
    })),
    artifacts: {before: 'script-output/ui-test/before.png', after: 'script-output/ui-test/after.png', log: 'process.log'},
  };
  await writeFile(join(output, 'report.json'), `${JSON.stringify(report, null, 2)}\n`);
  for (const check of checks) console.log(`${check.passed ? 'PASS' : 'FAIL'} ${check.name}: ${check.detail}`);
  console.log(`${passed ? 'PASS' : 'FAIL'} — ${relative(repository, join(output, 'report.json'))}`);
  return passed ? 0 : 1;
}
