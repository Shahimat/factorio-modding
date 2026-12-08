---
name: mod-development
description: Создание или изменение пакета мода Factorio — раскладка пакета, выбор name и title для своего мода или форка, целевая версия игры, флаги Space Age и перевод строк для игрока.
---

# Разработка пакета мода

Имя, пространство имён и совместимость с версией игры — по
[правилам пакета](references/package-identity.md).
Устройство конкретного пакета смотри в `.oc/data/components/` по `.oc/index.yml`.

Переводы, графика, звуки и тесты мода — по
[раскладке пакета](references/package-layout.md).

Строка для игрока появилась или изменилась — в том же тикете выполни
[проверку локалей](references/localization.md). Это касается прототипов,
настроек, клавиш, подсказок и GUI.

Для исходников на Lua применяй [lua-editing](../lua-editing/SKILL.md).
Для испытания мода — [factorio-testing](../factorio-testing/SKILL.md).
Лицензии, ZIP для портала и согласование публичного изменения — область
[mod-release](../mod-release/SKILL.md).
