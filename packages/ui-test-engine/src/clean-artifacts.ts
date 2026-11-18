import { fileURLToPath } from 'node:url';

import { cleanupUiArtifacts, DEFAULT_RETENTION_TTL_DAYS } from './artifact-policy.ts';

const args = process.argv.slice(2);
let dryRun = false;
let ttlDays: number | undefined;
for (let index = 0; index < args.length; index++) {
  const arg = args[index];
  if (arg === '--dry-run') { dryRun = true; continue; }
  if (arg === '--ttl-days') {
    const value = Number(args[++index]);
    if (!Number.isInteger(value) || value < 0) throw new Error('Usage: npm run clean:ui -- [--dry-run] [--ttl-days <nonnegative integer>]');
    ttlDays = value;
    continue;
  }
  throw new Error('Usage: npm run clean:ui -- [--dry-run] [--ttl-days <nonnegative integer>]');
}
const result = await cleanupUiArtifacts(fileURLToPath(new URL('../../../', import.meta.url)), dryRun, ttlDays);
console.log(JSON.stringify({
  dryRun, ttlDays: ttlDays ?? DEFAULT_RETENTION_TTL_DAYS, ...result, freedMiB: Math.round(result.freedBytes / 1024 / 1024),
}, null, 2));
