# Опубликовать новый мод на портале

## Когда использовать

Первая публикация мода, которого на портале ещё нет. Для новых версий уже
опубликованного мода — [выпуск нового релиза](release-mod.md).

Шаг необратим в части имени: `name` из `info.json` становится постоянным
идентификатором мода на портале, его используют другие моды в `dependencies`.
Переименования нет.

## Что требуется

- Аккаунт factorio.com с купленной игрой (портал доступен только покупателям).
- API-ключ с usage `ModPortal: Publish Mods`, см. [настройку окружения](setup-dev-environment.md),
  шаги 6–7. FMTK этот шаг не покрывает: он умеет Upload и Details, но не
  `init_publish`. Поэтому первая публикация — либо веб-интерфейсом портала,
  либо `curl` по этому руководству.
- Мод, прошедший [локальную проверку](test-mod-locally.md).

## Шаги

> Перед запросами к порталу по этой процедуре покажи владельцу ZIP, тексты
> и список запросов и получи явное «да» по [порядку согласования](../../.agents/skills/mod-release/references/publication.md).

1. В корне репозитория укажи точное `name` из `info.json`, включая регистр
   и суффикс форка. Проверь [имя и дорожку](../../.agents/skills/mod-development/references/package-identity.md)
   пакета:

   ```bash
   MOD='<name>'
   VERSION=$(node -p 'require("./mods/" + process.argv[1] + "/info.json").version' "$MOD")
   ARCHIVE="dist/${MOD}_${VERSION}.zip"
   npm run validate -- "$MOD"
   ```

   Ожидаемо: валидатор не сообщает ошибок.

2. Собери ZIP: `npm run pack -- "$MOD"`. Просмотри `unzip -l "$ARCHIVE"`
   по [критериям упаковки](../data/verification-cases/mod-zip-matches-portal-rules.yml):
   ожидается одна верхняя папка с `info.json`, без файлов разработки.

3. Проверь, что в собранном пакете есть нужная `thumbnail.png` для портала
   и мод-менеджера. Размер проверяет [`validate`](../../tools/lib/validate-mod.ts).

4. Проверь [`changelog.txt` на формат](release-mod.md#формат-changelogtxt). Портал формат не
   проверяет и покажет файл как обычный текст, а вот игра на кривом формате
   напишет ошибку в лог.

5. Проверь английский `LICENSE` в ZIP и права на включённые материалы.
   Получи `MOD_LICENSE` — значение `license.mod_portal_enum` из
   [реквизитов проекта](../project.yml):

   ```bash
   MOD_LICENSE=$(node --input-type=module -e '
     import { readFileSync } from "node:fs";
     import { parse } from "yaml";
     console.log(parse(readFileSync(".oc/project.yml", "utf8")).license.mod_portal_enum);')
   echo "$MOD_LICENSE"
   ```

   Ожидаемо: то же значение, что и `license.mod_portal_enum` в `.oc/project.yml`.
   Подготовь `CATEGORY` из [справки Publish API](https://mods.factorio.com/creators/mod-publish-api)
   и `SOURCE_URL` публичного репозитория. Покажи владельцу эти поля и
   описание из `mods/$MOD/README.md` вместе с артефактом.

6. После согласования проверь доступность имени:

   ```bash
   curl -sS -o /dev/null -w "%{http_code}\n" "https://mods.factorio.com/api/mods/$MOD"
   ```

   При `200` имя занято, вернись к шагу 1; при ином неожиданном ответе
   выясни причину. При `404` запроси адрес загрузки в своей оболочке:

   ```bash
   UPLOAD_URL=$(curl -fsS -X POST \
     -H "Authorization: Bearer $FACTORIO_UPLOAD_API_KEY" \
     -F "mod=$MOD" https://mods.factorio.com/api/v2/mods/init_publish \
     | python3 -c 'import json, sys; print(json.load(sys.stdin)["upload_url"])')
   ```

   Ожидаемо: поле `upload_url` из ответа находится в `UPLOAD_URL`.

7. Загрузи архив вместе с метаданными мода:

   ```bash
   curl -fsS -X POST \
     -F "file=@$ARCHIVE" \
     --form-string "license=$MOD_LICENSE" \
     --form-string "category=$CATEGORY" \
     --form-string "source_url=$SOURCE_URL" \
     -F "description=<mods/$MOD/README.md" \
     "$UPLOAD_URL"
   ```

   Успех — `{"success": true, "url": "..."}`.

8. Если нужны summary, теги, FAQ или скриншоты, согласуй и выполни
   [правку страницы мода](release-mod.md#правка-страницы-мода).

9. Проверь результат и зафиксируй факт:

   ```bash
   curl -fsS "https://mods.factorio.com/api/mods/$MOD/full"
   shasum -a 1 "$ARCHIVE"
   ```

   Открой профиль `external.mod_portal_profile` из [реквизитов проекта](../project.yml)
   и найди страницу мода. В `/full` сверь `version`, `info_json.factorio_version`
   и `sha1` релиза с манифестом и архивом (в Linux также подойдёт `sha1sum`).

   В [индексе компонентов](../data/components/index.yaml) найди `id` мода.
   Если паспорта ещё нет, сначала заведи и зарегистрируй компонент с `kind: mod`.
   В `.oc/data/portal-publications/<id>.yml` запиши тот же `id`, URL страницы
   (`page`), дату этой сверки (`checked_at`) и URL ответа `/full` (`source`).
   В `releases` добавь первую запись с `version`, днём публикации по журналу
   проекта (`date`) и кратким `note`. На границе суток `released_at` в UTC
   может давать другую дату. [Схема](../data/portal-publications/schema.json) и
   [пример для форка](../data/portal-publications/k2-fuels.yml) показывают формат.
   Добавь в `records` [индекса публикаций](../data/portal-publications/index.yaml)
   строку с `id`, `file: <id>.yml` и однострочным `summary`. Для уже записанного
   мода обнови существующую запись по [процедуре релиза](release-mod.md#после-релиза).
   В [кейсе API](../data/verification-cases/release-published-via-api.yml) укажи
   подтверждённые сценарии; `verified: true` ставится при подтверждении всех.
   Запусти `npm run check-docs` — запись и её связи должны пройти проверку.

## Если что-то пошло не так

Ответ API содержит поле `error`:

- `ModAlreadyExists` — имя занято, выбирай другое (шаг 1).
- `InvalidApiKey` — ключ не тот или просрочен.
- `Forbidden` — у ключа нет usage `ModPortal: Publish Mods`.
- `InvalidModRelease` — некорректные данные в `info.json` (чаще всего
  `factorio_version` из трёх чисел или недопустимые символы в `name`).
- `InvalidModUpload` — проблема со структурой zip: нет одной папки верхнего
  уровня, либо `info.json` не в её корне.
- `InternalError` / `Unknown` — повторить позже, с exponential backoff: Wube
  просит об этом в usage guidelines и оставляет право ограничивать
  злоупотребляющих клиентов.

Условия мод-портала, в том числе право Wube удалить мод или изменить
листинг, — `external.terms_of_service` в [реквизитах проекта](../project.yml).
