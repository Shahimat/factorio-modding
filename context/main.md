# Рабочий контекст между сессиями

Короткоживущий handoff; канон — `context/index.yml`, очередь —
`context/views/goals.yaml`. Процедуры — `.agents/skills/closeout/SKILL.md`
и `.agents/skills/startup/SKILL.md`. Это не dump фактов и не журнал прогресса.
Запись снимается только после переноса знания или явной отмены основания.

## 2026-11-19 — раунды gui-engine для shm-orbital-logistics завершены, ждут коммит

Приоритет: коммит владельцем. В рабочем дереве два раунда: T3–T5 (детальная
часть + заморозка линий) и раунд `*_gui.lua` (экспортируемые компоненты,
skill `gui-lua`, staging-фикс dev-симлинка, per-tick hook симуляций) —
file-сплит невозможен, согласованное сообщение коммита — в конце сессии
агента (refactor(repo): rename gui components to *_gui.lua files with
explicit exports). Индекс содержит промежуточный снимок — перед коммитом
нужен `git add -A`.

Известно: GUI мода переведён на gui-engine (модалка платформ, concept —
`mods/shm-orbital-logistics/src/gui/README.md`); линии снабжения заморожены
целиком (парк `src/gui/legacy/`, behavior verified:false); acceptance —
нативные профили orbital/orbital-ring/orbital-depot, все PASS 2026-11-19
(пруфы в behaviors). Динамика маршрута осталась без игрового владельца —
цель `orbital-route-dynamics` в очереди (planned). Dev-игра с рабочей
копией требует симлинка `mods/*/gui-engine` → `packages/gui-engine`
(создан на машине агента, игнорируется; recipe — README gui-engine).
Файлы компонентов — `*_gui.lua`: две точки в имени Factorio не
индексирует, модовые on_tick/on_nth_tick не тикают в Factoriopedia-симуляциях
(драйвер раздаёт per-tick hook); правила — skill `gui-lua`.

Куда перенести: коммит — владелец; возрождение линий и динамика маршрута —
отдельные раунды по своим целям/behavior. Канон уже в entity/behavior —
handoff снимать после коммита.
