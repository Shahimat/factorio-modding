-- Скрытые предметы «иконка планеты» — пипетка планет (решение владельца
-- 2026-11-29): как пипетка игры, Q над остановкой маршрута или планетой
-- пикера кладёт планету в курсор. Мод может нарисовать что-то в курсоре
-- только предметом в руке игрока, а иконка предмета — только файл:
-- планетам и расположениям с иконкой (icon или icons) соответствует свой
-- скрытый нестакуемый предмет с их иконкой (имя — constants.PIPETTE_ITEM ..
-- имя); расположениям без иконки (планета мода без единой иконки) — запас
-- предметов с иконкой планеты (constants.PIPETTE_GENERIC .. номер), а
-- спутникам, которые игра создаёт из процессии во время выполнения и у
-- которых нет ни прототипа на стадии данных, ни файла, — запас со значком
-- луны (constants.PIPETTE_MOON .. номер); какое расположение в руке,
-- помнит shared/pipette.lua. Предмет никуда не ставится, из инвентарей
-- игрока мод его убирает. Чистый список для data:extend.
--
-- Флаг `spawnable` обязателен (баг владельца 2026-12-01: «после нажатия
-- кнопки хаба Q перестало класть в курсор»): кнопка хаба и остановка
-- маршрута переводят игрока в удалённый вид, а там игра снимает из курсора
-- обычные предметы, поставленные скриптом, в тот же тик — даже настоящую
-- стопку из инвентаря; предмет с этим флагом удалённый вид держит, как
-- чертёж и план (entity engine-ui-simulations). Ванильная пипетка в
-- удалённом виде кладёт в курсор помеченную «временную» стопку — скрипту
-- такой пометки API не даёт.

local constants = require('src.gui.modal.shared.constants')

local function proxy(name, icon, icon_size, localised_name)
  return {
    type = 'item',
    name = name,
    icon = icon,
    icon_size = icon_size or 64,
    stack_size = 1,
    flags = { 'spawnable' },
    hidden = true,
    localised_name = localised_name,
  }
end

--- Иконка прототипа: одиночный файл или первый слой icons.
local function icon_of(prototype)
  if prototype.icon then
    return prototype.icon, prototype.icon_size
  end
  local layer = prototype.icons and prototype.icons[1] or nil
  if layer then
    return layer.icon, layer.icon_size or layer.size
  end
  return nil, nil
end

local items = {}
for kind, prototypes in pairs({ planet = data.raw.planet, ['space-location'] = data.raw['space-location'] }) do
  for name, prototype in pairs(prototypes or {}) do
    local icon, icon_size = icon_of(prototype)
    if icon then
      items[#items + 1] = proxy(constants.PIPETTE_ITEM .. name, icon, icon_size, { 'space-location-name.' .. name })
    end
  end
end
for index = 1, constants.PIPETTE_GENERICS do
  items[#items + 1] = proxy(constants.PIPETTE_GENERIC .. index, '__space-age__/graphics/icons/planet-route.png', 64,
    { 'shm-orbital-logistics.pipette-planet' })
end
for index = 1, constants.PIPETTE_MOONS do
  items[#items + 1] = proxy(constants.PIPETTE_MOON .. index, '__base__/graphics/icons/signal/signal-moon.png', 64,
    { 'shm-orbital-logistics.pipette-moon' })
end
table.sort(items, function(a, b) return a.name < b.name end)

return items
