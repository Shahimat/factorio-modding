# Рабочий контекст между сессиями

Короткоживущий handoff; канон — `context/index.yml`, очередь —
`context/views/goals.yaml`. Процедуры — `.agents/skills/closeout/SKILL.md`
и `.agents/skills/startup/SKILL.md`. Это не dump фактов и не журнал прогресса.
Запись снимается только после переноса знания или явной отмены основания.

## 2026-11-27, пауза владельца — шестой раунд сделан, не застейджен и не закоммичен

Приоритет: живой прогон владельца по manual test-orbital-manually (новые
и изменённые шаги 1–3, 7–9, 19, 21), затем решение по открытым вопросам
ниже. В индексе по-прежнему пять тикетов прежней сессии (запись ниже);
правки этой сессии лежат поверх них в рабочей копии незастейдженными, в
тех же файлах — разделять или коммитить одним, решает владелец.

Сделано, канон обновлён:

- Дизайн: `specs/orbital-assignment-logic.md` — единственный документ
  дизайна (правила владельца дословно + исполнение капсулами мода, «один
  предмет — одно назначение», количества, границы, сценарии приёмки).
  `specs/orbital-toggle-design.md` удалён из рабочей копии по решению
  владельца (записи раундов не ведутся; удаление не застейджено). Ссылки
  переведены: цель orbital-v2-toggle, entity, gui README, заголовок
  `prototypes/filters.lua`, CHANGELOG 2026-11-27.
- Визуальные замечания 1–7 из живой игры: выбор типа глифом, урна группы у
  карандаша, тултип слота (имя, наличие/в пути, описание игры), груз в
  пути (обводка и число), только доступные предметы в пустом слоте, клик
  по остановке маршрута, значок переноса предметом в руке. Устройство и
  решения — entity orbital-logistics (v2_scheme), behavior
  orbital-v2-detail-edits и новый orbital-route-stop-opens-remote-view.
- Замер капсул 50/200/300 платформ: факты 2026-11-27 в entity
  engine-space-platforms (порция 25 получателей с бюджетом 6 — 0,22 мс;
  потолок задаёт получатель, ~0,35 капсулы/с), пробы `pods`/`hatches` и
  починенный раннер в `poc/shm-orbital-logistics-probe/depot/`.
- gui-engine: статические свойства (`static` + `static_version`) для
  длинного фильтра выбора — README, entity, behavior
  gui-engine-reactive-components.

Проверки: unit Lua мода 118/118, gui-engine 40/40; нативный профиль
orbital-v2 PASS `.work/ui-test-engine/run-vxdLig`, negative FAIL/1
`run-zvznVg`; gui-engine native PASS `run-ra8J0U`; профиль orbital PASS
`run-g9oD3u`; `npm run check` зелёный. Одноразовые пробы значка —
`.work/ol-probe/` (раннер `run-probe.mts` со спекой из /tmp, эфемерно):
`run-dragghost-hMF5vC` — рука берёт предмет на нажатии, очищается после
переноса, отмены, клика и через 60 тиков без событий; `run-itemsdump-*`.

Ждут решения владельца (не в очереди задач):

- Значок переноса: предмет в руке настоящий — до 60 тиков после
  отпускания вне модалки игрок может потратить его действием без событий
  мода (один предмет). После живого прогона решить: оставить, сжечь окно
  или снять значок.
- Обслуживает ли диспетчер капсул запросы ванильных платформ без
  назначений (флаг отдачи платформам всегда выключен) — записано в
  description цели.
- Технические предметы чужих модов без `hidden` в выборе (насос
  «invisible-throughput-limiter-pump») — правило не выбрано; записано в
  description цели.
- Мод README (описание для портала) под новые возможности не правился.

Факты движка исследования 2026-11-25 (флаг хаба, нулевой фильтр от
площадки, minimum_delivery_count, точка отдачи хаба) помечены в entity
engine-space-platforms «журналы утрачены — повторить»: сценарии жили в
/tmp и пропали. Перед опорой на них в диспетчере — перенести пробы в
`poc/shm-orbital-logistics-probe/depot/` и повторить.

