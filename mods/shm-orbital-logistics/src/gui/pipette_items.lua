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
