---
name: lua-editing
description: Создание и редактирование Lua-файлов модов Factorio.
---

# lua-editing

Константы — `UPPER_SNAKE_CASE`, строго в начале файла. Константа, хранящая
имя, содержит только имя — без точек, префиксов и прочих не-именных добавок.

Комментарии, описания в `describe`/`it`/`test` и сообщения `expect` — на английском.

Компоненты GUI — файлы `*_gui.lua`: правила в skill `gui-lua`.

Файлы `control.lua`, `data.lua`, `settings.lua` — декларативны: только
регистрации событий и интерфейсов, обращённые к модулям-обработчикам;
внутренней логики в них нет.

Пояснения и ответы — кратко.

## Структура

`shared/constants.lua` — общие (переиспользуемые) константы проекта — строго здесь.

`locale/` (optional) — переводы i18n, строго здесь.

`graphics/` (optional) — медиафайлы, кроме звуков и корневого `thumbnail.png`.

`sounds/` (optional) — звуки.

`tests/` (optional) — тесты мода.

Optional — каталог можно не создавать, если соответствующих файлов нет.

## Тесты

Unit — `tests/unit/<module>.test.lua`: глобальные `describe`/`it` харнесса и
`assert_eq`/`assert_true`/`assert_false`/`assert_nil`; `assert_error(body, fragment)`
сверяет устойчивый фрагмент сообщения, не полный текст. Тестируется чистая
логика без `game`/`script`/`storage`/`defines` — остальное закрывает игровой E2E:
`tests/e2e/*.spec.lua` на `describe`/`it`/`test`/`expect` движка ui-test-engine.