Сообщения коммитов новых тикетов (по одному на тикет; визуальные правки
лежат в одних файлах — допускается один коммит по объединённому
сообщению в конце):

```
docs(orbital): make the assignment logic spec the single design document

- add the pod-based execution, the one-item rule, quantities, boundaries and acceptance scenarios to the owner's assignment rules
- remove the toggle design document and point the goal, the entity and the GUI readme at the single spec
- add the move to the new design, the pod dispatcher and the one-item check to the goal queue
```

```
test(orbital): measure the cost of mod cargo pods on 50, 200 and 300 platforms

- fix the PoC runner path and add the pods and hatches probes with a summary and tests
- record the pod costs, the hatch cadence and the throughput ceiling as engine facts
```

```
feat(gui-engine): add static properties written only when their version changes

- keep heavy element values such as a long chooser filter out of the per-pass diff
- cover creation, a version change, recreation and a missing version with a unit test and describe the feature in the README and the entity
```

```
fix(orbital): pick the assignment type from the glyph alone and keep the group trash by the pencil

- make the pencil edit the name only and let the type glyph open the type strip, where a click applies the type at once and closes it
- place the group trash as the pencil's square right after it
- check both row modes and the trash placement in the native profile and update the manual and the docs
```

```
feat(orbital): show the item, its stock and its delivery on a board slot

- name the item in the slot tooltip next to the stock on the platform, the cargo in transit, the mod hints and the game's own item tooltip
- outline a slot with cargo in transit like an active hub slot and show the in-transit count in its corner
- verify the tooltip data in the native profile and describe the slot in the entity, the behavior and the manual
```

```
feat(orbital): offer only available items in an empty board slot

- list the items the force can get by the game's unlock rule, drop hidden prototypes and refresh the list after a research
- keep the long filter out of the per-pass diff through the static properties of gui-engine and cover the rule with unit tests and the native profile
```

```
feat(orbital): open the planet of a route stop in remote view on click

- switch the player to remote view on the surface of the stop and keep the modal open
- verify the controller, the surface and the modal with a native click and record the behavior
```

```
feat(orbital): show the dragged slot under the cursor

- put one piece of the item into an empty hand for the time of a drag and clear the hand on every end of the drag
- drop the icon after sixty ticks when the release gives no event
- accept the gesture and the hand states by a one-off native probe and record the engine facts
```

Объединённое сообщение, если визуальные тикеты идут одним коммитом:

```
feat(orbital): polish the assignment detail per the sixth live round

- make the pencil edit the name only and let the type glyph open the type strip, where a click applies the type at once and closes it
- place the group trash as the pencil's square right after it
- name the item in the slot tooltip next to the stock, the cargo in transit, the mod hints and the game's own item tooltip, and outline a slot with cargo in transit
- offer only available items in an empty slot and open the planet of a route stop in remote view on click
- show the dragged slot under the cursor as an item in the player's hand and clear the hand on every end of the drag
- verify the changes in the native profile and record the behavior, the engine facts and the manual steps
```

## 2026-11-25, закрытие сессии — пять тикетов сделаны, ждут коммита и живого прогона

Приоритет: коммит владельца, затем живой прогон по manual
test-orbital-manually. В рабочей копии без коммита лежат пять тикетов
(сообщения ниже, в порядке): четвёртый раунд v2-детали по шести замечаниям
(застейжен владельцем), исправление коллизии имён в gui-engine,
восстановление gui-engine после ошибки отрисовки, пятый раунд v2-детали по
двенадцати замечаниям теста и проводка тика (исправлена при закрытии по «да»
владельца). Файлы разделимы по путям: движок — `packages/gui-engine/**` с его
behaviors и `docs/entities/gui-engine.yml`; мод —
`mods/shm-orbital-logistics/**`, `packages/ui-test-engine/**` и документация
Orbital; общие — `CHANGELOG.md`, `context/index.yml`, `context/main.md`.
Проводка тика делит с пятым раундом `control.lua`, `tests/e2e/orbital-v2.spec.lua`
и документацию Orbital; свои файлы — `src/gui/tick.lua`,
`tests/unit/tick.test.lua`, `tools/lib/lua-dialect.ts` с тестом, convention
`testing`. Новые файлы без индекса — `src/gui/tick.lua`,
`src/gui/events/on_confirm.lua`, `src/gui/modal/feat/group_gui.lua`,
`tests/unit/tick.test.lua`; `segment_gui.lua` удалён.

