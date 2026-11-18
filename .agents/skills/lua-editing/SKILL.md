---
name: lua-editing
description: Создание и редактирование Lua-файлов модов Factorio.
---

# lua-editing

Константы — `UPPER_SNAKE_CASE`, строго в начале файла.

Пояснения и ответы — кратко.

## Структура

`shared/constants.lua` — общие (переиспользуемые) константы проекта — строго здесь.

`locale/` (optional) — переводы i18n, строго здесь.

`graphics/` (optional) — медиафайлы, кроме звуков и корневого `thumbnail.png`.

`sounds/` (optional) — звуки.

`tests/` (optional) — тесты мода.

Optional — каталог можно не создавать, если соответствующих файлов нет.
