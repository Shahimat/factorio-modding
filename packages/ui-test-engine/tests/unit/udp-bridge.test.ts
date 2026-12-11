import assert from 'node:assert/strict';
import { createSocket, type Socket } from 'node:dgram';
import { setTimeout as sleep } from 'node:timers/promises';
import { test } from 'node:test';

import type { NativeEvent } from '../../src/protocol.ts';
import { openCaptureBridge } from '../../src/udp-bridge.ts';

function event(overrides: Record<string, unknown>): NativeEvent {
  return {protocol: 1, run_id: 'run-x', tick: 1, ...overrides} as NativeEvent;
}

async function bindReceiver(socket: Socket, port: number): Promise<void> {
  for (let attempt = 0; attempt < 10; attempt += 1) {
    try {
      await new Promise<void>((resolve, reject) => {
        socket.once('error', reject);
        socket.bind(port, '127.0.0.1', () => {
          socket.off('error', reject);
          resolve();
        });
      });
      return;
    } catch (cause: unknown) {
      if ((cause as NodeJS.ErrnoException).code !== 'EADDRINUSE') throw cause;
      await sleep(20);
    }
  }
  throw new Error('receiver port never became available');
}

test('capture bridge delivers commands to the game port, resends and stops on acknowledgment', async () => {
  const bridge = await openCaptureBridge('run-x', 'after');
  assert.notEqual(bridge.nodePort, bridge.gamePort);
  const game = createSocket('udp4');
  const received: string[] = [];
  game.on('message', (message) => received.push(message.toString()));
  await bindReceiver(game, bridge.gamePort);
  try {
    bridge.observe(event({type: 'capture-request', role: 'after'}));
    await sleep(250);
    assert.ok(received.length >= 2, `expected resends, got ${received.length}`);
    const first = received[0];
    assert.ok(first !== undefined, 'expected at least one datagram');
    assert.deepEqual(JSON.parse(first), {protocol: 1, run_id: 'run-x', kind: 'capture', role: 'after'});

    const afterCapture = received.length;
    bridge.observe(event({type: 'capture', role: 'after'}));
    await sleep(250);
    assert.equal(received.length, afterCapture, 'acknowledged capture must stop the resend loop');

    bridge.observe(event({type: 'result', checks: []}));
    await sleep(250);
    assert.ok(received.length > afterCapture, 'result must emit the complete command');
    const last = received[received.length - 1];
    assert.ok(last !== undefined, 'expected complete datagram');
    assert.deepEqual(JSON.parse(last), {protocol: 1, run_id: 'run-x', kind: 'complete'});

    const afterComplete = received.length;
    bridge.observe(event({type: 'complete'}));
    await sleep(250);
    assert.equal(received.length, afterComplete, 'completed phase must stop all sends');
    assert.throws(() => bridge.observe(event({type: 'result', checks: []})), /foreign or already completed/);
    assert.equal(bridge.errors.size, 0);
  } finally {
    await bridge.close();
    game.close();
  }
});

test('capture bridge serves two screenshots of one process in order and sends complete after the second', async () => {
  const bridge = await openCaptureBridge('run-x', ['before', 'after']);
  const game = createSocket('udp4');
  const received: string[] = [];
  game.on('message', (message) => received.push(message.toString()));
  const packet = (text: string | undefined): unknown => JSON.parse(text ?? '{}');
  await bindReceiver(game, bridge.gamePort);
  try {
    bridge.observe(event({type: 'capture-request', role: 'before'}));
    await sleep(150);
    assert.deepEqual(packet(received[0]), {protocol: 1, run_id: 'run-x', kind: 'capture', role: 'before'});

    const beforeAck = received.length;
    bridge.observe(event({type: 'capture', role: 'before'}));
    await sleep(250);
    assert.ok(received.length >= beforeAck);
    bridge.observe(event({type: 'result', checks: []}));
    await sleep(150);
    assert.equal(received.length, beforeAck, 'the result alone commands nothing while a screenshot is missing');

    bridge.observe(event({type: 'capture-request', role: 'after'}));
    await sleep(150);
    assert.deepEqual(packet(received.at(-1)), {protocol: 1, run_id: 'run-x', kind: 'capture', role: 'after'});
    bridge.observe(event({type: 'capture', role: 'after'}));
    await sleep(150);
    assert.deepEqual(packet(received.at(-1)), {protocol: 1, run_id: 'run-x', kind: 'complete'});
    bridge.observe(event({type: 'complete'}));
    const afterComplete = received.length;
    await sleep(250);
    assert.equal(received.length, afterComplete, 'completed phase must stop all sends');
    assert.equal(bridge.errors.size, 0);
  } finally {
    await bridge.close();
    game.close();
  }
});
