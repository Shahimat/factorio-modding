---
name: orbital-logistics
description: Вход в работу с Orbital Logistics. Загружай при изменении назначений, обмена грузом, модалки или выборе проверки этого мода.
---

# Orbital Logistics

Начни с [карточки мода](../../../.oc/data/components/orbital-logistics.yml):
пути, инварианты, кейсы и manuals. Изменение назначений сверяй с
[правилами назначений](../../../.oc/data/specs/orbital-assignment-logic.yml).

Выбирай проверку по результату:

- чистое правило — `npm test -w shm-orbital-logistics`;
- раскрытие строки, миграция по засеянным следам и Q на настоящей руке —
  `npm run test:ui:orbital`;
- редактор назначений — `npm run test:ui:orbital-v2`;
- сохранение и загрузка назначений — `npm run test:ui:orbital-save-load`;
- обмен на обычной карте — набор `assignments`, бюджет обработчиков — набор `perf`.

Наборы запускают из корня:

```sh
node mods/shm-orbital-logistics/tests/ui/depot-run.ts --suite <набор>
```

Отрицательный контроль и границы доказательства смотри в кейсах карточки мода.
Для поведения вне стенда используй соответствующий шаг
[ручной проверки](../../../.oc/manuals/test-orbital-manually.md).
