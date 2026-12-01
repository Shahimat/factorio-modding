# Выпустить новый релиз существующего мода

## Когда использовать

Мод уже есть на портале, нужно выложить новую версию. Для [первой
публикации](publish-new-mod.md) порядок другой.

## Что требуется

- API-ключ с usage `ModPortal: Upload Mods`, для правки страницы мода — ещё и
  `ModPortal: Edit Mods`. У нас это один ключ с тремя usage, см.
  [настройку окружения](setup-dev-environment.md), шаги 6–7. Ключ `FACTORIO_UPLOAD_API_KEY`
  читается из окружения или из `.env.local`/`.env` в корне репозитория.
- Вместо `curl` из этого манула те же два шага умеет FMTK — задачи `Upload` и
  `Details` в панели «Factorio Mod Packages». Команду FMTK `Publish` не
  использовать: она сама делает git commit, тег и push.
- [Локальная проверка](test-mod-locally.md) на той мажорной версии игры, в дорожку
  которой идёт релиз.

## Шаги

> **Перед любым запросом к порталу** — показать владельцу тексты и список
> запросов и получить явное «да» именно на эту публикацию. См.
> [порядок согласования публикации](../../.agents/skills/mod-release/references/publication.md).

1. Подними `version` в `info.json`. Версия мода **не** привязана к версии
   игры: она свободна для семантики изменений самого мода, а дорожка
   задаётся полем `factorio_version` — см. [описание пакета мода](../data/components/mod-package.yml).

2. Добавь секцию в `changelog.txt` сверху. Формат жёсткий, разбор ниже.

3. [Прогони мод локально](test-mod-locally.md) и проверь лог на ошибки
   парсинга.

4. Собери zip `{name}_{version}.zip` по [требованиям портала к архиву](../data/verification-cases/mod-zip-matches-portal-rules.yml).

5. Опубликуй релиз одной командой:

   ```bash
   npm run publish:mod -- <mod-key>
   ```

   Приставку `shm-` можно опустить. Инструмент сам делает остальное:
   находит `dist/<name>_<version>.zip` по `info.json` (нет архива —
   подсказка собрать `npm run pack`), запрашивает `upload_url`, загружает
   архив и ждёт ответ `{"success": true}`, затем публичным API ждёт
   появления новой версии с ожидаемым `factorio_version` (повторы).
   Ключ берёт из окружения или `.env.local`/`.env` в корне; ключ нигде
   не печатается. Ошибки портала выводятся с кодом и текстом;
   git-действий и правок страницы мода в инструменте нет.

## Формат changelog.txt

Правила жёсткие, парсер придирчив, ошибки уходят в лог-файл игры, а не на
экран:

- разделитель секции — **ровно 99 дефисов**;
- следующая строка непустая и начинается с `Version: ` (с пробелом после
  двоеточия);
- необязательная строка даты начинается с `Date: `, формат самой даты
  произвольный;
- категория — **ровно два пробела**, текст, двоеточие в конце строки;
- запись — **ровно четыре пробела**, дефис, пробел;
- продолжение многострочной записи — **ровно шесть пробелов**;
- никаких табов и никаких пробелов в конце строк;
- двух секций с одной версией быть не может, точных дублей записей внутри
  одной категории одной версии — тоже;
- запись обязана идти после строки категории.

Категории, которые игра распознаёт и выносит перед вкладкой «All»:
`Major Features`, `Features`, `Minor Features`, `Graphics`, `Sounds`,
`Optimizations`, `Balancing`, `Combat Balancing`, `Circuit Network`,
`Changes`, `Bugfixes`, `Modding`, `Scripting`, `Gui`, `Control`,
`Translation`, `Debug`, `Ease of use`, `Info`, `Locale`, `Compatibility`.

Шаблон секции:

```
---------------------------------------------------------------------------------------------------
Version: 0.2.0
Date: 2026-10-03
  Features:
    - Новая возможность одной строкой.
  Bugfixes:
    - Починено то-то.
```

## Правка страницы мода

Описание, теги, лицензия, FAQ, homepage — через отдельный эндпоинт, ключом с
usage `ModPortal: Edit Mods`:

```bash
curl -fsS -X POST \
  -H "Authorization: Bearer $FACTORIO_UPLOAD_API_KEY" \
  -F "mod=shm-<mod-key>" \
  -F "summary=<до 500 символов>" \
  -F "description=<markdown>" \
  -F "license=default_mit" \
  -F "tags=logistics" -F "tags=circuit-network" \
  -F "source_url=https://github.com/<owner>/factorio-modding" \
  https://mods.factorio.com/api/v2/mods/edit_details
```

Ограничения: `title` 1–250 символов, `summary` до 500, `homepage` и
`source_url` — схема `http`/`https`, до 256 символов. Флаг `deprecated=true`
скрывает мод из публичных листингов.

Скриншоты — двухшаговой загрузкой:

```bash
curl -fsS -X POST -H "Authorization: Bearer $FACTORIO_UPLOAD_API_KEY" \
  -F "mod=shm-<mod-key>" \
  https://mods.factorio.com/api/v2/mods/images/add
curl -fsS -X POST -F "image=@screenshot.png" "<upload_url>"
```

## Если что-то пошло не так

Ручной резерв для диагностики — те же шаги curl'ом, что делает
`publish:mod` (шаг 5):

1. Запроси `upload_url`:

   ```bash
   curl -fsS -X POST \
     -H "Authorization: Bearer $FACTORIO_UPLOAD_API_KEY" \
     -F "mod=shm-<mod-key>" \
     https://mods.factorio.com/api/v2/mods/releases/init_upload
   ```

2. Загрузи архив:

   ```bash
   curl -fsS -X POST -F "file=@shm-<mod-key>_<version>.zip" "<upload_url>"
   ```

   Успех — `{"success": true}`.

3. Проверь, что релиз появился:

   ```bash
   curl -fsS https://mods.factorio.com/api/mods/shm-<mod-key> \
     | python3 -m json.tool
   ```

   В списке `releases` должна быть новая версия с ожидаемым
   `info_json.factorio_version`.

Ошибки портала:

- `UnknownMod` — мода нет на портале, переходи к [первой публикации](publish-new-mod.md).
- `InvalidModRelease` — некорректные данные релиза в `info.json`. Частые
  причины: версия уже существует на портале, `factorio_version` из трёх
  чисел.
- `InvalidModUpload` — структура zip не та: нужна ровно одна папка верхнего
  уровня с `info.json` в её корне.
- `Forbidden` — ключ без нужного usage: для релиза нужен `Upload Mods`, для
  страницы мода — `Edit Mods`.
- `InternalError` / `Unknown` — повтор с exponential backoff.

## После релиза

Зафиксируй локальный прогон и факт публикации в затронутых
[сценариях проверки](../data/verification-cases/): укажи результат в
`verified_note`, а `verified` и `verified_at` сверь с тем, какие сценарии
действительно прошли.
