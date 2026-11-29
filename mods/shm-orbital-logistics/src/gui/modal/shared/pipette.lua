-- Пипетка мода (решение владельца 2026-11-29) — как пипетка игры (Q): Q над
-- остановкой маршрута или планетой пикера кладёт в курсор скрытый предмет
-- «иконка планеты» (src/gui/pipette_items.lua), Q над заполненным слотом
-- доски — одну штуку пары «предмет + качество». Курсор показывает взятую
-- планету или предмет; пикеры не меняются, пока игрок не щёлкнет по их
-- фильтру: пустому «+» или выбранной планете (widget/places_picker_gui.lua).
-- Q не над планетой или слотом и закрытие модалки отпускают пипетку —
-- предмет-заглушка снимается с курсора; Esc и правый клик очищает курсор
-- сама игра, и по смене курсора мод убирает заглушки, случайно попавшие в
-- инвентари игрока. Предмет кладётся в курсор через несколько тиков после
-- нажатия: своя пипетка игры в те же тики ещё чистит руку.

local constants = require('src.gui.modal.shared.constants')

local pipette = {}

-- Тики после нажатия, раньше которых отложенный предмет не кладётся в
-- руку: своя пипетка игры разбирает клавишу ещё несколько тиков и чистит
-- руку, если под курсором ничего не взять.
local DELAY_TICKS = 6

-- Тики после нажатия, в течение которых отложенный предмет ждёт пустую руку.
local PENDING_TICKS = 30

-- Инвентари персонажа, из которых убираются предметы-заглушки.
local PLAYER_INVENTORIES = { 'character_main', 'character_trash', 'character_guns', 'character_armor' }

-- player index -> { name, quality, tick }
local pending = {}

-- player index -> { [имя предмета запаса] = имя расположения }: заглушки
-- запасов (луна, планета без своей иконки) несут в имени только номер.
local bound = {}

-- Только для стенда (см. pipette.force): player index -> имя планеты.
local dev_forced = {}

local function starts_with(name, prefix)
  return string.sub(name, 1, #prefix) == prefix
end

--- Это предмет-заглушка пипетки (планеты, луны или запаса)?
function pipette.is_proxy(name)
  if type(name) ~= 'string' then
    return false
  end
  return starts_with(name, constants.PIPETTE_ITEM) or starts_with(name, constants.PIPETTE_MOON)
    or starts_with(name, constants.PIPETTE_GENERIC)
end

--- Имя расположения предмета-заглушки: у предмета планеты оно в имени, у
--- заглушки запаса — в записи игрока. Префиксы не начинаются друг с друга,
--- поэтому вид заглушки читается однозначно. nil — это не заглушка.
function pipette.planet_of(name, player_index)
  if type(name) ~= 'string' then
    return nil
  end
  local record = bound[player_index or -1]
  if starts_with(name, constants.PIPETTE_MOON) or starts_with(name, constants.PIPETTE_GENERIC) then
    return record and record[name] or nil
  end
  if starts_with(name, constants.PIPETTE_ITEM) then
    return string.sub(name, #constants.PIPETTE_ITEM + 1)
  end
  return nil
end

--- Свободный предмет запаса под расположение; запись помнит, какое
--- расположение он изображает для этого игрока.
local function pooled(player_index, prefix, count, planet)
  local record = bound[player_index]
  if not record then
    record = {}
    bound[player_index] = record
  end
  for index = 1, count do
    local name = prefix .. index
    if record[name] == nil or record[name] == planet then
      record[name] = planet
      return name
    end
  end
  return nil
end

--- Предмет-заглушка для расположения: со своей иконкой — её предмет; планете
--- без иконки — заглушка запаса планет, спутнику — заглушка запаса лун.
--- nil — у расположения нет предмета (не космическое расположение).
function pipette.proxy_for(player_index, planet)
  local own = constants.PIPETTE_ITEM .. planet
  if prototypes.item[own] then
    return own
  end
  if not prototypes.space_location[planet] then
    return nil
  end
  if game.planets[planet] then
    return pooled(player_index, constants.PIPETTE_GENERIC, constants.PIPETTE_GENERICS, planet)
  end
  return pooled(player_index, constants.PIPETTE_MOON, constants.PIPETTE_MOONS, planet)
end

--- Планета в руке игрока (пипетка планет) или nil.
function pipette.planet(player)
  local forced = dev_forced[player.index]
  local stack = player.cursor_stack
  return forced or (stack and stack.valid_for_read and pipette.planet_of(stack.name, player.index) or nil)
end

--- Только для стенда: тестовый игрок Factoriopedia-симуляции не держит
--- предмет в курсоре — игра снимает его в тот же тик. Стенд подменяет руку
--- этой записью, чтобы проверить вставку кликом; в игре запись пуста.
function pipette.force(player_index, planet)
  dev_forced[player_index] = planet
end

--- Положить предмет в руку игрока не раньше чем через DELAY_TICKS — в
--- пустую руку.
function pipette.defer(player_index, name, quality)
  pending[player_index] = { name = name, quality = quality, tick = game.tick }
end

--- Отложить планету или спутник в курсор. false — заглушки не нашлось.
function pipette.take_planet(player_index, planet)
  local proxy = pipette.proxy_for(player_index, planet)
  if not proxy then
    return false
  end
  pipette.defer(player_index, proxy)
  return true
end

--- Снять с курсора предмет-заглушку планеты, если он там. true — снят.
function pipette.release(player)
  dev_forced[player.index] = nil
  local stack = player and player.cursor_stack
  if stack and stack.valid_for_read and pipette.planet_of(stack.name, player.index) then
    stack.clear()
    return true
  end
  return false
end

--- Убрать предметы-заглушки из инвентарей игрока: предмет мог попасть туда
--- кликом из курсора. Возвращает число убранных.
function pipette.sweep(player)
  local removed = 0
  for name in pairs(prototypes.item) do
    if pipette.is_proxy(name) then
      for _, kind in ipairs(PLAYER_INVENTORIES) do
        local inventory = player.get_inventory(defines.inventory[kind])
        if inventory then
          local count = inventory.get_item_count(name)
          if count > 0 then
            removed = removed + inventory.remove({ name = name, count = count })
          end
        end
      end
    end
  end
  return removed
end

--- Каждый тик: отложенный предмет ложится в пустую руку, когда прошло
--- DELAY_TICKS и пока не вышел срок.
function pipette.on_tick()
  for player_index, request in pairs(pending) do
    local age = game.tick - request.tick
    if age > PENDING_TICKS then
      pending[player_index] = nil
    elseif age >= DELAY_TICKS then
      local player = game.get_player(player_index)
      local stack = player and player.cursor_stack
      if not stack then
        pending[player_index] = nil
      elseif player.is_cursor_empty() then
        if stack.set_stack({ name = request.name, quality = request.quality, count = 1 }) then
          pending[player_index] = nil
        end
      else
        -- The hand took something else meanwhile: the pipette is not forced.
        pending[player_index] = nil
      end
    end
  end
end

return pipette
