# factorio-modding

Монорепозиторий модов [Factorio](https://factorio.com/) автора **Shahimat**.
Модов несколько, каждый решает свою задачу; моды могут зависеть друг от друга.

- Исходники модов — Lua, по одному пакету на мод в `mods/`.
- Инструменты сборки и публикации — TypeScript в strict-режиме, `tools/`,
  запуск через npm.
- Поддерживается только Factorio **2.1**.
- Лицензия — MIT на собственный код и ассеты, с оговоркой про ассеты Wube,
  см. [LICENSE](LICENSE).

Все моды носят авторскую приписку `shm-` во внутреннем имени —
`shm-<mod-key>`; это же префикс для имён прототипов и ключей локали.
Заголовок мода ника не несёт. Строки для игрока переводятся сразу на базовый
набор языков — convention `localization`.

## Куда идти

- ручные процедуры — [docs/manuals/](docs/manuals/)
- развернуть окружение с нуля —
  [setup-dev-environment.md](docs/manuals/setup-dev-environment.md)
- прогнать мод локально —
  [test-mod-locally.md](docs/manuals/test-mod-locally.md)
- нативный PoC GUI-кликов и снимков — [UI test engine](packages/ui-test-engine/README.md)
- реактивные Lua-компоненты и их unit/E2E — [gui-engine](packages/gui-engine/README.md)
- опубликовать новый мод —
  [publish-new-mod.md](docs/manuals/publish-new-mod.md)
- выпустить новую версию —
  [release-mod.md](docs/manuals/release-mod.md)
- перевести мод на Factorio 2.1 —
  [migrate-mod-to-2-1.md](docs/manuals/migrate-mod-to-2-1.md)
- понять, почему принято то или иное решение — [CHANGELOG.md](CHANGELOG.md)
- начать сессию агента со сводкой по состоянию проекта — `npm run session`
- читать HTML-объяснения Lua и Factorio с live-reload — `npm run explanation`

## HTML-объяснения

`npm run explanation` запускает localhost-сервер для `docs/explanation/`
и автоматически открывает `index.html` в браузере по умолчанию. Изменение HTML
или CSS перезагружает открытую страницу. Остановка — `Ctrl+C`.

Подсветка Lua (highlight.js) и Mermaid подключаются из HTML через CDN;
для их загрузки нужен интернет. Локальные npm-зависимости для этих библиотек
не нужны. Конфигурация localhost-сервера — `tools/lib/explanation.ts`.
Команда не создаёт HTML: если `index.html` ещё нет, она предупредит и откроет 404.
Порядок согласования содержания, файлов и проверки ссылок —
[skill explanation](.agents/skills/explanation/SKILL.md).

Для прямого просмотра HTML с общим оформлением нужен `explanation.css` рядом
со страницами; npm-сервер не обязателен. Обычный просмотр файла в GitHub показывает
исходник; для отображения страниц нужен GitHub Pages.

## Структура

```
docs/manuals/    пошаговые ручные процедуры — для человека
docs/entities/   спецификация: что за штука, из чего состоит
docs/behavior/   ожидаемое поведение в BDD-форме с полем verified
docs/explanation/ HTML-объяснения моддинга, механик Factorio, API и Lua
context/         открытый слой агента: conventions, workflow, project.yml
context/index.yml ручная карта слоёв и входящих ТЗ
context/views/   YAML-очередь программ, целей и тикетов
context/main.md  рабочий handoff между сессиями
.agents/skills/  локальные инструкции агента, загружаемые по задаче
specs/           входящие ТЗ автора, по файлу на мод
plans/           согласованные планы итераций, по HTML на итерацию
mods/            пакеты модов, npm-workspaces
tools/           инструменты на TypeScript
packages/        общие библиотеки и инструменты: gui-engine и ui-test-engine
```

Канон `docs/` читают человек и агент. Точка входа агента —
[AGENTS.md](AGENTS.md), карта — [context/index.yml](context/index.yml).
Существенные проектные правила, знания, факты и решения явно закрепляются
в канонических файлах, доступных через эту карту и переносимых с репозиторием.
Правила выбора канона — `context/conventions/project-knowledge.yml`;
документация не создаёт вторую копию значений из конфигов и схем.
Следующему участнику не нужны история прежней сессии или личная среда другого
компьютера; memory и личные заметки не являются параллельным слоем знания.
Контракт v2 не требует обязательных ролей, CLI или сборки бандлов;
синхронизация идёт по main/index upstream с SHA checkpoint в context/project.yml.
Обязательные сопровождающие skills установлены в `.agents/skills/`;
маршруты и триггеры — в `context/index.yml`. Они загружаются только по задаче,
а контроль поставки включает SHA каждого файла. Сам комплект не требует
создания manual или подключения опциональных модулей.

## Как положить ТЗ

Файл markdown прямо в `specs/`, имя любое — его задаёт автор, агент не
переименовывает. Связь ТЗ с модом агент заводит сам записью в
`context/index.yml` в секции `specs` с полем `mod_key` (та же часть, что пойдёт в имя мода
`shm-<mod-key>`); всё порождённое по ТЗ уже именуется строго по `<mod-key>`.
Дальше агент разложит ТЗ по слоям: состав мода → entity, ожидаемое поведение
→ behaviors. Работа планируется итерациями: план очередной итерации
собирается в `plans/<мод>/iter-NN.html`, согласуется с автором и только после
этого превращается в программу с целями в `context/views/`. Порядок чтения
получается прямой: `specs/` — что хочет автор, `plans/` — как мы к этому
идём, `context/views/` — что в работе сейчас.

Сам файл спеки остаётся неизменным — его правит только автор. Правила —
`context/conventions/spec-intake.yml` и `context/conventions/spec-program.yml`.

## Правовые рамки

Моды используют API и ассеты Factorio. Производные от ассетов Wube можно
включать в мод, но права на них остаются у Wube; коммерческое использование —
только по отдельному согласию. Подробнее — [LICENSE](LICENSE) и
[Terms of Service](https://factorio.com/terms-of-service).

Этот репозиторий не связан с Wube Software Ltd. и не одобрен ею.
