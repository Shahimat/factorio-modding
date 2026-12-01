# Выпустить новый релиз существующего мода

## Когда использовать

Мод уже есть на портале, нужно выложить новую версию. Для [первой
публикации](publish-new-mod.md) порядок другой.

## Что требуется

- API-ключ с usage `ModPortal: Upload Mods`, для правки страницы мода — ещё и
  `ModPortal: Edit Mods`. У нас это один ключ с тремя usage, см.
  [настройку окружения](setup-dev-environment.md), шаги 6–7. Порядок чтения
  `FACTORIO_UPLOAD_API_KEY` — в [правилах работы с ключом](../../.agents/skills/mod-release/references/secrets.md).
- Вместо `curl` из этого руководства те же два шага умеет FMTK — задачи `Upload` и
  `Details` в панели «Factorio Mod Packages». Команду FMTK `Publish` не
  использовать: она сама делает git commit, тег и push.
- [Локальная проверка](test-mod-locally.md) на той мажорной версии игры, в дорожку
  которой идёт релиз.

## Шаги

> Перед запросами к порталу по этой процедуре покажи владельцу ZIP, тексты
> и список запросов и получи явное «да» по [порядку согласования](../../.agents/skills/mod-release/references/publication.md).

1. Подними `version` в `info.json`. Версия мода отражает его изменения,
   `factorio_version` — [дорожку игры](../../.agents/skills/mod-development/references/package-identity.md).
   Из корня репозитория задай `MOD` по полному `name` пакета, в том числе у форка:

   ```bash
   MOD='<name>'
   VERSION=$(node -p 'require("./mods/" + process.argv[1] + "/info.json").version' "$MOD")
   ARCHIVE="dist/${MOD}_${VERSION}.zip"
   ```

2. Добавь секцию в `changelog.txt` сверху. Формат жёсткий, разбор ниже.

3. [Прогони мод локально](test-mod-locally.md) и проверь лог на ошибки
   парсинга.

4. Собери ZIP: `npm run pack -- "$MOD"`. Проверь `$ARCHIVE` по
   [критериям упаковки](../data/verification-cases/mod-zip-matches-portal-rules.yml).

5. Опубликуй релиз одной командой:

   ```bash
   npm run publish:mod -- "$MOD"
   ```

   [Клиент](../../tools/publish.ts) находит ZIP по `info.json`, вызывает
   `init_upload`, загружает архив и после `{"success":true}` проверяет версию
   мода и дорожку через короткий Browse API. Ожидаемо: сообщение о подтверждении.
   Затем сверь SHA-1 и запиши выпуск, как описано [ниже](#после-релиза).
   Если архив принят, но версия не подтверждена, переходи к сверке через `/full`.

## Формат changelog.txt

Вставь секцию сверху и подставь версию мода. Формат игры —
`external.changelog_format_spec` в [реквизитах проекта](../project.yml);
категории, известные валидатору, — `CHANGELOG_KNOWN_CATEGORIES` в
[tools/lib/conventions.ts](../../tools/lib/conventions.ts). Проверь
`npm run validate -- "$MOD"` и [вкладку changelog в игре](test-mod-locally.md):
ошибки парсера игры видны в логе.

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

Для правки страницы отдельно согласуй точные значения и передавай только
эти поля. Параметры, ограничения текста, категории и прочие значения —
в [справке Wube по Details API](https://mods.factorio.com/creators/mod-details-api).
Пример для согласованного `SUMMARY` и README, ключ с usage `ModPortal: Edit Mods`:

```bash
curl -fsS -X POST \
  -H "Authorization: Bearer $FACTORIO_UPLOAD_API_KEY" \
  -F "mod=$MOD" \
  --form-string "summary=$SUMMARY" \
  -F "description=<mods/$MOD/README.md" \
  https://mods.factorio.com/api/v2/mods/edit_details
```

Для смены лицензии передай `--form-string "license=$MOD_LICENSE"`;
значение возьми по [правилам лицензирования](../../.agents/skills/mod-release/references/licensing.md).
При смене тегов повтори поле `tags` для каждого тега. Проверь изменённые
поля на публичной странице и в `/full`, учитывая задержку кэша.

Скриншоты — двухшаговой загрузкой:

```bash
UPLOAD_URL=$(curl -fsS -X POST -H "Authorization: Bearer $FACTORIO_UPLOAD_API_KEY" \
  -F "mod=$MOD" https://mods.factorio.com/api/v2/mods/images/add \
  | python3 -c 'import json, sys; print(json.load(sys.stdin)["upload_url"])')
curl -fsS -X POST -F "image=@screenshot.png" "$UPLOAD_URL"
```

## Если что-то пошло не так

Если портал уже принял ZIP или соединение оборвалось во время отправки,
сначала [проверь `/full`](#после-релиза). Сообщение клиента «не удалось
подтвердить релиз» относится к чтению: `verifyRelease` исчерпал повторы,
а не получил отказ в загрузке. Если версия ещё не видна, выжди и повтори GET.
Ручной вариант вместо автоматической загрузки (шаг 5):

1. Запроси `upload_url`:

   ```bash
   UPLOAD_URL=$(curl -fsS -X POST \
     -H "Authorization: Bearer $FACTORIO_UPLOAD_API_KEY" \
     -F "mod=$MOD" https://mods.factorio.com/api/v2/mods/releases/init_upload \
     | python3 -c 'import json, sys; print(json.load(sys.stdin)["upload_url"])')
   ```

2. Загрузи архив:

   ```bash
   curl -fsS -X POST -F "file=@$ARCHIVE" "$UPLOAD_URL"
   ```

   Успех — `{"success": true}`.

3. Перейди к [проверке и записи выпуска](#после-релиза).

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

1. Открой профиль `external.mod_portal_profile` из [реквизитов проекта](../project.yml)
   и сверь страницу мода. Сопоставь `version`, `info_json.factorio_version`
   и `sha1` в списке `releases` с манифестом и локальным архивом:

   ```bash
   curl -fsS "https://mods.factorio.com/api/mods/$MOD/full"
   shasum -a 1 "$ARCHIVE"
   ```

   В Linux также подойдёт `sha1sum`. Расхождение с локальным ZIP требует
   разбора до отметки о подтверждении.
2. Найди запись в [журнале публикаций](../data/portal-publications/index.yaml)
   по `id` компонента. Добавь в `releases` отсутствующую `version`, день публикации
   по журналу проекта (`date`) и краткий `note`. На границе суток `released_at`
   в UTC может отличаться на день. Если версия уже записана, проверь ту же строку,
   не дублируя её. Актуализируй `checked_at` датой сверки и проверь `source`
   (URL `/full` этого мода). Для существующей записи индекс менять не требуется.
   Если подтверждённый мод раньше не был внесён в журнал, заведи запись и строку
   индекса по [шагу 9 первой публикации](publish-new-mod.md).
3. Зафиксируй результаты проверки протокола и локального прогона в затронутых
   [кейсах](../data/verification-cases/index.yaml); `verified: true` и `verified_at`
   выставляй только при подтверждении всех сценариев кейса. Запусти `npm run check-docs`:
   запись журнала и связи должны пройти проверку.