Проводка тика (сделано): `control.lua` подписывал на `on_tick` четыре
обработчика, а игра оставляет только последнюю подписку (факт —
engine-ui-simulations, проба run-GMYXkM). В живой игре из-за этого окно
количества вставало в левый верхний угол (жалоба владельца №6 из теста
2026-11-24), не шёл секундный проход движка и модели, не работал ремонт
кнопки меню; нативный стенд этого не видел — в simulation модовый `on_tick`
не тикает, хуки раздаёт драйвер. Теперь `control.lua` подписывает один
диспетчер `src/gui/tick.lua` (шаги: модель, движок, кнопка, фокус, демо),
lint отклоняет повторную подписку на событие в одном файле (правило
`duplicate-event-handler`, convention `testing`), профиль зовёт диспетчер
через remote `on_game_tick`. Вживую исправление ещё не проверялось — шаг 8
manual: окно количества под слотом доказывает, что тик мода работает.

Пятый раунд (решения владельца 2026-11-25, канон — behavior
orbital-v2-detail-edits, entity orbital-logistics, specs/orbital-toggle-design.md):
сущность мода в интерфейсе и документации — «назначение» (en assignment; в
коде и реестре осталось `filter`), группы предметов оформлены как секции
хаба (имя или «[Группа не назначена]», карандаш с окном «Изменить
логистическую группу», красная урна, «Добавить группу» всегда), пустые
группы не убираются сами — урна снимает любую, новое назначение получает
одну пустую группу; окно количества — под щёлкнутым слотом по координате
клика, ползунок стопок 0–9, Enter при любом фокусе; снабжение склада —
радиокнопки; слоты планет — размера слотов доски. Другая первопричина
симптомов того теста — коллизия имён в gui-engine при сдвиге позиционных
ключей пикера планет (44 ошибки «already present» в журнале владельца,
радиокнопки обе отмечены): исправлена, движок восстанавливает упавший root
следующим проходом. Прежние записи handoff сняты: «после Lua-ошибки рендера
модалка застревает» — задачи нет; «уехавшая кнопка закрытия» — артефакт
пробы; старый zip в каталоге модов владелец удалил.

Проверки сессии: `npm run check` зелёный; unit Lua мода 114/114,
gui-engine 39/39; нативный orbital-v2 PASS `.work/ui-test-engine/run-ZpIpW1`
(23 клика и шаг before с диспетчером тика), negative FAIL/1 `run-qLZD42`;
прежний профиль orbital PASS
`run-Oc1Pbf`; gui-engine native 10/10 `run-Y16xkz`, negative FAIL/1
`run-hot3fk`. Одноразовые пробы (суть — в verified_note
orbital-v2-detail-edits и в claims engine-ui-simulations): вид всплывающих
окон `run-mASDQt`, единицы координаты клика на scale 2 `run-odxmmc`, события
скриптовых записей `run-rMpR3n`, коллизия до/после `run-ntWqNT` /
`run-HHZNuR`, замена обработчика `run-GMYXkM`. Пробы запускались скриптом вне
репозитория (`/tmp/opencode/ol-probe/run-probe.ts` — обёртка над
`prepareProfileFiles` и `runProcess` профиля orbital-v2 со спекой из /tmp,
без правки `profiles.ts`); /tmp эфемерен — при необходимости пересобрать по
`runPreparedPoc`.

Стенд не может осмотреть ванильное окно хаба (в 2.1.25 оно не видно модам в
simulation и не рисуется на снимке, исходники — в бинарнике): устройство
ванильных групп взято со скриншотов владельца и строк `core/locale`;
само ванильное окно «Изменить логистическую группу» владелец не показывал —
устройство окна группы собрано из строк игры и вики.

