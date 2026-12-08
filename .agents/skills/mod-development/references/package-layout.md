# Раскладка пакета мода

Что игра читает в пакете, задаёт `external.mod_structure_spec` в
[реквизитах проекта](../../../../.oc/project.yml). Ниже — только правила
проекта сверх спецификации.

- `locale/` (optional) — переводы i18n, строго здесь; коды и правила — в
  [локализации](localization.md).
- `graphics/` (optional) — медиафайлы, кроме звуков и корневого `thumbnail.png`.
- `sounds/` (optional) — звуки.
- `tests/` (optional) — тесты мода.

Optional — каталог можно не создавать, если соответствующих файлов нет.

Где лежит Lua-код (`prototypes/`, `src/gui/`) и как устроены тесты мода —
в [lua-editing](../../lua-editing/SKILL.md).
