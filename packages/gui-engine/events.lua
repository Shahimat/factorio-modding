local VALUE = require("gui-engine.value")

local events = {}

-- Здесь только доставка. Имена событий и действия объявляет сам компонент.
function events.new()
  local subscriptions = {}
  local result = {}
  function result:add(id, definition)
    for name in pairs(definition.events or {}) do
      subscriptions[name] = subscriptions[name] or {}
      subscriptions[name][id] = true
    end
  end
  function result:remove(id)
    for _, subscribers in pairs(subscriptions) do subscribers[id] = nil end
  end
  function result:subscribers(name)
    return VALUE.keys(subscriptions[name] or {})
  end
  return result
end

return events
