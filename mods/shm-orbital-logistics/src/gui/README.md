# GUI Orbital Logistics

В [строке платформы](modal/feat/platform_row_gui.lua) — имя и петля маршрута;
положение видно по подсветке и тултипу. Раскрытие строки открывает
[редактор назначений](modal/feat/platform_detail_gui.lua). Число на слоте —
минимум; остаток на борту и груз в пути показаны в тултипе.

[`model.lua`](model.lua) готовит снимки для окна. Действия редактора идут через
[`modal/shared/apply.lua`](modal/shared/apply.lua) к
[реестру назначений](../../prototypes/filters.lua). Корень модалки —
[`modal/modal_gui.lua`](modal/modal_gui.lua), связь с библиотекой —
[`engine.lua`](engine.lua), регистрация событий — [`control.lua`](../../control.lua).

Правила обмена — в [спецификации назначений](../../../../.oc/data/specs/orbital-assignment-logic.yml).
Действия игрока и границы нативной проверки — в [кейсе редактора](../../../../.oc/data/verification-cases/orbital-v2-detail-edits.yml).
Для разработки и выбора прогона см. [skill Orbital Logistics](../../../../.agents/skills/orbital-logistics/SKILL.md).
