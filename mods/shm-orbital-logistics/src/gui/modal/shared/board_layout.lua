-- Positions of the filter board: where each item of a filter sits in the
-- grid of COLUMNS slots per row. An item keeps `pos` — the slot it was
-- dropped on; items without a usable `pos` fill the first free slots in
-- array order. The array stays sorted by position, so the hub sections
-- list the items in board order. A row is added as soon as the last slot of
-- the previous row is taken: the last row always keeps a free slot.
-- An item is the pair "name + quality" (decision of the owner,
-- 2026-11-29): one pair sits on the board once. Pure functions, no game
-- access; the unit tests are next to the mod tests.

local item = require('prototypes.item')

local board_layout = {}

board_layout.COLUMNS = 10

--- Позиции предметов: `placed[pos]` — индекс предмета в массиве,
--- `position[index]` — позиция предмета, `last` — последний занятый слот,
--- `rows` — ряды доски.
function board_layout.slots(items, columns)
  columns = columns or board_layout.COLUMNS
  local placed, position = {}, {}
  for index, entry in ipairs(items) do
    local pos = entry.pos
    if pos and pos >= 1 and placed[pos] == nil then
      placed[pos] = index
      position[index] = pos
    end
  end
  local next_free = 1
  for index in ipairs(items) do
    if position[index] == nil then
      while placed[next_free] ~= nil do
        next_free = next_free + 1
      end
      placed[next_free] = index
      position[index] = next_free
    end
  end
  local last = 0
  for pos in pairs(placed) do
    if pos > last then
      last = pos
    end
  end
  return { placed = placed, position = position, last = last, rows = math.floor(last / columns) + 1, columns = columns }
end

--- Копия записи: имя, качество (у записи без поля — обычное), минимум.
function board_layout.copy_entry(entry, pos)
  return { name = entry.name, quality = entry.quality or 'normal', min = entry.min, pos = pos }
end

--- Копия предметов с явными позициями каждой записи.
function board_layout.copy(items, columns)
  local layout = board_layout.slots(items, columns)
  local copy = {}
  for index, entry in ipairs(items) do
    copy[index] = board_layout.copy_entry(entry, layout.position[index])
  end
  return copy, layout
end

--- Массив в порядке доски: по возрастанию позиции, позиция явная у каждой
--- записи. Вход не меняется.
function board_layout.sorted(items, columns)
  local layout = board_layout.slots(items, columns)
  local by_position = {}
  for index, entry in ipairs(items) do
    by_position[layout.position[index]] = board_layout.copy_entry(entry, layout.position[index])
  end
  local result = {}
  for pos = 1, layout.last do
    local entry = by_position[pos]
    if entry then
      result[#result + 1] = entry
    end
  end
  return result
end

--- Перенос предмета с позиции `from` на `to`: занятая цель меняется местами
--- с источником, свободная принимает предмет на своё место. nil — на
--- позиции `from` предмета нет или перенос не меняет ничего.
function board_layout.move(items, from, to, columns)
  if from == to or type(to) ~= 'number' or to < 1 then
    return nil
  end
  local copy, layout = board_layout.copy(items, columns)
  local source = layout.placed[from]
  if source == nil then
    return nil
  end
  local target = layout.placed[to]
  copy[source].pos = to
  if target then
    copy[target].pos = from
  end
  return board_layout.sorted(copy, columns)
end

--- Пара «имя + качество» уже на доске (запись без качества — обычное).
function board_layout.holds(items, name, quality)
  local key = item.key(name, quality or 'normal')
  for _, entry in ipairs(items) do
    if item.key_of(entry) == key then
      return true
    end
  end
  return false
end

--- Новый предмет (имя, качество; у записи без качества — обычное) на
--- позицию `pos` (слот, по которому выбран предмет) или в конец. nil — пара
--- уже на доске.
function board_layout.add(items, name, quality, min, pos, columns)
  quality = quality or 'normal'
  if board_layout.holds(items, name, quality) then
    return nil
  end
  local copy = board_layout.copy(items, columns)
  copy[#copy + 1] = { name = name, quality = quality, min = min or 0, pos = pos }
  return board_layout.sorted(copy, columns)
end

--- Убрать предмет с позиции `pos`; остальные остаются на своих местах.
function board_layout.remove(items, pos, columns)
  local copy, layout = board_layout.copy(items, columns)
  local index = layout.placed[pos]
  if index == nil then
    return nil
  end
  table.remove(copy, index)
  return board_layout.sorted(copy, columns)
end

--- Новый минимум предмета на позиции `pos`. nil — позиции на доске нет.
function board_layout.set_min(items, pos, min, columns)
  local copy, layout = board_layout.copy(items, columns)
  local index = layout.placed[pos]
  if index == nil then
    return nil
  end
  copy[index].min = min
  return board_layout.sorted(copy, columns)
end

--- Новое качество предмета на позиции `pos`. nil — позиции на доске нет
--- или такая пара уже на доске (в другом слоте).
function board_layout.set_quality(items, pos, quality, columns)
  local copy, layout = board_layout.copy(items, columns)
  local index = layout.placed[pos]
  if index == nil or quality == copy[index].quality then
    return nil
  end
  if board_layout.holds(copy, copy[index].name, quality) then
    return nil
  end
  copy[index].quality = quality
  return board_layout.sorted(copy, columns)
end

--- Другой предмет (имя, качество; без качества — обычное) на позицию `pos`,
--- минимум записи сохраняется. nil — позиции на доске нет, пара та же,
--- либо такая пара уже лежит на другом слоте.
function board_layout.replace(items, pos, name, quality, columns)
  quality = quality or 'normal'
  local copy, layout = board_layout.copy(items, columns)
  local index = layout.placed[pos]
  if index == nil then
    return nil
  end
  local key = item.key(name, quality)
  if item.key(copy[index].name, copy[index].quality) == key then
    return nil
  end
  for other, entry in ipairs(copy) do
    if other ~= index and item.key(entry.name, entry.quality) == key then
      return nil
    end
  end
  copy[index].name = name
  copy[index].quality = quality
  return board_layout.sorted(copy, columns)
end

return board_layout