Блокеры той же цели: живой прогон владельца по manual
test-orbital-manually — в профиле не подаются ввод текста, клавиша Enter,
Ctrl при подтверждении, выбор предмета, правый клик, зажатие, ползунок и
выбор в списке (шаги 1–25 и 28; первым — шаг 8); шаг 26 — окно выбора
предмета в хабе больше не закрывается само (behavior
orbital-hub-chooser-stays-open, verified: false: нативно сцена не
воспроизводится). Владельцу перед прогоном перезапускать игру: в моде новая
привязка клавиши (стадия data).

Ждёт решения владельца (вне очереди задач, из прежней записи):

- локальные правки поставляемых skills не перенесены в источник ai-prompts
  (он вне корня этого проекта): gui-lua — фраза «стиль frame не принимает
  spacing» (2026-11-24), lua-editing — разделение `prototypes/` и `src/gui/`;
  сверка source-sync покажет расхождение SHA этих двух файлов — перенести
  правки в источник отдельной сессией в его корне или принять расхождение.

Решения 2026-11-24 уже в каноне: PNG-oracle кольца и склада в ui-test-engine
помечены `@deprecated`, удаление — low-тикет ui-engine-deprecated; changelog
мода и версия 1.0.0 — тикет цели orbital-v2-toggle. Лист кандидатов глифов
`.work/orbital-icons/` (эфемерный) больше не нужен — выбор сделан и
перенесён в `tools/lib/orbital-art.ts`.

Сообщения коммитов:

```
feat(orbital): make the v2 detail work like the vanilla filter grid

- write hub sections and the menu button only on change so an open item chooser in the hub stays open
- move "+ Filter" into the list header and filter removal into a red trash of its row
- switch the intake source to three radio buttons like the hub's import selector
- keep the items of a filter in blocks that link to vanilla logistic groups of the force, each with an on/off checkbox, a group selector, a rename pencil and a trash
- lay the board out in rows of ten with kept slot positions and a row added when the last slot is taken
- drag a filled slot with the left button held: a custom input reports the press and the release hover drops the item
- open an amount window with a slider, a value field and a check mark on a click on a filled slot and shorten big counts
- redraw the kind glyphs as a shield, a planet with a crate and a crate with an arrow
- cover slot positions, count captions, blocks and the drag input with unit tests and extend the native profile by the amount window, the group link and the block switch
- record the engine input and logistic group facts and the owner's decisions in the entities, behaviors, spec, goal and changelog
```

```
fix(gui-engine): dispose recreated children before creating any new child

- reconcile disposes every old child that cannot be reused before the first new one is created, so a shifted positional key cannot collide with the name of a later sibling
- cover the name collision with a unit test and record the disposal order in the entity, the behavior and the README
```

```
fix(gui-engine): rebuild a root whose render failed without freezing the others

- refresh gives every root its own turn, resets a failed one to its root element and rebuilds it on the next pass while the error still reaches the caller
- cover the reset with a unit test and a native e2e test and describe the recovery in the entity, the behaviors and the README
```

```
feat(orbital): lay the assignment groups out like the hub's sections

- name the mod's entity assignment in the UI of all 11 locales and in the docs, with [Group not assigned] for a group without a name
- show each item group as a hub section with a checkbox, a name, a pencil and a red trash, keep Add group always under the groups and let the trash remove any group while empty ones stay
- open a Change logistic group window from the pencil with the name, the list of the force's groups, group deletion and Ctrl to rename the whole group
- place the amount window under the clicked slot by the click position, with a slider of whole stacks from 0 to 9 and Enter confirming at any focus
- make the depot supply radio buttons and the planet slots the size of the item slots, and let the place picker follow the registry through props
- extend the native profile by the planet shift, the source radios, the group pencil, Add group and the group trash
- record the engine facts, the spec round, the manual, the goal and the changelog
```

```
fix(orbital): run the per-tick steps through one on_tick handler

- call the model, engine, open-button and focus steps from a single dispatcher, because the game keeps one handler per event and only the last of four subscriptions ran
- reject a repeated subscription for the same event in one file in the Lua lint and cover the dispatcher with unit tests
- let the native profile call the dispatcher through remote and describe the wiring in the entity, the behaviors, the goal and the testing convention
```
