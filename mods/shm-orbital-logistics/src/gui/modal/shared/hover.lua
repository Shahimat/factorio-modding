local hover = {}

local last = {}

local function read_valid(element)
  return element.valid
end

function hover.valid(element)
  if not element then
    return false
  end
  local ok, valid = pcall(read_valid, element)
  return ok and valid == true
end

function hover.enter(player_index, element)
  last[player_index] = element
end

function hover.clear(player_index)
  last[player_index] = nil
end

function hover.leave(player_index, element)
  local current = last[player_index]
  if current and (not hover.valid(current) or current == element) then
    hover.clear(player_index)
  end
end

function hover.last(player_index)
  local current = last[player_index]
  if hover.valid(current) then
    return current
  end
  hover.clear(player_index)
  return nil
end

return hover
