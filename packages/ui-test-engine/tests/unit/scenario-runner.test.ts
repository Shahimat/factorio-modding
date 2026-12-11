import assert from 'node:assert/strict';
import { tmpdir } from 'node:os';
import { test } from 'node:test';

import type { ScenarioGame } from '../../src/scenario-runner.ts';
import { runScenarioGame } from '../../src/scenario-runner.ts';
import { checkTrace, type NativeEvent } from '../../src/protocol.ts';
import { profileFor } from '../../src/profiles.ts';
import { describeStop, stopDiagnosis } from '../../src/journal.ts';
import { openCaptureBridge } from '../../src/udp-bridge.ts';

const LIMITS = { timeoutMs: 5000, noEventMs: 2000, stallMs: 2000 };

/** A child process that prints protocol lines and plays the OUTER host: it serves UDP commands on the port the bridge passes. */
function fakeGame(behaviour: { readonly onPacket: string; readonly start: string }): (nodePort: number) => Promise<ScenarioGame> {
  const script = `
    const dgram = require('node:dgram');
    const port = Number(process.argv[process.argv.indexOf('--enable-lua-udp') + 1]);
    const emit = (fields) => console.log('  16.829 Script @__shm-ui-test-engine__/scenario-driver.lua:31: SHM_UI_TEST '
      + JSON.stringify({ protocol: 1, run_id: 'run-test', tick: 0, ...fields }));
    const socket = dgram.createSocket('udp4');
    socket.on('message', (message) => { const packet = JSON.parse(message.toString()); console.log('UDP ' + message.toString()); ${behaviour.onPacket} });
    socket.bind(port, '127.0.0.1', () => { ${behaviour.start} });
    setInterval(() => {}, 1000);
  `;
  return async () => ({ binary: process.execPath, cwd: tmpdir(), args: ['-e', script, '--'] });
}

const SERVING_HOST = "if (packet.kind === 'capture') emit({type: 'capture', role: packet.role}); if (packet.kind === 'complete') emit({type: 'complete'});";
const READY_SCENE = `
  emit({type: 'started', scenario: 'orbital'});
  emit({type: 'capture-request', role: 'before'});
  setTimeout(() => {
    emit({type: 'result', checks: [{name: 'row collapsed', expected: false, actual: false}]});
    emit({type: 'capture-request', role: 'after'});
  }, 150);
`;

function handshake(events: readonly NativeEvent[]): string[] {
  return events.map((event) => event.type === 'capture' || event.type === 'capture-request' ? `${event.type}:${event.role}` : event.type);
}

test('both screenshots of one process complete right after the result over the UDP bridge', async (t) => {
  t.mock.method(console, 'log', () => {});
  const start = performance.now();
  const run = await runScenarioGame('run-test', ['before', 'after'], LIMITS, fakeGame({ onPacket: SERVING_HOST, start: READY_SCENE }));
  assert.ok(performance.now() - start < 2000, 'completion follows the result within seconds, not a host timer');
  assert.equal(run.process.reason, 'complete');
  assert.deepEqual(handshake(run.events), [
    'started', 'capture-request:before', 'capture:before', 'result', 'capture-request:after', 'capture:after', 'complete',
  ]);
  const packets = run.process.log.split('\n').filter((line) => line.startsWith('UDP ')).map((line): unknown => JSON.parse(line.slice(4)));
  assert.deepEqual(packets, [
    { protocol: 1, run_id: 'run-test', kind: 'capture', role: 'before' },
    { protocol: 1, run_id: 'run-test', kind: 'capture', role: 'after' },
    { protocol: 1, run_id: 'run-test', kind: 'complete' },
  ]);
  assert.ok(run.checks.every((check) => check.passed), JSON.stringify(run.checks));
  assert.ok(checkTrace(run.events, 'run-test', profileFor('orbital')).filter((check) => check.name !== 'native lifecycle').every((check) => check.passed));
});

test('a game that never serves a screenshot keeps receiving the command and ends by the stall bound', async (t) => {
  t.mock.method(console, 'log', () => {});
  const run = await runScenarioGame('run-test', ['before', 'after'], { ...LIMITS, stallMs: 400 },
    fakeGame({ onPacket: '', start: "emit({type: 'started', scenario: 'orbital'}); emit({type: 'capture-request', role: 'before'});" }));
  assert.equal(run.process.reason, 'stalled');
  const resends = run.process.log.split('\n').filter((line) => line.includes('"kind":"capture","role":"before"'));
  assert.ok(resends.length >= 2, `expected resends until the acknowledgment, got ${resends.length}`);
  const failed = run.checks.filter((check) => !check.passed).map((check) => check.name);
  assert.deepEqual(failed, ['process completed']);
  assert.equal(run.journal.lastEvent?.label, 'capture-request before');
  const diagnosis = describeStop(stopDiagnosis(run.process, run.journal));
  assert.match(diagnosis, /^stalled; code=\S+; signal=\S+\n/);
  assert.match(diagnosis, /last event: capture-request before \(\+\d+\.\ds, tick 0\)\n/);
});

test('the host deadline and an unsolicited screenshot end the run with their cause in the checks', async (t) => {
  t.mock.method(console, 'log', () => {});
  const lagging = await runScenarioGame('run-test', ['before', 'after'], LIMITS, fakeGame({ onPacket: '', start: `
    emit({type: 'started', scenario: 'orbital'});
    setTimeout(() => emit({type: 'error', source: 'host',
      message: '[capture] the run did not complete by host tick 15900: the simulation is behind schedule'}), 100);
  ` }));
  assert.equal(lagging.process.reason, 'native-error');
  const deadline = checkTrace(lagging.events, 'run-test', profileFor('orbital')).find((check) => check.name === 'native host');
  assert.deepEqual(deadline, {
    name: 'native host', passed: false,
    detail: '[capture] the run did not complete by host tick 15900: the simulation is behind schedule',
  });

  const unsolicited = await runScenarioGame('run-test', ['before', 'after'], LIMITS, fakeGame({ onPacket: '', start: `
    emit({type: 'started', scenario: 'orbital'});
    emit({type: 'capture', role: 'after'});
  ` }));
  assert.equal(unsolicited.process.reason, 'protocol-error');
  assert.ok(unsolicited.checks.some((check) => check.name === 'process diagnostic' && check.detail === '[capture] unexpected capture'));
});

test('a transport error of the bridge reaches the report as a failed check', async (t) => {
  // Regression: no test confirmed that the single-process path reports the errors of its own bridge.
  t.mock.method(console, 'log', () => {});
  const ports = await openCaptureBridge('run-test', 'before');
  const endpoints = { nodePort: ports.nodePort, gamePort: ports.gamePort };
  await ports.close();
  const run = await runScenarioGame('run-test', ['before', 'after'], { ...LIMITS, stallMs: 400 },
    fakeGame({ onPacket: '', start: "emit({type: 'started', scenario: 'orbital'}); emit({type: 'capture-request', role: 'before'});" }),
    async () => ({ ...endpoints, errors: new Set(['send ENETUNREACH']), observe: () => {}, close: async () => {} }));
  assert.equal(run.process.reason, 'stalled');
  assert.deepEqual(run.checks.find((check) => check.name === 'UDP transport'), { name: 'UDP transport', passed: false, detail: 'send ENETUNREACH' });
});
