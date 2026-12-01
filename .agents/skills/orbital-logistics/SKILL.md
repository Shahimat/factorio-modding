---
name: orbital-logistics
description: Вход в работу с Orbital Logistics. Загружай при изменении назначений, обмена грузом, модалки или выборе проверки этого мода.
---

# Orbital Logistics

Начни с [карточки мода](../../../.oc/data/components/orbital-logistics.yml):
`paths` ведёт к контроллеру и GUI, `invariants` — к ограничениям восстановления
реестра и груза. Сверяй изменение с [правилами назначений](../../../.oc/data/specs/orbital-assignment-logic.yml)
и связанным кейсом: пункт ТЗ задаёт требование, а `verified_note` — что
проверено. Исходники мода лежат в `mods/shm-orbital-logistics/`.

Выбирай проверку по результату. Для чистого правила — `npm test -w shm-orbital-logistics`;
для раскрытия строки, миграции по засеянным следам и Q на настоящей руке —
`npm run test:ui:orbital`, для редактора назначений — `npm run test:ui:orbital-v2`.
На обычной карте за обмен отвечает набор `assignments`, за бюджет обработчиков —
`perf`; запуск из корня: `node mods/shm-orbital-logistics/tests/ui/depot-run.ts --suite <набор>`.
Отрицательный контроль и границы доказательства смотри в кейсе. Для поведения
вне стенда используй соответствующий шаг [ручной проверки](../../../.oc/manuals/test-orbital-manually.md).

Для игры напрямую с рабочей копией проверь `gui-engine/` внутри каталога мода:
одного симлинка мода игре недостаточно. Подключение библиотеки — в разделе
[dev-play библиотеки gui-engine](../../../packages/gui-engine/README.md#игра-напрямую-с-рабочей-копией-мода-dev-play).
