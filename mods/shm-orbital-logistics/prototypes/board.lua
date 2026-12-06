local item = require('prototypes.item')

local board = {}

function board.positions(items)
  local placed, position = {}, {}
  for index, entry in ipairs(items) do
    local pos = entry.pos
    if pos and pos >= 1 and not placed[pos] then
      placed[pos], position[index] = index, pos
    end
  end
  local free, last = 1, 0
  for index in ipairs(items) do
    if not position[index] then
      while placed[free] do
        free = free + 1
      end
      placed[free], position[index] = index, free
    end
    last = math.max(last, position[index])
  end
  return { placed = placed, position = position, last = last }
end

function board.at(items, pos)
  return items[board.positions(items).placed[pos]]
end

function board.matches(entry, name, quality)
  if not entry or name and entry.name ~= name then return false end
  return name == nil and quality == nil or item.quality_of(entry) == (quality or item.NORMAL_QUALITY)
end

function board.copy_entry(entry, pos)
  return { name = entry.name, quality = item.quality_of(entry), min = entry.min, pos = pos }
end

function board.copy(items)
  local positions = board.positions(items)
  local copy = {}
  for index, entry in ipairs(items) do
    copy[index] = board.copy_entry(entry, positions.position[index])
  end
  return copy, positions
end

local function by_position(copy)
  table.sort(copy, function(a, b) return a.pos < b.pos end)
  return copy
end

function board.sorted(items)
  return by_position(board.copy(items))
end

function board.same(a, b)
  if #a ~= #b then
    return false
  end
  local left, right = board.positions(a), board.positions(b)
  for index, entry in ipairs(a) do
    local other = b[right.placed[left.position[index]]]
    if not board.matches(other, entry.name, entry.quality) or (other.min or 0) ~= (entry.min or 0) then
      return false
    end
  end
  return true
end

function board.holds(items, name, quality)
  for _, entry in ipairs(items) do
    if board.matches(entry, name, quality) then
      return true
    end
  end
  return false
end

local function valid_position(pos)
  return type(pos) == 'number' and pos >= 1 and pos % 1 == 0
end

function board.move(items, from, to)
  if from == to or not valid_position(to) then
    return nil
  end
  local copy, positions = board.copy(items)
  local source, target = positions.placed[from], positions.placed[to]
  if not source then
    return nil
  end
  copy[source].pos = to
  if target then
    copy[target].pos = from
  end
  return by_position(copy)
end

function board.add(items, name, quality, min, pos)
  if not name or board.holds(items, name, quality) then
    return nil
  end
  local copy, positions = board.copy(items)
  if pos ~= nil and (not valid_position(pos) or positions.placed[pos]) then
    return nil
  end
  copy[#copy + 1] = { name = name, quality = quality or item.NORMAL_QUALITY, min = min or 0, pos = pos }
  return board.sorted(copy)
end

function board.remove(items, pos)
  local copy, positions = board.copy(items)
  local index = positions.placed[pos]
  if not index then
    return nil
  end
  table.remove(copy, index)
  return by_position(copy)
end

function board.set_min(items, pos, min)
  local copy, positions = board.copy(items)
  local entry = copy[positions.placed[pos]]
  if not entry then
    return nil
  end
  entry.min = min
  return by_position(copy)
end

function board.replace(items, pos, name, quality)
  if not name or board.holds(items, name, quality) then
    return nil
  end
  local copy, positions = board.copy(items)
  local entry = copy[positions.placed[pos]]
  if not entry then
    return nil
  end
  entry.name, entry.quality = name, quality or item.NORMAL_QUALITY
  return by_position(copy)
end

function board.set_quality(items, pos, quality)
  local entry = board.at(items, pos)
  return entry and board.replace(items, pos, entry.name, quality) or nil
end

return board
