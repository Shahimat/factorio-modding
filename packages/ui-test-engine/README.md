# UI test engine

Движок проверяет GUI нативным вводом в `LuaSimulation`. В отдельных профилях
работают счётчик, примеры gui-engine и модалка Orbital Logistics. Обмен грузом,
бюджет тика и сохранность назначений Orbital проверяются [на обычной карте](#обычная-карта-orbital).

Из корня репозитория, с установленными npm-зависимостями и графической Factorio:

```sh
npm run test:ui:poc
npm run test:ui:poc -- --negative
npm run test:gui:e2e
npm run test:gui:e2e -- --negative
npm run test:ui:orbital
npm run test:ui:orbital -- --negative
npm run test:ui:orbital-v2
npm run test:ui:orbital-v2 -- --negative
```

Обычный запуск должен вернуть `PASS` и код `0`; `--negative` намеренно отключает
целевую кнопку и должен вернуть `FAIL` и код `1`. Каждый запуск закрывает своё окно игры
после сохранения снимков. Каталог с `report.json`, PNG и логом печатается в выводе.
Для нетиповой установки используется `FACTORIO_BIN`; аргументы —
`npm run test:ui:poc -- --help`.

Orbital требует установленного Space Age. Профиль `orbital` открывает обзор,
разворачивает и сворачивает карточку платформы, проверяет пипетку на настоящем
курсоре игрока. Из workspace профиль `orbital` запускает `npm run test:ui -w shm-orbital-logistics`.
Для правок в карточке есть отдельный `orbital-v2`. Dev-only адаптер подготавливает
штатную стартовую кнопку; обработчики ввода не вызываются напрямую.

Нативные профили заданы в [`src/profiles.ts`](src/profiles.ts). Каждый получает
свой `write-data`, конфиг и каталог модов; личные сохранения и учётные данные
не используются. Counter и gui-engine снимаются в отдельных процессах baseline и
main, Orbital — [в одном процессе по готовности сцены](#orbital-завершение-по-готовности).
Для Orbital сверяются отрисованный заголовок,
состояние и изменение содержимого окна. Это не сравнение всего экрана: текст
тултипов, обычное создание игрока и загрузка произвольного сохранения так не проверяются.
В симуляции модовый `on_tick` сам не вызывается: вызов через тестовый адаптер
не доказывает, что в обычной игре зарегистрирован нужный обработчик.
Профили `gui-engine` и `orbital-v2` приняты на GUI scale 1. У `orbital-v2`
часть действий, в частности вставка пипеткой, всё ещё подаётся через адаптер;
граница между нативным вводом и подменой — в [кейсе редактирования назначений](../../.oc/data/verification-cases/orbital-v2-detail-edits.yml).

## Обычная карта Orbital

[`depot-run.ts`](../../mods/shm-orbital-logistics/tests/ui/depot-run.ts) запускает
наборы с рабочим модом:

```sh
node mods/shm-orbital-logistics/tests/ui/depot-run.ts --suite assignments
node mods/shm-orbital-logistics/tests/ui/depot-run.ts --suite assignments --negative
node mods/shm-orbital-logistics/tests/ui/depot-run.ts --suite perf
npm run test:ui:orbital-save-load
npm run test:ui:orbital-save-load -- --negative
```

`assignments` сверяет [обмен с планетой](../../.oc/data/verification-cases/orbital-assignment-planet-exchange.yml)
и [доставку капсулами между платформами](../../.oc/data/verification-cases/orbital-assignment-pod-exchange.yml)
по физическому балансу груза. Отрицательный контроль опустошает поставщиков до первого прохода;
при тех же ожиданиях результат должен быть `FAIL`, код `1`. Другую орбиту
сценарий моделирует сменой мест назначения: сам перелёт он не проверяет.
[`perf`](../../.oc/data/verification-cases/orbital-dispatcher-fits-tick-budget.yml)
измеряет профилировщиком обработчики мода на 300 платформах в насыщенном и
холостом режимах; у замера нет отрицательного контроля. В обоих наборах от PNG
требуется только успешное декодирование — оценка вида GUI остаётся за нативными
профилями. `--self-test` проверяет сам запускатор без игры.

[`save-load`](../../.oc/data/verification-cases/orbital-assignment-save-load.yml) настраивает
назначения в редакторе одиночной игры, записывает ручной сейв через меню игры и отдельно
автосейв через `game.auto_save`. Каждый ZIP читает новый `--test-save` с тем же набором модов.
Нужны Linux, графическая Factorio со Space Age, `xdotool`, ImageMagick (`import`) и `Xvfb`
либо `Xwayland` в сеансе Wayland. Стенд сам создаёт отдельный дисплей. В каталоге прогона
остаются `report.json`, два ZIP в `saves/` и журналы `manual-{write,load}.log`,
`autosave-{write,load}.log`.
В `--negative` перед записью меняется «Куда» одного назначения; обе загрузки должны дать `FAIL`.
Отказавшую загрузку игра завершает сама после `Error while running event`: проверка читателя
называет класс `mod-handler`, эту строку и текст ошибки фикстуры.

Ручная запись идёт по [проверяемым шагам xdotool](src/x-steps.ts): окно получает фокус,
Escape открывает меню игры, клик по «Save game» открывает диалог, в поле «Save as» вводится
имя, Return закрывает диалог. После каждого шага стенд ждёт эффекта до 5 с: кадр окна
(`import -window`) для меню, диалога и поля, ответ `xdotool getwindowfocus` для фокуса.
Промах даёт `FAIL` с именем шага — например `manual: xdotool step "open-save-dialog"` — и,
если кадр снят, сохраняет его как `manual-write-step-<шаг>.png` в каталоге прогона; следующие
шаги не выполняются. Отказ самого инструмента — xdotool не ответил, кадр не получен — тоже
называется шагом и текстом ошибки. Опорные точки кадра сняты с меню и диалога Factorio
2.1 и верны для 1280×720, GUI scale 1 и английской локали. Отсутствующий `import` набор
сообщает до запуска игры. Причина прежних промахов unknown: в двух сохранённых прогонах
журнал между `ready` и watchdog пуст; теперь промах назван шагом и виден на кадре.

## Быстрый отказ и причина сбоя

Каждый запускатель — профиль движка, обе парные фазы и наборы Orbital на обычной карте —
следит за журналом игры и не ждёт дедлайна, когда исход уже ясен:

| Остановка | Когда | Что названо в причине |
| --- | --- | --- |
| `fatal-line` | в журнале появилась аварийная строка; журнал читается ещё 2 с, затем процесс получает сигнал | класс и строки — проверка `fatal journal line [<класс>]`; хвост журнала — `process completed` |
| `no-events` | за `--no-event-timeout` (по умолчанию 90 с) не пришло ни одного события протокола | хвост журнала: игра не дошла до сценария |
| `stalled` | после первого события протокол молчит дольше `--stall-timeout` (по умолчанию 60 с) | последний шаг, последнее событие и сколько длится тишина |
| `timeout` | истёк `--timeout` | последний шаг, последнее событие, хвост журнала |

Классы аварийных строк — [`src/fatal-lines.ts`](src/fatal-lines.ts):

- `game-crash` — игра упала: `Factorio crashed`, `Error CrashHandler.cpp`,
  `SDL couldn't be initialized`, `Failed to create shader`. Стек и строка подсистемы —
  в `process.log` после заголовка. SDL означает отсутствие видеоустройства — проверь
  `DISPLAY` или `WAYLAND_DISPLAY`; шейдер — GPU или драйвер.
- `mod-load` — мод не загрузился: `Error ModManager.cpp`, `Mods failed to load`,
  `Failed to load mods`, `errored when running a required file`. Текст ошибки Lua —
  соседние строки `process.log`.
- `mod-handler` — обработчик мода поднял ошибку: строка guard-лога вида `OL-GUI-ERROR`
  (`<ПРЕФИКС>-<ВИД>-ERROR`), `Error while running event`,
  `caused a non-recoverable error`, `SIM-TICK consumer … failed:`. В симуляции такая
  ошибка иначе [гибнет молча](../../.oc/data/engine-facts/engine-ui-simulations.yml).

Строки `Error` здорового журнала (Steam API, player data, достижения) классами не считаются.
Аварийная строка после `complete` тоже даёт `FAIL`.

Строки протокола в консоли несут время от старта процесса и шаг:
`[+62.1s] native: located step=expand (640, 393) (tick 580)`; у парного прогона вместо
`native` стоит роль фазы. При любой аварийной остановке проверка `process completed` —
в консоли и в `report.json` — содержит исход (`<причина>; code=…; signal=…`), elapsed,
число событий протокола, время первого и последнего, последний шаг (`located` или `input`),
последнее событие с тиком, аварийные строки с классом и последние 30 строк журнала,
где аварийные отмечены `← <класс>`. Структурированная копия лежит в поле `diagnosis`
отчёта, у парного — в `phases[]`; полный журнал остаётся в `process.log`.

Порог отсутствия событий ограничивает только время до первого события протокола:
здоровый старт занимает 8–45 с. После первого события работает порог бездействия: в
сохранённых здоровых прогонах самая длинная тишина — 21,6 с (набор assignments, 19,9 с у
perf), у `orbital-v2` — около 12,5 с, у `orbital` — до 8,6 с на самой медленной из
наблюдавшихся симуляций (около 5 с при обычной скорости); на самой медленной симуляции,
которую ещё принимают дедлайны Orbital, — до 15 с. Порог 60 с держит запас не меньше чем
в 2,8 раза; на медленной машине его поднимают параметром, например
`npm run test:ui:orbital-v2 -- --stall-timeout 120`. Значение не меньше `--timeout`
ничего не добавляет.

Парный прогон запускает основную фазу только после завершившейся по протоколу baseline:
после `timeout`, `fatal-line`, `no-events`, прерывания или иной аварийной остановки
вторая фаза не тратит ещё один дедлайн.

## Lua E2E API

Новый spec-backend используется в
[`packages/gui-engine/tests/e2e/gui-engine.spec.lua`](../gui-engine/tests/e2e/gui-engine.spec.lua)
и в самотесте движка
[`packages/ui-test-engine/tests/e2e/counter.spec.lua`](tests/e2e/counter.spec.lua).
Оба нативных профиля Orbital используют внутренний scenario-backend;
их перенос на spec API входит в [цель ui-test-engine](../../.oc/goals/goal--ui-test-engine.yaml).

```lua
local suite = require("spec").new({name = "my-profile"})
local describe, test, expect = suite.describe, suite.test, suite.expect

describe("Counter", function()
  test("увеличивается после настоящего клика", function(page)
    page:getByRole("button", {name = "Increment"}):click()
    expect(page:getByTestId("counter-value")):toHaveText("1")
    expect(page:getByTestId("counter-value")):toBeVisible()
  end)
end)

return suite
```

`it` и `test` — синонимы. Доступны `describe`, `beforeEach`, `afterEach` —
как поля suite и как `test.describe`, `test.beforeEach`, `test.afterEach`.
Вложенные hooks исполняются в порядке outer→inner / inner→outer.
Провал теста не прерывает cleanup и следующие тесты. Пустой тест — FAIL.

### Важная семантика исполнения

В Factorio нет coroutine. Тело теста вызывается **один раз** и описывает
последовательность команд; это не блокирующий синхронный Lua и не replay.
`page:*` и внешние `expect` добавляют команды в план. Промежуточные чтения
и изменения после клика выполняются через `page:evaluate`:

```lua
page:getByRole("button", {name = "Increment"}):click()
local value = page:evaluate(function()
  -- Здесь действие уже доставлено. Здесь же допустимы обычные expect.
  return remote.call("my-test-fixture", "count")
end)
expect(value):toBe(1)
```

Результат `evaluate` — отложенное значение для `expect`, не обычная таблица
для немедленного чтения полей. Ветвления по текущему GUI выполняй внутри
`evaluate`; обычный код между командами не получает автоматического ожидания.
Callbacks `expect.poll` должны только читать: они могут повторяться.
Hooks также описывают команды, setup/teardown размещается в `evaluate`.

### Locators и assertions

`page:getByRole(role, {name=caption})`, `page:getByText(exact_caption)` и
`page:getByTestId(element_name)` возвращают ленивые locators. Test ID — имя
`LuaGuiElement`, не DOM-атрибут. Для контейнера доступны дочерние
`getByRole/getByText`, `first()` и `nth(index)` с нумерацией **от нуля**.
Совпало больше одного элемента — strict-locator FAIL, не случайный первый.

`locator:click()` ждёт видимую включённую цель, отправляет один native click
и требует настоящий `on_gui_click` точного элемента/игрока. Обработчики
мода и `script.raise_event` не вызываются. Probe очищается и после ошибки.

Locators поддерживают `toBeVisible`, `toBeHidden`, `toBeEnabled`,
`toBeDisabled`, `toHaveText`, `toHaveValue`, `toHaveCount`.
Значения — `toBe`, `toEqual`, `toMatchObject`, `toContain`, `toThrow`,
`toBeTruthy/toBeFalsy`, `toBeGreaterThan/toBeLessThan`.
Отрицание: `expect(value).not_:toBe(...)` — слово `not` зарезервировано Lua.

`expect.poll(fn, {timeout=milliseconds, message="..."})` повторяет только
чтение до успеха или дедлайна. `page:waitForFunction(fn, {timeout=...})`
ждёт true; `page:waitForTimeout(milliseconds)` нужен лишь для явной проверки
периода отсутствия событий. Публичные timeout — миллисекунды моделируемого
игрового времени, не обещание wall-clock; канон defaults — `runtime/shared/constants.lua`.

### PNG и отчёт

`page:screenshot({name="before"})` / `name="after"` — **один терминальный
снимок на процесс**, не произвольный screenshot посреди теста. Screenshot должен
быть последней командой последнего теста; последующие команды или hooks дают FAIL.
Роль должна совпадать с фазой, заданной профилем.

Node сначала запускает чистую baseline-фазу, затем отдельную основную.
В gui-engine [`baseline.spec.lua`](../gui-engine/tests/e2e/baseline.spec.lua)
проверяет начальный GUI и запрашивает `before`; основные тесты находятся
в `gui-engine.spec.lua`. Финальный `afterEach` запрашивает `after` даже при FAIL
и не удаляет сцену: cleanup обеспечивает закрытие изолированного процесса.
Проверяемое состояние должно сохраняться до снимка; раннер не замораживает игру
и обработчики событий.

INNER пишет `capture-request` в лог. Node передаёт запрос OUTER host через
localhost UDP; host делает настоящий PNG и ждёт screenshot writer.
Только после `capture` и итогового native `result` Node разрешает `complete`.
Обратного ACK/resume к INNER нет; после запроса сценарий не продолжает GUI-действия.
Это не синхронизация двух часов и не угадывание задержки. После аварийной остановки
baseline (аварийная строка, отсутствие событий, таймаут, прерывание) основная фаза не
запускается, неудачный отчёт и доступные артефакты сохраняются.

Парный `report.json` имеет schema 2: `tests` содержит имя, `passed`, `checks`,
ошибку и длительность основных тестов; `phases` — события, проверки и результат
процесса каждой фазы. Baseline не увеличивает число основных тестов.
Manifest, пары `test-start/test-end` и принадлежность native input активному тесту
проверяются независимо. Пропущенный снимок, неполный trace или PNG-oracle дают FAIL.
PNG — артефакты конкретного запуска, не сохранённые в репозитории golden snapshots.

### Orbital: завершение по готовности

Профили `orbital` и `orbital-v2` идут на scenario-backend: один процесс, одна симуляция,
два снимка. Снимки назначает не таймер хоста, а сама сцена.

- INNER печатает `capture-request before` в возрасте симуляции `scenario.capture.before` —
  внутри тихого окна между шагами (`orbital`: 465, между `q-release` и `collapse`;
  `orbital-v2`: 340, между `checkpoint` и `select-depot`), — и `capture-request after`
  сразу после `result`.
- Node передаёт запрос OUTER через тот же UDP-мост, что у spec-профилей (игра получает
  `--enable-lua-udp`); OUTER делает снимок и печатает `capture <роль>`. После второго
  снимка и `result` Node командует `complete`.

Снимок `after` и `complete` идут через несколько тиков хоста после `result`: в игре
2026-12-11 — 0,3 с от запроса до снимка и от `result` до `complete`. По сохранённым
журналам здоровый `orbital` занимает 37–54 с вместо 70, `orbital-v2` — 100–239 с вместо
285 (в игре — 39 с и 102 с); у самого медленного сохранённого здорового `orbital-v2`
(`result` на 238,6 с) запас до `--timeout 300` около 61 с вместо 15. Снимок `after`
фиксирует состояние на `result`, а не
долго устоявшееся; оконный оракул сравнивает его с `before` того же прогона.

Таймеры хоста остались только запасными дедлайнами — `scenario.deadline` в тиках хоста от
старта сценария: `before` — снимок сохранён (`orbital` 2200, `orbital-v2` 1800), `complete` —
прогон завершён (3200 и 15 900). Нарушенный дедлайн даёт событие `error` источника `host` и
FAIL с текстом «the simulation is behind schedule», а не снимок посреди сцены. Дедлайны
рассчитаны на симуляцию не медленнее 0,22–0,25 тика на тик хоста; сохранённые PASS-прогоны
шли при 0,29–1,0. `npm run test:ui -w shm-orbital-logistics` идёт с тем же `--timeout 180`,
что и корневой `test:ui:orbital`.

Движок отвергает сценарий, где `capture.before` попадает раньше контрольной точки или
позже `result`, а также дедлайн `before` без снимка. Перенос Orbital на spec API —
[следующая работа](../../.oc/goals/goal--ui-test-engine.yaml).

### Очистка артефактов

После завершения CLI удаляет временные копии модов, кеши и прочий известный
runtime. До истечения срока хранения для каждого профиля и GUI scale остаются
последний PASS и три последних FAIL. После этого срока квоты не защищают прогон.
Ссылка на идентификатор прогона в документации сохраняет его отчёт, логи и PNG
в любом возрасте, но не временные копии модов и кеши.
Активные запуски с `.active.json`, каталоги без валидного финального отчёта
и неизвестные типы каталогов автоматически не удаляются.
Неизвестные файлы защищают весь каталог от удаления; старые завершённые пробы
без стабильного имени профиля до истечения срока теряют только известный runtime.

`npm run clean:ui -- --dry-run` показывает план без удаления,
`npm run clean:ui` применяет ту же политику к старым запускам. Срок для этого
запуска переопределяется параметром `--ttl-days`.
Правила отбора и очистки — в [`src/artifacts.ts`](src/artifacts.ts).
Ссылки на пруфы ищутся в `.oc/` и других документах репозитория;
полный список источников задаёт [`src/artifact-policy.ts`](src/artifact-policy.ts).
Очистки выполняются последовательно; завершённые каталоги не переиспользуются.
Осиротевший active marker автоматически не снимается.

Unit-тесты общего Lua API входят в `npm test` через `tests/unit/lua-spec.test.ts`.
Их исполняет [общий Lua-раннер](../../tools/lib/lua-tests.ts): приоритет у `LUA_BIN`,
затем у `lua5.2` из PATH, затем у системного `lua`.

- [Паспорт движка и связанные проверки](../../.oc/data/components/ui-test-engine.yml)
- [Положительный и отрицательный контроли счётчика](../../.oc/data/verification-cases/ui-test-engine-native-poc.yml)
- [Быстрый отказ с названной причиной](../../.oc/data/verification-cases/ui-test-engine-fail-fast.yml)
- [Orbital завершается по готовности сцены](../../.oc/data/verification-cases/ui-test-engine-ready-complete.yml)
- [Шаги xdotool набора save-load подтверждены эффектом](../../.oc/data/verification-cases/ui-engine-save-load-steps.yml)
- [Подтверждённые особенности API](../../.oc/data/engine-facts/engine-ui-simulations.yml)
- [Следующая работа](../../.oc/goals/goal--ui-test-engine.yaml)
