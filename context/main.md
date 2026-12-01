# Рабочий контекст между сессиями

Короткоживущий handoff; канон — `context/index.yml`, очередь —
`context/views/goals.yaml`. Процедуры — `.agents/skills/closeout/SKILL.md`
и `.agents/skills/startup/SKILL.md`. Это не dump фактов и не журнал прогресса.
Запись снимается только после переноса знания или явной отмены основания.

## 2026-12-01, релиз Orbital Logistics 1.0.2 опубликован

Портал подтвердил патч с обязательным Space Age через `/full` после того,
как короткий API ещё показывал 1.0.1. Повторно загружать ZIP не нужно.
Сверка архива — в behavior `release-published-via-api`.

## 2026-12-01, релиз 1.0.1 опубликован

Опубликован по решению владельца («апнем патч версию и будем
публиковать», «да» на тексты и запросы): версия 1.0.1 в info.json, раздел
changelog (пипетка в удалённом виде; метки больше не читаются; сохранение
0.1–1.0.0 чистится один раз), `npm run publish:mod` → релиз подтверждён
публичным API, SHA-1 совпал (`c22e6628…`); `edit_details` → описание =
README (с пунктом об обновлении с 0.1–1.0.0), summary, теги, лицензия,
категория без изменений. Zip проверен в игре как его ставит портал:
16/16, `--check-unused-prototype-data` без находок. Патч-версия при
заметном снятии меток — решение владельца, оговорка высказана. Канон —
entity orbital-logistics (package, portal), behaviors
release-published-via-api, mod-zip-matches-portal-rules, entity
mod-portal; тикет T27 снят с очереди.

Что осталось по цели orbital-assignment-logic: T28 (шаги вставки профиля
orbital-v2 — с подмены руки на настоящую). Живым прогоном владельца не
проверено: шаги 6–7 manual после открытия хаба (пипетка в удалённом виде),
шаг 29 (обновление сохранения 1.0.0 с метками). Наблюдение вне тикета:
заголовок строки после цикла «открыть хаб → закрыть» на стенде
возвращается со смещением (~31 px влево, ~6 px вниз); окно хаба при клике
по остановке маршрута остаётся открытым. Открытый вопрос владельца:
учебная страница docs/explanation/shm-orbital-logistics-architecture.html
описывает снятую архитектуру — пометить как историческую или переписать.

Сообщение коммита:

```
chore(delivery): release orbital logistics 1.0.1

- set the version to 1.0.1, pack the zip with the gui-engine runtime, check it in the game as the portal installs it and publish it with the page description brought to the README
- add the changelog section (the pipette in the remote view, tags no longer read, a one-time cleanup of a 0.1–1.0.0 save) and record the release in the behaviors, the entities, the goal and the handoff
```

## 2026-12-01, баг пипетки из живой игры — причина в движке, правка сделана

Воспроизводимые шаги владельца: Q кладёт планету в курсор; после нажатия
кнопки открытия хаба (и, по его догадке, после клика по планете маршрута) Q
перестаёт класть. Причина — движок (пробы на стенде, Factorio 2.1.25,
факты — engine-ui-simulations): обе кнопки переводят игрока в удалённый
вид (`set_controller(remote)` — решения владельца 27–28.11), а в удалённом
виде игра снимает из курсора обычные предметы, поставленные скриптом, в
тот же тик — даже настоящую стопку, перенесённую из инвентаря; предметы с
флагом `spawnable`, чертежи и планы удалённый вид держат. Ванильная
пипетка в удалённом виде (снимок владельца: патроны в курсоре со значком
призрака) кладёт помеченную «временную» стопку — скрипту такой пометки API
не даёт. Правка — одна строка данных: заглушки планет (`src/gui/
pipette_items.lua`) несут `flags = {'spawnable'}`; тип остался `item`
(вариант «тип blueprint» проверялся: требует обязательных `select`/
`border_color` и открывает окно настройки чертежа по клику в мир — снят).

Попутно исправлена запись T26 «тестовый игрок симуляции не держит предмет»:
в виде персонажа держит сколь угодно долго; пустела рука из-за ванильной Q
(очищает руку над нашей модалкой в обоих видах — до обработчика мода) и из-за
удалённого вида. Поэтому пипетка теперь проверяется на стенде на настоящей
руке: профиль orbital, шаги владельца (Q → кнопка хаба → Q в удалённом виде
→ клик по остановке → Q → Q вне планет отпускает), `debug_cursor_read`
адаптера; тест падал на старых заглушках и зелёный на новых. Подмена руки
(`debug_pipette`) осталась только в шагах вставки профиля orbital-v2.
Драйвер стенда получил `hooks` шага (тик → функция): закрыть окно хаба
через 55 тиков после открытия — на ширине стенда оно закрывает правую
часть суженной модалки.

Прежняя правка того же дня (замена содержимого курсора при занятой руке и
замена пересозданного элемента под курсором) сделана по неверной
диагностике и откатана целиком: своя пипетка игры сама очищает руку при
каждом Q, повтор укладки уже закрывал случай «в руке прежняя планета».

Проверки (Factorio 2.1.25 Linux x64): профиль orbital PASS run-rExkDl
(62 строки PASS; негативный FAIL/1 run-Nf1RaX), orbital-v2 PASS run-pblfgh
(негативный FAIL/1 run-hzoPE4), assignments PASS run-assignments-dvQdZ5
(негативный FAIL/1 run-assignments-pH0voo), perf PASS run-perf-L3gE08
(0,18 мс/тик насыщенное); `npm run check` зелёный (unit-тест протокола
движка обновлён под новый порядок шагов профиля orbital). Красный прогон
на прежних заглушках — run-Rfy0DO. Живым прогоном владельца не проверено:
сами шаги 6–7 manual test-orbital-manually после открытия хаба. Наблюдение вне
тикета: после цикла «открыть хаб → закрыть» заголовок строки платформы на
стенде возвращается не точно на прежнее место (имя платформы на ~31 px
левее и на ~6 px ниже; окно хаба при клике по остановке маршрута
остаётся открытым) — владелец по шагу 25 руководства отмечал возврат на
место вживую; отдельного тикета нет.

