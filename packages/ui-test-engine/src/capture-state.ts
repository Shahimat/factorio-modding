import type { NativeEvent } from './protocol.ts';

export type CaptureRole = 'before' | 'after';
export interface HostCommand {
  readonly protocol: 1;
  readonly run_id: string;
  readonly kind: 'capture' | 'complete';
  readonly role?: CaptureRole;
}

/** One or more screenshots per isolated world, requested by INNER in this order; there is deliberately no INNER ACK. */
export class CaptureSequence {
  private readonly runId: string;
  private readonly roles: readonly CaptureRole[];
  private readonly requested = new Set<CaptureRole>();
  private readonly captured = new Set<CaptureRole>();
  private result = false;
  private finishing = false;
  private complete = false;

  constructor(runId: string, roles: CaptureRole | readonly CaptureRole[]) {
    this.runId = runId;
    this.roles = typeof roles === 'string' ? [roles] : roles;
    if (this.roles.length === 0 || new Set(this.roles).size !== this.roles.length) throw new Error('[capture] distinct capture roles required');
  }

  accept(event: NativeEvent): HostCommand | undefined {
    if (event.run_id !== this.runId || this.complete) throw new Error('[capture] foreign or already completed phase');
    if (event.type === 'capture-request') {
      if (event.role !== this.roles[this.requested.size] || this.requested.has(event.role)) throw new Error('[capture] duplicate or wrong capture request');
      this.requested.add(event.role);
      return { protocol: 1, run_id: this.runId, kind: 'capture', role: event.role };
    }
    if (event.type === 'capture') {
      if (!this.requested.has(event.role) || this.captured.has(event.role)) throw new Error('[capture] unexpected capture');
      this.captured.add(event.role);
    }
    if (event.type === 'result') {
      if (this.result) throw new Error('[capture] duplicate result');
      this.result = true;
    }
    if (event.type === 'complete') {
      if (this.captured.size !== this.roles.length || !this.result || !this.finishing) throw new Error('[capture] premature complete');
      this.complete = true;
    }
    if (this.captured.size === this.roles.length && this.result && !this.finishing) {
      this.finishing = true;
      return { protocol: 1, run_id: this.runId, kind: 'complete' };
    }
    return undefined;
  }
}
