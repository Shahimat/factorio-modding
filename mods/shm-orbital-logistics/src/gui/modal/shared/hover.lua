-- Последний наведённый элемент игрока среди элементов, поднимающих события
-- наведения (доска, накладки, пикеры, остановки маршрута). Клавишный custom
-- input (пипетка, Q) не сообщает элемент под курсором — только кнопки мыши
-- дают `element` (engine-ui-simulations); пипетка читает элемент отсюда.
-- Уход курсора с элемента снимает его.

local hover = {}

-- player index -> { element = LuaGuiElement }
local last = {}

--- Жив ли ещё сохранённый элемент: обращение к уничтоженному элементу
--- ловится — событие наведения может прийти последним перед пересозданием.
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

--- Последний наведённый элемент или nil (в том числе когда он уничтожен).
function hover.last(player_index)
  local entry = last[player_index]
  if entry and alive(entry) then
    return entry.element
  end
  last[player_index] = nil
  return nil
end

return hover