Открытый вопрос владельца: учебная страница
`docs/explanation/shm-orbital-logistics-architecture.html` описывает снятую
архитектуру — пометить как историческую или переписать; правка HTML только
по явной просьбе.

Сообщение коммита:

```
fix(orbital): keep the planet icon in the cursor in the remote view

- flag the hidden planet icons of the pipette as spawnable: the hub button and a route stop switch the player to the remote view, where the game drops a script-made cursor stack of an ordinary item within the tick
- check the pipette on the real hand of the test player by the steps of the owner: Q, the hub button, Q in the remote view, a stop click, Q, Q off the stops; let a stand step close the hub window some ticks after its click and follow the new step order in the trace test of the engine
- record the engine facts about the cursor stack in the remote view and correct the note that the simulation player cannot hold an item
```

## 2026-11-30, снятие легаси и переименование — T6, T8, T9 сделаны

Сделано по слову владельца «доделай их всех» после релиза 1.0.0; тикеты
цели orbital-assignment-logic.

T6 — легаси снято целиком: удалены решатель меток и его кеш, реестр
платформ, орбитальный след, служебные секции, направленные склады, линии
снабжения и окно линий, `tests/ingame/`, world-набор складов
(`tests/ui/depot-world.lua`, наборы matrix/input/safety/native-minimum/all
запускателя) и 12 behaviors снятых схем. Контроллер обходит только
платформы с назначениями (включение статических секций по месту и проход
диспетчера), снимок хаба (`prototypes/snapshot.lua`) — место, содержимое и
«в пути» для модалки. Для сохранений 0.1–1.0.0 —
`prototypes/legacy_cleanup.lua` в миграции (`controller.migrate`):
возвращает только выключенные старым решателем секции (записи released и
owned_off — галочка игрока не трогается), включает исходные секции
направленного склада, возвращает груз капсул склада источнику, снимает
служебные секции `⚙ Orbital Logistics — auto #N` и `— depot #N` и их группы
без участников, забывает хранилища; группы игрока со старыми метками в имени
остаются обычными секциями, группы линий не трогаются. Канон — entity
orbital-logistics (поля controller, retired_schemes), behavior
orbital-mod-off-releases-hubs; руководство — шаг 29 manual
test-orbital-manually; решение — CHANGELOG 2026-11-30.

T8 — идентификаторы назначений названы `assignment`: имена элементов
`shm_ol_assignment_*`, тег элементов `assignment`, пропы вторых модалок
`assignment`, ключи компонентов (`assignments-title`, `assignments-empty`),
функции `apply.assignment_*`, поля адаптера `debug_assignment*`, ключи
локали (assignments, assignments-empty, assignment-unnamed,
assignment-add-tooltip, assignment-remove) в 11 языках; файлы
`assignment_board_gui.lua` (AssignmentBoard) и `events/on_board_press.lua`.
Не менялись: формат реестра (`entry.filters`), модуль
`prototypes/filters.lua`, имена групп, custom input `shm-ol-filter-drag`
(по нему игра хранит привязку клавиш игрока).

T9 — из локали в 11 языках сняты 35 мёртвых ключей снятых схем (линии,
панель у окна хаба, их команда, import-tooltip, apply, lines); 93 ключа,
наборы всех локалей равны en по составу и порядку, значения выживших
сверены с git HEAD.

Проверки (Factorio 2.1.25 Linux x64). T6: профиль orbital PASS run-XwJgZs
(в сцене — следы снятых схем, шаг раскрытия вызывает миграцию: секция
решателя снова включена, галочка игрока не тронута, служебные секции и
группы сняты, хранилища забыты; первый прогон поймал ошибку очистки —
get_logistic_group с ключом-числом), orbital-v2 PASS run-ZDQ7Yb,
assignments PASS run-assignments-ry3RZJ (155), negative FAIL/1
run-assignments-w6Eqlg, perf PASS run-perf-XbsVvN (мод 0,18 мс/тик
насыщенное, 0,13 мс холостое). T8: orbital PASS run-S80aZZ, orbital-v2
PASS run-xvJCXE (negative FAIL/1 run-LArME0), assignments PASS
run-assignments-3QT0PW (negative FAIL/1 run-assignments-KqC2bL), perf PASS
run-perf-I90ZxF. Финальное состояние T8+T9: orbital-v2 PASS run-gMO81S,
orbital PASS run-C4FnbH. `npm run check`, `check:mod`,
`check-lua` (126 файлов), unit Lua мода 95/95, self-test запускатора 7/7 —
зелёные.

Что не проверено: обновление живого сохранения владельца 1.0.0 с метками
(manual test-orbital-manually, шаг 29). В changelog мода нет записей о
снятии легаси — тикет T27 перед следующей публикацией.

Отступление от правил в раунде: правка `tests/ui/depot-run.ts` (снятие
наборов складов) сделана одноразовым python-скриптом вместо
edit-инструмента — содержание проверено self-test'ом и прогонами.

Открытый вопрос владельца: учебная страница
`docs/explanation/shm-orbital-logistics-architecture.html` описывает снятую
архитектуру (tags.lua, resolver, depot, lines) — пометить как историческую
или переписать под назначения; правка HTML — только по явной просьбе.

Следующее по очереди — T27 (раздел changelog мода следующего релиза) —
перед публикацией; других открытых тикетов разработки у цели нет.

Сообщения коммитов (по одному на тикет, в порядке):

```
refactor(orbital): remove the legacy controller, directed depots and supply lines

- remove the tag resolver, its cache, platform registry, orbit trace, own service sections, directed depots, supply lines and the parked lines window, and clean saves of 0.1–1.0.0 once on configuration change through prototypes/legacy_cleanup.lua
- check the cleanup of the retired schemes with the native orbital profile through dev-only probes and rename the second platform of the v2 profile to a plain one
- bring the entity, behaviors, index, manual, README, LICENSE and the changelog of decisions to the single assignment design
- drop the depot suites from the world launcher and the ingame test script of the mod
```

```
refactor(orbital): name the identifiers of an assignment assignment

- rename the element names to shm_ol_assignment_*, the element tag to assignment, the popup props, component keys and apply functions to assignment, the adapter fields to debug_assignment*, the board widget to AssignmentBoard in assignment_board_gui.lua and the press handler to on_board_press.lua, keeping the registry format, the filters module, the group names and the shm-ol-filter-drag input name
- rename the five locale keys of the assignment list in 11 languages and check the profiles orbital and orbital-v2 and the world suites
- record the naming boundary in the entity, the manual and the dev readme of the gui
```

