-- Декларативная точка входа стадии данных: только загрузка отображения —
-- src/gui/ (то, что видит пользователь: спрайты, стили, страница
-- «Советов и подсказок» и настройка управления). Внутренняя логика мода —
-- prototypes/, в эту стадию не входит.

require('src.gui.tips')
require('src.gui.sprites')
require('src.gui.styles')
data:extend(require('src.gui.custom_inputs'))
data:extend(require('src.gui.pipette_items'))
