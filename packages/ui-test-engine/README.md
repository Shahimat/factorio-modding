# UI test engine

Каркас нативных UI-тестов Factorio: counter fixture и реальный Orbital Logistics.
`LuaSimulation` доставляет настоящие клики; проверяются состояние и PNG.
MCP и управление рабочим столом не используются.

Из корня репозитория, с установленными npm-зависимостями и графической Factorio:

```sh
npm run test:ui:poc
npm run test:ui:poc -- --negative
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

Orbital требует установленного Space Age. Сценарий открывает обзор, разворачивает
и сворачивает карточку платформы. Аналогичная команда из workspace:
`npm run test:ui -w shm-orbital-logistics`. Dev-only адаптер подготавливает штатную
стартовую кнопку; обработчики ввода не вызываются напрямую.

Это **не готовый универсальный framework**: профили заданы кодом.
Counter и gui-engine снимаются двумя изолированными процессами без таймеров capture;
у Orbital-профилей пока сохраняется прежнее расписание. Counter проверяется по цветам; Orbital — по
отрисованному production-заголовку, состоянию и изменению содержимого окна.
Старая относительная панель и остальные GUI-сценарии мода этим не покрыты.

## Lua E2E API

Новый spec-backend используется в
[`packages/gui-engine/tests/e2e/gui-engine.spec.lua`](../gui-engine/tests/e2e/gui-engine.spec.lua)
и в самотесте движка
[`packages/ui-test-engine/tests/e2e/counter.spec.lua`](tests/e2e/counter.spec.lua).
Оставшийся Orbital-профиль пока использует внутренний scenario-backend;
его перенос на spec API — часть цели ui-test-engine и выполняется отдельно.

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
проверяет начальный GUI и запрашивает `before`; восемь основных тестов находятся
в `gui-engine.spec.lua`. Финальный `afterEach` запрашивает `after` даже при FAIL
и не удаляет сцену: cleanup обеспечивает закрытие изолированного процесса.
Проверяемое состояние должно сохраняться до снимка; раннер не замораживает игру
и обработчики событий.

INNER пишет `capture-request` в лог. Node передаёт запрос OUTER host через
localhost UDP; host делает настоящий PNG и ждёт screenshot writer.
Только после `capture` и итогового native `result` Node разрешает `complete`.
Обратного ACK/resume к INNER нет; после запроса сценарий не продолжает GUI-действия.
Это не синхронизация двух часов и не угадывание задержки. При прерывании baseline
основной процесс не запускается, неудачный отчёт и доступные артефакты сохраняются.

Парный `report.json` имеет schema 2: `tests` содержит имя, `passed`, `checks`,
ошибку и длительность основных тестов; `phases` — события, проверки и результат
процесса каждой фазы. Baseline не увеличивает число основных тестов.
Manifest, пары `test-start/test-end` и принадлежность native input активному тесту
проверяются независимо. Пропущенный снимок, неполный trace или PNG-oracle дают FAIL.
PNG — артефакты конкретного запуска, не сохранённые в репозитории golden snapshots.

### Очистка артефактов

После завершения CLI удаляет временные копии модов, кеши и прочий известный
runtime. Для каждого профиля/GUI scale остаются последний PASS и три последних
FAIL; дополнительно сохраняются отчёты, логи и PNG пруфов из документации.
Активные запуски с `.active.json`, каталоги без валидного финального отчёта
и неизвестные типы каталогов автоматически не удаляются.
Неизвестные файлы защищают весь каталог от удаления; старые завершённые пробы
без стабильного имени профиля сохраняют evidence и теряют только известный runtime.

`npm run clean:ui -- --dry-run` показывает план без удаления,
`npm run clean:ui` применяет ту же политику к старым запускам.
Правила отбора и очистки — в [`src/artifacts.ts`](src/artifacts.ts).
Ссылки на пруфы ищутся в `.oc/` и других документах репозитория;
полный список источников задаёт [`src/artifact-policy.ts`](src/artifact-policy.ts).
Очистки выполняются последовательно; завершённые каталоги не переиспользуются.
Осиротевший active marker автоматически не снимается.

Unit общего Lua API входит в `npm test` через `tests/unit/lua-spec.test.ts`;
код проверяется настоящим Lua 5.2, не имитацией на TypeScript.

- [Устройство, артефакты и ограничения](../../.oc/data/components/ui-test-engine.yml)
- [Проверяемое поведение](../../.oc/data/verification-cases/ui-test-engine-native-poc.yml)
- [Подтверждённые особенности API](../../.oc/data/engine-facts/engine-ui-simulations.yml)
- [Следующая работа](../../.oc/goals/goal--ui-test-engine.yaml)