```
chore(orbital): drop the dead locale keys of the retired schemes

- remove 35 keys of the supply lines, the old hub panel, their command and the unused hints from the 11 locale files, keeping the key sets equal to en (93 keys)
```

## 2026-11-30, релиз 1.0.0 опубликован

Опубликован на портале по решению владельца — до снятия легаси (T6):
`npm run publish:mod` → релиз подтверждён публичным API, SHA-1 совпал
(`eee82e3576a7…`); `edit_details` → summary (301 символ) и описание = README
пакета, сокращённый по замечанию владельца «никто столько читать не будет»
(длинная версия README — в git до коммита релиза). Факты — entity
orbital-logistics (поля package, portal), behaviors
release-published-via-api, mod-zip-matches-portal-rules,
changelog-parses-in-game, mod-loads-in-target-factorio; тикет T7 снят
с очереди цели orbital-assignment-logic. Скриншотов на странице нет —
добавлять через веб-интерфейс портала (API не проверялся).

Попутно — напоминание владельца «не забываем про GUI engine» оказалось
делом: первая сборка zip с библиотекой падала. pack копирует мод с
разыменовыванием ссылок, ссылка разработки
`gui-engine -> ../../packages/gui-engine` становилась настоящим каталогом
в staging, и строгая сборка библиотеки отказывалась (EEXIST). Исправлено в
tools/pack.ts и tools/lib/lua-library.ts (`isDevLibraryLink`), фикстуры
библиотеки исключены из runtime-копии, добавлен регрессионный тест; правило
— entity repo-toolchain (tools/pack.ts). Zip проверен в игре как его ставит
портал (без tests → debug-сборка выключена — путь, который не выполнялся ни
на стенде, ни в живой игре): окно открывается, назначение добавляется и
удаляется, 19/19; `--check-unused-prototype-data` чисто. Одноразовый
сценарий проверки — вне репозитория.

Пипетка Q принята владельцем вживую («Все работает», 2026-11-30). Явной
приёмки остальных пунктов «что стенд не видит» разделов ниже не было —
они остаются справкой, пока владелец не отменит.

Следующее по очереди — T6 (снять легаси: метки, направленные склады,
FactorioTest-набор), затем T8 и T9; следующий релиз — после них.

Сообщение коммита релиза:

```
chore(delivery): release orbital logistics 1.0.0

- test: cover the pack staging of a library dev link and the fixtures exclusion with a unit test
- chore: keep the library dev link out of the dereferencing copy in pack, exclude fixtures from the staged library and set the version to 1.0.0 with the assignment description in info.json
- docs: shorten the README for the portal page, add the 1.0.0 section to the changelog and record the release and the packed-zip check in the behaviors, entities, goal and handoff
```

## 2026-11-29, второй раунд правок по живому прогону — T21–T26 сделаны, ждут записи и живого прогона

Сделано по шести замечаниям владельца после живого прогона раунда T17–T20
(решения — CHANGELOG 2026-11-29): «Источник» транспорта стоит под «Откуда»
в одном ряду с «Куда» и «Отдаём» (T21); текста положения в строке платформы
нет — положение читается подсветкой и тултипами (T22); окно числа больше не
открывается при нажатии на приглушённый слот, перенос с него работает —
накладка стала прозрачной кнопкой игры, клик после переноса глотается (T23);
качество сквозное — предмет есть пара «имя + качество» в реестре, секциях
хаба, недостаче, капсулах и панели, пустой слот предлагает нативный выбор
игры «предмет с качеством», окно числа — вторая модалка фильтра с ячейкой
выбора, кнопкой качества, ползунком, полем и галочкой (T25; замечание про
счёт качества T24 закрыто им же — см. ниже); пипетка Q (T26; уточнение
владельца — пипетка это состояние курсора с иконкой, как в игре): над
остановкой маршрута или планетой пикера кладёт в курсор скрытый предмет
«иконка планеты», над заполненным слотом — одну штуку пары «предмет +
качество»; пикеры не меняются, левый клик по пустому «+» или выбранной
планете вставляет или заменяет, «+» всегда на месте. Канон —
entity orbital-logistics (абзац «Качество», слот, пипетка), behaviors
orbital-v2-detail-edits, orbital-one-item-one-assignment,
orbital-route-shows-schedule-loop, specs/orbital-assignment-logic.md
(правило качества); engine-факты — engine-ui-simulations (накладка
switched-off слота, жест переноса, клавишный custom input без element,
control_press); движок и стенд — entities gui-engine (PROPERTY_NIL) и
ui-test-engine (шаги drag_to и control).

T24 — что показала проверка: `LuaInventory.get_contents()` хаба качество
различает (ключи `имя|качество`), а счёт вёлся только по обычному качеству
по прежнему правилу (T11); снимок владельца «4.0k при 2.0k обычных и 2.0k
редких» на стенде не воспроизвёлся (100 обычных + 100 редких → 2.0k,
run-7Lr0Ri). С T25 слот считает качество своей пары. Если в живой игре
тултип снова покажет сумму — нужен снимок с количеством плит каждого
качества на платформе.

Файлы по тикетам (лежат нестейдженными поверх стейджа T0–T5 и раундов
T10–T20 в тех же путях; делят одни файлы):

- T21 — `shared/detail_views.lua` (source_column, places), feat/
  `platform_detail_gui.lua` (сборка панели без nil-элементов);
- T22 — feat/`platform_row_gui.lua`, `src/gui/model.lua` (поля status и
  location_label сняты), ключи status-orbit/status-flight/status-flight-leg
  ×11 локалей (удалены);
- T23 — `shared/drag.lua` (swallows_click, overlay_button),
  `events/on_gui_click.lua`, `widget/filter_board_gui.lua` (накладка —
  `universe_planet_button`), `shared/apply.lua` (board_move возвращает
  true), `packages/ui-test-engine` (`drag_to` в scenario-driver.lua,
  action `mouse_drag` в protocol.ts и его тесте), профиль (шаг drag);
