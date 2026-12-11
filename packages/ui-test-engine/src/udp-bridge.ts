import { createSocket, type Socket } from 'node:dgram';

import { CaptureSequence, type CaptureRole, type HostCommand } from './capture-state.ts';
import type { NativeEvent } from './protocol.ts';

async function bind(socket: Socket): Promise<number> {
  return new Promise((resolve, reject) => {
    socket.once('error', reject);
    socket.bind(0, '127.0.0.1', () => {
      socket.off('error', reject);
      const address = socket.address();
      resolve(address.port);
    });
  });
}

async function close(socket: Socket): Promise<void> {
  await new Promise<void>((resolve) => {
    try { socket.close(() => resolve()); }
    catch { resolve(); }
  });
}

/** `roles` lists the screenshots INNER requests in this isolated world, one for a spec phase. */
export async function openCaptureBridge(runId: string, roles: CaptureRole | readonly CaptureRole[]) {
  const socket = createSocket('udp4');
  const reservation = createSocket('udp4');
  const errors = new Set<string>();
  let timer: ReturnType<typeof setInterval> | undefined;
  let pending: HostCommand | undefined;
  let closed = false;
  try {
    const nodePort = await bind(socket);
    const gamePort = await bind(reservation);
    await close(reservation);
    socket.on('error', (err) => errors.add(err.message));
    const state = new CaptureSequence(runId, roles);
    const send = (): void => {
      if (closed || pending === undefined) return;
      socket.send(JSON.stringify(pending), gamePort, '127.0.0.1', (err) => {
        if (err) errors.add(err.message);
      });
    };
    return {
      nodePort, gamePort, errors,
      observe(event: NativeEvent): void {
        const command = state.accept(event);
        if (event.type === 'capture' || event.type === 'complete') pending = undefined;
        if (command !== undefined) {
          pending = command;
          send();
          timer ??= setInterval(send, 100);
          timer.unref();
        }
      },
      async close(): Promise<void> {
        closed = true;
        if (timer !== undefined) clearInterval(timer);
        await close(socket);
      },
    };
  } catch (err: unknown) {
    await Promise.all([close(socket), close(reservation)]);
    throw err;
  }
}
