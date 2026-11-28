-- Positions of the filter board: where each item of a filter sits in the
-- grid of COLUMNS slots per row. An item keeps `pos` — the slot it was
-- dropped on; items without a usable `pos` fill the first free slots in
-- array order. The array stays sorted by position, so the hub sections
-- list the items in board order. A row is added as soon as the last slot of
-- the previous row is taken: the last row always keeps a free slot.
-- Pure functions, no game access; the unit tests are next to the mod tests.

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

--- Копия предметов с явными позициями каждой записи.
function board_layout.copy(items, columns)
  local layout = board_layout.slots(items, columns)
  local copy = {}
  for index, entry in ipairs(items) do
    copy[index] = { name = entry.name, min = entry.min, pos = layout.position[index] }
  end
  return copy, layout
end

--- Массив в порядке доски: по возрастанию позиции, позиция явная у каждой
--- записи. Вход не меняется.
function board_layout.sorted(items, columns)
  local layout = board_layout.slots(items, columns)
  local by_position = {}
  for index, entry in ipairs(items) do
    by_position[layout.position[index]] = { name = entry.name, min = entry.min, pos = layout.position[index] }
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

--- Новый предмет на позицию `pos` (слот, по которому выбран предмет) или в
--- конец. nil — предмет уже на доске.
function board_layout.add(items, name, min, pos, columns)
  for _, entry in ipairs(items) do
    if entry.name == name then
      return nil
    end
  end
  local copy = board_layout.copy(items, columns)
  copy[#copy + 1] = { name = name, min = min or 0, pos = pos }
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

return board_layout