- T25 — prototypes/`item.lua` (`key_of`, `quality_of`),
  `vanilla_groups.lua`, `filters.lua` (пара в resolve, own_items,
  foreign_of, compile, deficit, normalize, same_slots, write_section,
  rediscover_items), `dispatcher.lua`, `pods.lua` (capacity/send с
  качеством); `shared/board_layout.lua` (пара, set_quality, replace),
  `shared/detail_model.lua`, `shared/detail_views.lua` (предупреждение с
  качеством), `widget/filter_board_gui.lua` (`item-with-quality`, маркер,
  теги board_quality), feat/`amount_gui.lua` (вторая модалка),
  `shared/apply.lua` (board_quality, board_swap, board_pick с качеством),
  feat/`platform_detail_gui.lua`, `overview_layout.lua` (AMOUNT_WIDTH),
  `shared/drag.lua` (призрак с качеством); ключи amount-item-tooltip,
  amount-quality-tooltip ×11; `packages/gui-engine` (`PROPERTY_NIL` в
  shared/constants.lua, render.lua, tests/unit/render.test.lua); адаптер
  (debug_board_quality, debug_close_amount), профиль; спека.
- T26 — `custom_inputs.lua` (`shm-ol-pipette`), `src/gui/pipette_items.lua`
  (скрытые предметы пипетки: планеты со своей иконкой, запас 16 предметов
  со значком луны для спутников; `data.lua` их подключает),
  `shared/constants.lua` (INPUT_PIPETTE, PIPETTE_ITEM, PIPETTE_MOON,
  PIPETTE_MOONS), `shared/pipette.lua` (рука как пипетка: отложенная
  укладка предмета, отпускание, выметание заглушек; для стенда —
  `force`), `shared/hover.lua`, `events/on_pipette.lua`,
  `events/on_cursor_stack_changed.lua`, `events/on_gui_leave.lua`,
  `events/on_gui_hover.lua`, `src/gui/engine.lua` (закрытие модалки
  отпускает пипетку; после отчёта — on_load сохранения без хранилища мода
  больше не падает; unit-тест tests/unit/engine_lifecycle.test.lua),
  `control.lua` (крючки on_player_cursor_stack_changed и шаг тика pipette),
  `widget/places_picker_gui.lua` (действия press/remove под пипеткой),
  `widget/route_bar_gui.lua` (тег route_place, hover), адаптер
  (debug_pipette, debug_pipette_planet), профиль; ключ pipette-moon и
  [controls] shm-ol-pipette ×11; `packages/ui-test-engine` (шаг `control` в
  scenario-driver.lua, action `control` в protocol.ts). Снято после
  уточнения владельца: проп `paste` вниз до пикеров, крючок publish в
  хранилище движка, кнопка-планета вместо «+`.

  После второго отчёта — «?» в пикере (префиксы заглушек совпадали:
  заглушка луны читалась как планета `moon-1`; планеты модов без
  одиночного `icon` попадали в запас лун): префиксы разведены
  (`shm-ol-planet-<имя>`, `shm-ol-pipette-moon-N`,
  `shm-ol-pipette-planet-N` — запас для планет без своей иконки;
  `pipette_items.lua` берёт иконку из `icon` или первого слоя `icons`),
  пикер вставляет только существующее расположение, unit-тест
  tests/unit/pipette.test.lua. После третьего — стенд «вис» на шаге вставки
  с открытым окном «Set the filter»: закрытие окна игры пересозданием «+» в
  обработчике клика было гонкой; вставка перенесена на нажатие кнопки
  (`events/on_filter_press.lua` dispatch'ит действие пикера с synthetic
  event до обработки клика игрой, «+» пересоздаётся всегда при планете в
  руке, клик по «+» при планете в руке глотается) — окно выбора игры не
  открывается; PASS — run-sAdPdO (184 строки PASS; также run-dleHxe и два
  параллельных экземпляра run-xNCu3d, run-A94U92), negative FAIL/1 —
  run-dHdXpw; world-набор assignments PASS run-assignments-KrHnmp (155),
  negative FAIL/1 run-assignments-Jzok08; неизвестное имя не попадает в
  пикер — проверка профиля, заглушки спутника и планеты без иконки — unit
  (tests/unit/pipette.test.lua; на стенде нет ни одного спутника).

   После четвёртого отчёта — Q над слотом не клал предмет в курсор в живой
   игре (причина по коду не найдена): предмет и планета кладутся в курсор
   сразу при нажатии, с повтором, если рука опустеет в ближайшие 10 тиков, и
   строкой `OL-PIPETTE set …` в логе; профиль PASS run-Fhp9E4 — ждёт
   повтора владельца (если не заработает — строки `OL-` из его лога).

Проверки на финальном коде (Factorio 2.1.25 Linux x64): world-наборassignments PASS `.work/ui-test-engine/run-assignments-KrHnmp` (155
проверок), негативный FAIL/1 `run-assignments-Jzok08`; профиль orbital-v2
PASS `run-sAdPdO` (184 строки PASS; шаги drag и control драйвера;
дополнительно PASS run-dleHxe и два параллельных экземпляра run-xNCu3d,
run-A94U92), негативный FAIL/1 `run-dHdXpw`; unit Lua мода 143/143,
gui-engine 41/41; `npm run check`, `check:mod`, `check-lua` зелёные.
После первого отчёта
раунда владелец принёс три вещи: ошибка on_load сохранения без хранилища
мода («attempt to index field 'model'» — исправлена, unit-тест
engine_lifecycle), ошибка загрузки `Unknown flag "hidden"` у предмета
пипетки (hidden — свойство), и замечание к пипетке: «+» с кнопкой-планетой
выглядел как мгновенная копия в оба пикера и убирал пустой фильтр —
пипетка переделана на состояние курсора (см. T26).

Что стенд не видит — закрыть живым прогоном manual test-orbital-manually:
окна выбора игры из мода (список «предмет с качеством» и список качеств,
шаги 7–8), сама рука пипетки — иконка планеты в курсоре после Q, предмет
в курсоре после Q над слотом и вставка кликом по пустому слоту (тестовый
игрок симуляции не держит предмет — на стенде рука подменена; шаги 6–7),
тултип с качеством и маркер качества на слоте (шаг 21), перенос с
приглушённого слота и правый клик по нему (шаги 9, 21), «Источник» под
«Откуда» (шаг 19), отсутствие текста положения в строке и окно маршрута
(шаги 1, 22). Тем же прогоном закрываются непроверенные вживую шаги
прежних раундов (разделы ниже).

Ждут решения владельца (вне очереди задач):

- Спутники планет (например, Мулуна) создаются игрой на лету, без прототипа
  на стадии данных и без файла иконки, а иконка предмета — только файл:
  в курсоре у спутника общий значок луны (`signal-moon`), какая именно
  луна в руке, мод помнит. Если нужен настоящий вид каждого спутника в
  курсоре — только свои картинки в моде (отдельный тикет).
- Вторая модалка сделана как выбор владельца «нативный выбор игры»: клик
  по пустому слоту открывает список игры с качеством, после выбора — окно
  числа (ячейка, качество, ползунок, поле, галочка); клик по ячейке окна
  меняет предмет. Если нужен список внутри самой модалки — отдельный тикет.
- «Отдаём» на широкой модалке идёт в ряд (влезает); столбиком — только в
  узкой панели (`layout.radio_direction`). Если столбик нужен всегда — одна
  константа.
- Открытые вопросы раздела 2026-11-28 — все в силе. Предохранитель «вызов
  имени, не объявленного в файле» — одноразовый скрипт вне репозитория.

Следующее по очереди — T6 цели orbital-assignment-logic: снять
легаси-контроллер, направленные склады и оставшийся FactorioTest-набор.

Сообщения коммитов раунда (по одному на тикет, в порядке):

```
fix(orbital): keep the source radio under the places row of a transport

