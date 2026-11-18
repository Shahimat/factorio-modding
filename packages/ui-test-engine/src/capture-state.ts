import type { NativeEvent } from './protocol.ts';

export type CaptureRole = 'before' | 'after';
export interface HostCommand {
  readonly protocol: 1;
  readonly run_id: string;
  readonly kind: 'capture' | 'complete';
  readonly role?: CaptureRole;
}

/** One terminal image per isolated world: there is deliberately no INNER ACK. */
export class CaptureSequence {
  private readonly runId: string;
  private readonly role: CaptureRole;
  private requested = false;
  private captured = false;
  private result = false;
  private finishing = false;
  private complete = false;

  constructor(runId: string, role: CaptureRole) {
    this.runId = runId;
    this.role = role;
  }

  accept(event: NativeEvent): HostCommand | undefined {
    if (event.run_id !== this.runId || this.complete) throw new Error('[capture] foreign or already completed phase');
    if (event.type === 'capture-request') {
      if (event.role !== this.role || this.requested) throw new Error('[capture] duplicate or wrong capture request');
      this.requested = true;
      return { protocol: 1, run_id: this.runId, kind: 'capture', role: this.role };
    }
    if (event.type === 'capture') {
      if (!this.requested || this.captured || event.role !== this.role) throw new Error('[capture] unexpected capture');
      this.captured = true;
    }
    if (event.type === 'result') {
      if (this.result) throw new Error('[capture] duplicate result');
      this.result = true;
    }
    if (event.type === 'complete') {
      if (!this.captured || !this.result || !this.finishing) throw new Error('[capture] premature complete');
      this.complete = true;
    }
    if (this.captured && this.result && !this.finishing) {
      this.finishing = true;
      return { protocol: 1, run_id: this.runId, kind: 'complete' };
    }
    return undefined;
  }
}
