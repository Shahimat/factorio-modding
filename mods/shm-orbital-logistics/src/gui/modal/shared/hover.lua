local hover = {}

local last = {}

local function alive(entry)
  local ok, valid = pcall(function() return entry.element.valid end)
  return ok and valid == true
end

function hover.enter(player_index, element)
  last[player_index] = { element = element }
end

function hover.leave(player_index, element)
  local entry = last[player_index]
  if entry and alive(entry) and entry.element == element then
    last[player_index] = nil
  end
end

function hover.last(player_index)
  local entry = last[player_index]
  if entry and alive(entry) then
    return entry.element
  end
  last[player_index] = nil
  return nil
end

return hover
