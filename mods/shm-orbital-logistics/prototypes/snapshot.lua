-- Снимок хаба для модалки: место платформы, содержимое хаба и груз «в пути»
-- по ключу пары «предмет + качество» (prototypes/item.lua). Только чтение.
-- Потребитель — gui-модель (src/gui/model.lua, shared/detail_model.lua).

local item = require('prototypes.item')

local snapshot = {}

local function name_of(value)
  if value == nil then
    return nil
  end
  if type(value) == 'string' then
    return value
  end
  return value.name
end

local function count_into(map, entries)
  for _, entry in pairs(entries or {}) do
    local key = item.key(entry.name, name_of(entry.quality) or item.NORMAL_QUALITY)
    map[key] = (map[key] or 0) + entry.count
  end
  return map
end

--- Снимок одного хаба.
function snapshot.of_hub(hub)
  local platform = hub.surface.platform
  local snap = {
    platform = platform,
    hub = hub,
    location = platform and platform.space_location and platform.space_location.name or nil,
    contents = count_into({}, hub.get_inventory(defines.inventory.hub_main).get_contents()),
    incoming = {},
  }
  local point = hub.get_logistic_point(defines.logistic_member_index.space_platform_hub_requester)
  if point then
    count_into(snap.incoming, point.targeted_items_deliver)
  end
  return snap
end

return snapshot