- move the source radio of a transport into the places row, under From, so the row with To and the delivery radio does not push it down
- add the absent intake view of a transport without a gap in the pane and check the radio in place with the native profile
- record the layout in the entity, the behavior and the manual
```

```
feat(orbital): drop the position text from the platform row

- remove the orbit and flight status label from the row header: the position reads from the highlighted stop or arrow and their tooltips
- drop the status and location fields of the row snapshot and the three locale keys in 11 languages
- check the leg tooltip with the native profile and record the decision in the behavior, the entity and the manual
```

```
fix(orbital): let a drag start on a switched-off slot without opening the amount window

- make the overlay of a switched-off slot a transparent button of the game: a non-button overlay raised its click at the press and no hover at the release, so the window opened at once and the item never moved
- swallow the click the game raises right after a drag move
- give the stand a drag step (mouse down, move, mouse up) with its protocol action, check the drag from a switched-off slot in the native profile and record the engine facts
```

```
feat(orbital): let a filter hold an item of any quality

- make an assignment item the pair "item + quality" through the registry, the hub sections, the shortage, the pod dispatcher and the panel counts, with records without a quality read as normal
- offer the game's own item-with-quality choice in an empty slot and show the quality mark of a slot; make the amount window the second modal of a filter with the item cell, the quality choice, the slider, the field and the confirm, and apply the pair rule of one item — one assignment
- let the engine reset a property to nil, cover the pair rules with unit tests and the quality flow with the native profile, and record the rule in the spec, the behaviors, the entity and the changelog
```

```
feat(orbital): add the pipette for planets and filter items

- bind Q as a non-consuming input: over a route stop or a picker planet it puts the hidden item "planet icon" of that place into the player's hand (a moon or a planet without an icon of its own gets a pooled icon), over a filled slot one piece of the pair "item + quality"; the element under the cursor is the last hovered one since a key input names none, and the hand is filled a few ticks later so the pipette of the game does not clear it
- keep the pickers unchanged under the pipette and paste the planet at the press of the button on their "+" (the "+" is recreated, so the chooser of the game never opens) or over a chosen planet, accept known space locations only, sweep the proxy items out of the player's inventories once the hand lets them go, and keep the load of a save without the gui storage of the mod safe
- give the stand a key step with its protocol action, cover the proxy kinds with a unit test, check the key and the paste with the native profile (the hand of the simulation player is emulated) and record the design in the behaviors, the entity and the manual
```

## 2026-11-29, раунд правок по живому прогону — T17–T20 сделаны, ждут записи и живого прогона

Сделано по четырём замечаниям владельца после живого прогона раунда
T10–T16 (решения — CHANGELOG 2026-11-29): «Отдаём» перенесён под «Куда»
(T17); тултип перелёта и статус «В полёте: <откуда> → <куда>» — словами,
без иконок в тултипах (T18); модалка — 55 % экрана до 1100, длинный цикл
расписания — скользящим окном вместо переноса строками, радиокнопки в узкой
панели столбиком (T19); неактивный слот приглушён, как выключенная секция
хаба, клик и наведение принимает невидимая накладка (T20). Канон — entity
orbital-logistics, behaviors orbital-route-shows-schedule-loop,
orbital-v2-detail-edits; engine-факты — engine-ui-simulations (приглушение
выключенного sprite-button и накладка empty-widget; метка native locator за
краем ячейки с отрицательными отступами).

Файлы по тикетам (лежат нестейдженными поверх стейджа T0–T5 и раунда
T10–T16 в тех же путях; делят одни файлы — разделять или идти одним
коммитом, решает владелец):

- T17 — `shared/detail_views.lua` (sink_column), профиль orbital-v2;
- T18 — `src/gui/model_route.lua` (place_label, route.leg),
  `widget/route_bar_gui.lua` (тултипы плеч), `feat/platform_row_gui.lua`
  (status-flight-leg), ключ ×11 локалей, unit `overview_route.test.lua`,
  профиль (платформа `loop`, LOOP_STOPS);
- T19 — `overview_layout.lua` (window, route_reach, radio_direction,
  PROXY_ROW), `overview_route.lua` (window), `route_bar_gui.lua`,
  `radio_gui.lua` (проп direction), `detail_views.lua`, unit
  `overview_layout.test.lua` и `overview_route.test.lua`, профиль;
- T20 — `shared/slot_state.lua`, `widget/filter_board_gui.lua` (накладка
  `__hit_`), `shared/drag.lua`, board-slot-tooltip ×11, unit
  `slot_state.test.lua`, `tests/ui/adapter.lua` (журнал hover,
  debug_hovers), профиль, `packages/ui-test-engine/src/profiles.ts`.

Проверки на финальном коде (Factorio 2.1.25 Linux x64): world-набор
assignments PASS `.work/ui-test-engine/run-assignments-6DMrwV` (155
проверок), негативный FAIL/1 `run-assignments-8BLXj8`; профиль orbital-v2
PASS `run-XNuHw2` (173 проверки), негативный FAIL/1 `run-JL9s8k`; unit Lua
135/135; `npm run check`, `check:mod`, `check-lua` (101 файл) зелёные.
Снимок `run-uen33f/script-output/ui-test/after.png` просмотрен: приглушённый
слот и окно маршрута выглядят как задумано.

Что стенд не видит — закрыть живым прогоном manual test-orbital-manually:
окно маршрута и его сдвиг при прилёте, тултип стрелки и статус в полёте
(шаги 1, 22); ширина окна и радиокнопки столбиком у суженной рядом с хабом
модалки (шаги 1, 5, 25); клик, правый клик и тултип приглушённого слота
(шаги 8, 21); «Отдаём» под «Куда» (шаги 19, 35). Тем же прогоном
закрываются непроверенные вживую шаги прежних раундов (разделы ниже).

Ждут решения владельца (вне очереди задач):

- «Отдаём» на широкой модалке идёт в ряд — в колонку «Куда» помещается;
  столбиком — только в узкой панели (`layout.radio_direction`, порог 310).
  Если столбик нужен всегда — одна константа.
- Открытые вопросы раздела 2026-11-28 ниже — все в силе. Предохранитель
  «вызов имени, не объявленного в файле» этого раунда — одноразовый скрипт
  вне репозитория, в toolchain не переносился.

Следующее по очереди — T6 цели orbital-assignment-logic: снять
легаси-контроллер, направленные склады и оставшийся FactorioTest-набор.

Сообщения коммитов раунда (по одному на тикет, в порядке):

```
feat(orbital): put the delivery radio of a transport under its destination

