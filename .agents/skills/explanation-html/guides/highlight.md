# Подсветка кода

Повторяй [блок](../templates/fragments/highlight.html.tmpl) для каждого примера.
`LANGUAGE_ATTR` — имя грамматики, `CODE_TEXT` — экранированный код.

В `COMPONENT_HEAD_HTML` один раз вставь
[стили](../templates/components/highlight-head.html.tmpl), в `COMPONENT_INIT_JS` —
[инициализатор](../templates/components/highlight-init.js.tmpl).

Lua подключается и регистрируется явно, только при наличии его блоков.
Для других языков добавь в инициализатор ESM-грамматики той же версии
и явную регистрацию; не используй автоопределение.

Стили переключаются через `media`; повторная подсветка при смене темы не нужна.
Селектор подсветки не захватывает `pre.mermaid`.
