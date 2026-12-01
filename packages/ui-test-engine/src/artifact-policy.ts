import { join } from 'node:path';

import { cleanupRuns, referencedRunIds } from './artifacts.ts';

/** Finished runs older than this are removed by routine cleanup even inside retention quotas. */
export const DEFAULT_RETENTION_TTL_DAYS = 14;

function ttlDays(value: number | undefined): number {
  if (value === undefined) return DEFAULT_RETENTION_TTL_DAYS;
  if (!Number.isInteger(value) || value < 0) throw new Error('[artifact-policy] ttl days must be a nonnegative integer');
  return value;
}

/** Канонические доказательства обнаруживаются через переносимую документацию, не личный список. */
export async function cleanupUiArtifacts(repository: string, dryRun = true, ttlDaysOverride?: number) {
  const references = await referencedRunIds([
    join(repository, '.oc'), join(repository, 'docs', 'explanation'),
    join(repository, 'README.md'), join(repository, 'CHANGELOG.md'),
    join(repository, 'packages', 'ui-test-engine', 'README.md'), join(repository, 'packages', 'gui-engine', 'README.md'),
  ]);
  return cleanupRuns(join(repository, '.work', 'ui-test-engine'), {
    protectedRunIds: references, dryRun, ttlMs: ttlDays(ttlDaysOverride) * 24 * 60 * 60 * 1000,
  });
}