- move the delivery radio from its own block into the To column right under the planet picker, so the receiver of the cargo reads next to the place it is delivered to
- add the column to the places view of the detail panel and keep the planet picker unchanged
- check the radio in place with the native profile and record the layout in the entity, the behavior and the manual
```

```
feat(orbital): name the flight legs of the route in words

- give each route arrow a tooltip with the names of its two planets as text, and the active one the flight from the last visited planet to the next one
- word the flight status of the platform row as the names of both planets instead of a row of icons
- cover the labels with unit tests and a third platform with a schedule loop in the native profile, and record the wording in the behavior, the entity and the manual
```

```
feat(orbital): show a long schedule loop as a window and narrow the modal

- replace the wrapping of a loop that does not fit the header with a window of three stops and arrows on each side of the current stop, the last visited one in flight, closing over the ends of the schedule behind a leading arrow
- take 55 percent of the screen for the modal up to 1100 and lay the source, delivery and supply radios out in a column where the row does not fit
- cover the window, the reach and the radio direction with unit tests and a third platform with sixteen stops in the native profile, and record the design in the behavior, the entity and the changelog
```

```
feat(orbital): give a board slot an inactive, dimmed state

- dim a slot the way the game dims a switched-off hub section wherever the assignment cannot take the item now: in flight, away from its intake orbit or with its group switched off, with the minimum in grey, while transit and short keep their looks
- keep the slot working through an invisible overlay that takes the click, the tooltip and the hover in place of the switched-off button, and highlight the dimmed button under it while a drag is armed
- state the rule as a pure function with a unit test, check the overlay with a native click, a hover and a confirm in the profile, and record the design in the locale, the entity, the behavior and the manual
```

## 2026-11-28, раунд правок по живому прогону — T10–T16 сделаны, ждут записи и повторного живого прогона

Сделано по семи замечаниям владельца после живого прогона T4 (решения — в
описании цели orbital-assignment-logic и CHANGELOG 2026-11-28): демо-команда
снята целиком (T10), слот считает только обычное качество (T11), слот как
слот запроса хаба — число справа внизу, без синего числа, красный при
недостаче (T12), хаб и взгляд по клику на имя (T13), окно числа сразу после
выбора предмета (T14), «Отдаём: Планете / Платформам / Любому» у транспорта
(T15), фокус поля имени окна группы (T16). Канон — entity orbital-logistics,
behaviors orbital-v2-detail-edits, orbital-platform-name-opens-hub,
orbital-assignment-planet-exchange, orbital-assignment-pod-exchange;
правило получателя — в specs/orbital-assignment-logic.md.

Файлы по тикетам раунда (T0–T5 застейджены владельцем, раунд лежит поверх
ними в рабочей копии; файлы тикетов делят одни и те же пути):

- приёмка T4 — behaviors orbital-assignment-*, orbital-dispatcher-fits-tick-budget,
  orbital-v2-detail-edits, CHANGELOG, цель, этот handoff;
- T10 — control.lua, tests/debug.lua, tests/demo/* (удалены),
  tests/ingame/{core,suite}.lua и network.lua (удалён), unit-тест сети
  (удалён), описание debug-настройки в 11 локалях, src/gui/README.md,
  поля debug/demo/demo_network сущности, behaviors orbital-depot-filled-from-planet,
  orbital-transit-into-depot, orbital-demo-network… (удалён), manual
  run-orbital-demo (удалён), ссылки в test-orbital-manually и индексе;
- T11 — shared/detail_model.lua, профиль orbital-v2;
- T12 — shared/slot_state.lua (новый) и его unit-тест,
  widget/filter_board_gui.lua, styles.lua, overview_layout.lua,
  detail_model.lua, detail_views.lua, board-slot-tooltip в 11 локалях;
- T13 — feat/platform_row_gui.lua, profiles.ts;
- T14 — filter_board_gui.lua, detail_views.lua, feat/platform_detail_gui.lua,
  shared/apply.lua, src/gui/engine.lua, tests/ui/adapter.lua;
- T15 — prototypes/filters.lua, dispatcher.lua, detail_model.lua,
  detail_views.lua, platform_detail_gui.lua, apply.lua, семь ключей в 11
  локалях, unit-тесты filters/dispatcher, tests/ui/assignment-world.lua,
  adapter.lua, depot-run.ts, спека;
- T16 — src/gui/engine.lua (find_in_window), adapter.lua (debug_find).

Проверки на финальном коде (Factorio 2.1.25 Linux x64): world-набор
assignments PASS `.work/ui-test-engine/run-assignments-0TdERo` (21 проба,
155 проверок), негативный FAIL/1 `run-assignments-TwZcww`; профиль
orbital-v2 PASS `run-d7uI4H` (166 проверок, 29 настоящих кликов),
негативный FAIL/1 `run-JVcAuH`; unit Lua 132/132; `npm run check`,
`check:mod` и `check-lua` (101 файл) зелёные.

Что стенд не видит — закрыть живым прогоном manual test-orbital-manually:
выравнивание числа слота и вид слота в полёте (шаг 21), окно числа после
выбора предмета (шаги 7–8), сам фокус поля имени окна группы (шаг 11),
переход из образа персонажа по имени платформы (шаг 25), «Отдаём» (шаг 35).

Ждут решения владельца (вне очереди задач):

- Пересборка снимков модалки при открытом окне на 300 платформах — десятки
  миллисекунд раз в секунду (отдельно не измерялось; при закрытом окне
  снимки больше не строятся). Заводить ли тикет «деталь только раскрытых
  строк» — по живому прогону (шаг 43).
- Пересечение целей: тикет ol-storage-hygiene (orbital-behavior-fixes, high)
  доводит очистку storage.platforms / storage.cache.hubs / storage.orbit, а
  T6 убирает их владельцев. Предложение: критерий 1 закрыть снятием легаси в
  T6, в ol-storage-hygiene оставить критерий 2 (tags.places, nil-фрейм).
- Подсказка для toolchain (согласовать отдельной задачей): статический
  предохранитель «вызов имени, не объявленного в файле» для Lua перед
  грузовыми прогонами — потерянное определение `read` в dispatcher.lua
  прошло lint и unit-тесты.
- `Unknown key: "shm-orbital-logistics.now"` и `…now-inactive` на
  скриншоте владельца: в текущем коде производителей этих ключей нет
  (удалены 24.11), в логе последней сессии их нет; воспроизводится ли на
  текущей сборке — неизвестно. Если да — прислать скриншот.
- Из прежних записей: значок переноса (настоящий предмет в руке до 60
  тиков) — после живого прогона решить; правило для технических предметов
  чужих модов без `hidden`; README для портала; перенос правок skills
  (gui-lua, lua-editing) в источник ai-prompts.

Следующее по очереди — T6 цели orbital-assignment-logic: снять
легаси-контроллер, направленные склады и оставшийся FactorioTest-набор.

Сообщения коммитов раунда (по одному на тикет, в порядке):

```
docs(orbital): accept the assignment execution by the owner's live run

