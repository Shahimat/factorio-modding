#!/usr/bin/env node
/**
 * Проверка внутренней непротиворечивости проектной документации.
 * Запуск: `npm run check-docs`.
 *
 * После `ai data check` проверяет связи компонентов, требований, механик и
 * кейсов, ссылки на skills, журнал публикаций, индекс процедур и очередь целей.
 */
import { checkLayers } from './lib/check-docs-layers.ts';
import { checkProject } from './lib/check-docs-context.ts';
import { checkIndex, checkQueue } from './lib/check-docs-navigation.ts';
import { GOALS_DIR, INDEX_FILE, PROJECT_FILE } from './lib/docs-model.ts';
import { REPO_ROOT } from './lib/packages.ts';
import { countErrors, formatProblem, type Problem } from './lib/problems.ts';

async function main(): Promise<void> {
  const project = await checkProject();
  const index = await checkIndex();
  const layers = await checkLayers(REPO_ROOT, project.namespaces, index);

  const sections: Array<{ title: string; problems: readonly Problem[] }> = [
    { title: PROJECT_FILE, problems: project.problems },
    { title: INDEX_FILE, problems: index.problems },
    { title: '.oc/data/', problems: layers.problems },
    { title: GOALS_DIR, problems: await checkQueue() },
  ];

  let errorsTotal = 0;
  let warningsTotal = 0;

  for (const section of sections) {
    const errors = countErrors(section.problems);
    const warnings = section.problems.length - errors;
    errorsTotal += errors;
    warningsTotal += warnings;

    const status = errors > 0 ? 'ОШИБКИ' : warnings > 0 ? 'замечания' : 'ок';
    console.log(`${section.title}: ${status}`);
    for (const problem of section.problems) {
      console.log(formatProblem(problem));
    }
  }

  console.log(
    `\nЗаписи: components ${layers.componentCount}, verification-cases ${layers.caseCount}, ` +
    `engine-facts ${layers.engineTopicCount}, specs ${layers.specCount} (пунктов ${layers.pointCount}), ` +
    `mechanics ${layers.mechanicCount}, portal-publications ${layers.publicationCount}; manuals ${index.manualIds.size}`,
  );
  console.log(`Итого: ошибок ${errorsTotal}, замечаний ${warningsTotal}`);

  if (errorsTotal > 0) {
    process.exitCode = 1;
  }
}

await main();