- record the live run of the owner in the assignment behaviors, confirm the slice threshold of the tick budget and queue the fix round of the live feedback
```

```
chore(orbital): remove the legacy demo command with all its dependencies

- delete the demo scenes, their command, tick step and observers together with the in-game and unit tests that depended on them
- require the test modules only under the debug setting so a release zip loads, and describe the debug setting accordingly in all 11 locales
- drop the demo manual and behavior and record the removal in the entity and the index
```

```
fix(orbital): count only normal-quality items on the assignment board

- read the stock and the cargo in transit of the normal quality, the one the assignments count, for the slot tooltip and the status line
- cover the count with a probe of the native profile holding normal and rare plates on the hub
- state the normal-quality scope of the assignments in the entity and the behavior
```

```
feat(orbital): show the board slot like a vanilla request slot

- put the minimum in the bottom right corner of the slot, drop the blue in-transit number from the icon and keep the count in the tooltip
- outline a slot with cargo on the way and paint a slot red when its stock is short with nothing on the way, only where the assignment may take the item now
- cover the slot state with a unit test and the slot look with the native profile, and update the tooltip, the manual and the docs
```

```
fix(orbital): bring the view to the platform when its name opens the hub

- enter the remote view of the platform's surface for a remote controller too, not only for a character, so the hub opens with its platform in sight
- check a native click on the name from the remote view of a planet in the orbital-v2 profile and record the behavior
```

```
feat(orbital): open the amount window right after a pick in an empty slot

- add the picked item with a zero minimum and open its amount window at once under the point of the press that opened the chooser, with the slot outlined while the window is open
- keep the right click clearing the slot and the left click opening a new value, and skip the window when another assignment holds the item
- check the pick through the production path of the board in the native profile and record the flow in the behavior, the manual and the docs
```

```
feat(orbital): let a transport choose who receives its cargo at To

- add the delivery radio of the transport — the planet, the platforms or either — stored in the assignment, with the former behavior for records without the field
- lock the pad out at To and keep the dispatcher as supplier for platforms only, and drop the transport from the dispatcher for the planet only, with status lines naming the receiver
- cover the rule with unit tests, two probes of the assignment world and a native click in the orbital-v2 profile, and record it in the spec, the behaviors, the manual and the changelog
```

```
fix(orbital): focus the name field of the group window

- look the element up in the open popup window of the player as well as in the modal, so the focus request of the group window finds its name field
- check the lookup from the native profile while the window is open and record the fix in the entity and the manual
```

## 2026-11-28, закрытие сессии — исполнение назначений T0–T5 сделано

Работа T0–T5 застейджена владельцем, коммита ещё нет; живой прогон T4
принят (шаги 30–43 manual test-orbital-manually — всё сошлось), решения —
выше. Сообщения коммитов пяти тикетов — ниже в этом разделе. Непроверенные
вживую шаги прежних раундов (1–3, 7–9, 19, 21, 26, 28; первым — шаг 8)
закрывает тот же manual.
Тикеты T0–T5 делят
файлы: `prototypes/filters.lua` (T1, T3, T5), `prototypes/controller.lua`
(T2, T5), документация сущности и behaviors (все пять) — разделять или
идти одним коммитом, решает владелец. Файлы по тикетам:

- T0 — `poc/shm-orbital-logistics-probe/depot/{static,intake}.lua`, `run.ts`,
  `run.test.ts`, README прототипа, `docs/entities/engine-space-platforms.yml`.
- T1 — `prototypes/filters.lua` (compile, предикаты места, apply, миграция
  pull/lock), `src/gui/modal/shared/detail_model.lua`, локали ×11,
  `tests/unit/filters.test.lua`, `tests/e2e/orbital-v2.spec.lua`.
- T2 — `prototypes/pods.lua`, `prototypes/dispatcher.lua`, проводка в
  `controller.lua`, `tests/unit/dispatcher.test.lua`,
  `tests/ui/assignment-world.lua`, адаптер (`debug_filter_add`).
- T3 — `filters.lua` (own_items, resync), `shared/apply.lua`,
  `shared/detail_views.lua`, локали ×11 (`warning-rejected`,
  `warning-duplicate`), адаптер (`debug_board_set`, `debug_notices`).
- T5 — `prototypes/controller.lua`, `dispatcher.lua`, `filters.lua`
  (hub_of, locate, remove → hook), `src/gui/model.lua`, `src/gui/engine.lua`,
  `src/gui/README.md`, `tests/ui/perf-world.lua`, `tests/ui/depot-run.ts`
  (suite perf), адаптер (`debug_filter_remove`, perf_*),
  `tests/unit/dispatcher_pass.test.lua`, `packages/ui-test-engine/src/profiles.ts`,
  шаг 42–43 manual, behavior orbital-dispatcher-fits-tick-budget.

Канон: устройство и замер — entity orbital-logistics (assignment_scheme,
controller.assignment_slices, testing), правила — specs/orbital-assignment-logic.md,
поведение — behaviors orbital-assignment-planet-exchange,
orbital-assignment-pod-exchange, orbital-one-item-one-assignment,
orbital-dispatcher-fits-tick-budget (все verified: true по стенду; живая
игра принята T4). Очередь: цель orbital-assignment-logic — остались T6–T9.

Проверки на финальном коде (Factorio 2.1.25 Linux x64): `npm run check`
зелёный (typecheck, test, check-secrets, check-docs, validate); unit Lua мода
131/131; `npm run check-lua` — 108 файлов без ошибок. Стенд:
perf PASS `.work/ui-test-engine/run-perf-Kfeb4T`; assignments PASS
`run-assignments-QdFd7v` (19 проб, 141 проверка), негативный FAIL/1
`run-assignments-i3Mg0O`; легаси-склады (набор all) PASS
`run-depot-production-EdPsUG` (690/690), негативный FAIL
`run-depot-production-LA2Vwm`; orbital-v2 PASS `run-YzTJNL` (152 проверки),
негативный FAIL/1 `run-pX6ogM`.

Решено владельцем 2026-11-28: порог порции T5 — в среднем ≤ 2 мс и не более
5 % дороже 4 мс (подтверждён); демо-команда `/shm-orbital-demo` — снята
(T10). Открытые вопросы — в разделе раунда правок выше.

Из прежних записей (2026-11-25, 2026-11-27) осталось в силе:

- Живой прогон владельца по шагам 1–3, 7–9, 19, 21, 26, 28; шаг 26 — окно
  выбора предмета в хабе (behavior orbital-hub-chooser-stays-open, verified:
  false — нативно сцена не воспроизводится).
- Значок переноса: предмет в руке настоящий — до 60 тиков после отпускания
  вне модалки игрок может потратить его действием без событий мода (один
  предмет). После живого прогона решить: оставить, сжечь окно или снять значок.
- Технические предметы чужих модов без `hidden` в выборе — правило не выбрано.
- Мод README (описание для портала) под новые возможности не правился.
- Локальные правки поставляемых skills (gui-lua — «стиль frame не принимает
  spacing», lua-editing — разделение `prototypes/` и `src/gui/`) не перенесены
  в источник ai-prompts: перенести отдельной сессией в его корне или принять
  расхождение (покажет source-sync).
- Стенд не может осмотреть ванильное окно хаба в simulation — устройство
  ванильных групп и окна группы сверяется только живым прогоном.

Снято как выполненное или потерявшее основание: сообщения коммитов прошлых
раундов (работа закоммичена — 200b884); обслуживание ванильных платформ без
назначений (решение владельца 2026-11-28 №4 — только назначения, принято
пробой «vanilla platform not served»); факты движка 2026-11-25 «журналы
утрачены — повторить» (повторены пробами T0, записаны в
engine-space-platforms); замер капсул 50/200/300 платформ — там же.

Сообщения коммитов тикетов (по одному на тикет):

```
test(orbital): probe static sections and capsule intake before the assignment execution

- add the static and intake probes to the depot PoC and cover the runner contract with a Node test
- record the section and slot limits, the planet request with import_from, the lock next to a request, the capsule and rocket race and the pad drop as engine facts
```

```
feat(orbital): compile assignments into static sections enabled by location

- compile an assignment into a planet request per intake planet and a hold lock, written once and switched only by the platform location and the shortage
- keep the hub giving flag off for a hub with assignments and migrate the pull and lock roles of the toggle scheme
- show the assignment state by the new location predicates in all 11 locales
- cover the compilation and the predicates with unit tests and the section editing with the native profile
```

```
feat(orbital): carry the cargo between platforms by dispatcher pods

- index the accepting and giving hubs of an orbit and run a pass every ten ticks with a pod budget and alternating recipients
- send a pod with the exact shortage by real cargo pods, let depots take from transports only, exclude transport circulation and hold the proxy depot cargo for collectors
- add the dispatcher policy unit tests, the assignment world acceptance on an ordinary map and the pod exchange record
```

```
feat(orbital): keep one item in one assignment

- refuse an item held by another assignment of the hub with a red line naming that assignment
- keep the item with the lower assignment number on an external edit of a shared group and return it once released
- cover the rule with unit tests, a probe of the assignment world, a step of the native profile and the behavior record
```

```
perf(orbital): keep the assignment controller and pod dispatcher within the tick budget

- add a perf suite on 300 platforms with profiler lines per handler and cover the dispatcher pass with unit tests on a fake world
- cache the circle portions, the platform hub and location and the donor stock of a pass, re-index a hub at once when its assignments change and build the modal snapshots only while the modal is open
- record the thresholds, the measurement and the new manual steps in the behavior, the entities and the changelog
```
